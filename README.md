# Toga Runway on AWS

A real Django business app, **Toga Fashion House** (client records, inventory, deposits and payments for a fashion house), taken from "it runs on my laptop" to a production-style deployment on AWS.

Everything is code: **Terraform** builds the whole environment, **GitHub Actions** tests every pull request and deploys every merge with **no AWS keys stored in GitHub**, and **CloudWatch** collects logs and metrics and emails me when something breaks.

[![CI](https://github.com/Reuben-jeffery/toga-runway-aws/actions/workflows/ci.yml/badge.svg)](https://github.com/Reuben-jeffery/toga-runway-aws/actions/workflows/ci.yml)
[![Deploy](https://github.com/Reuben-jeffery/toga-runway-aws/actions/workflows/deploy.yml/badge.svg)](https://github.com/Reuben-jeffery/toga-runway-aws/actions/workflows/deploy.yml)

**Stack:** Terraform · AWS (VPC, EC2, RDS PostgreSQL, ECR, SSM, IAM OIDC, CloudWatch, SNS, Route 53) · Docker · Nginx · Gunicorn · Django · GitHub Actions

> The environment was built and run for this project, then torn down with `terraform destroy` to keep costs at zero. The screenshots below are from the live system.

---

## Contents

- [What it does, in 30 seconds](#what-it-does-in-30-seconds)
- [Proof it ran](#proof-it-ran)
- [Architecture](#architecture)
- [How a change reaches production](#how-a-change-reaches-production)
- [Monitoring and alerting](#monitoring-and-alerting)
- [Security choices](#security-choices)
- [Design decisions](#design-decisions)
- [How it was built, phase by phase](#how-it-was-built-phase-by-phase)
- [Problems I hit and how I fixed them](#problems-i-hit-and-how-i-fixed-them)
- [Deploy it yourself](#deploy-it-yourself)
- [Cost](#cost)
- [Tear it down](#tear-it-down)
- [What I would change for real production traffic](#what-i-would-change-for-real-production-traffic)
- [Interview talking points](#interview-talking-points)
- [Repository layout](#repository-layout)

---

## What it does, in 30 seconds

1. `terraform apply` builds a VPC, an EC2 app server, a private PostgreSQL database, a container registry, secrets, an IAM role for GitHub, and all the monitoring, in about 10 minutes.
2. A pull request runs lint, tests, Terraform checks and a Docker build. `main` is protected, so nothing merges unless all three checks are green.
3. Merging deploys automatically: GitHub Actions signs in to AWS with OIDC, pushes an image tagged with the commit SHA to ECR, and tells the server to update through SSM Run Command. The workflow fails unless `/health/` returns 200 from the internet. A one-line change was live in about 50 seconds.
4. CloudWatch collects container logs, CPU, memory and disk, and an external Route 53 health check. Four alarms email me through SNS, both when something breaks and when it recovers.
5. `terraform destroy` removes all of it.

---

## Proof it ran

| | |
|---|---|
| **The app, served from EC2 through Nginx and Gunicorn** | **Health endpoint: app and database both answer** |
| ![Toga Fashion House login page](docs/screenshots/toga-login-page.png) | ![/health/ returning status ok and database ok](docs/screenshots/health-endpoint.png) |

**CloudWatch dashboard (defined in Terraform).** The CPU spike to ~100% is my own load test with `stress-ng`. It crossed the 80% line, the alarm fired, and after the test every alarm is back to green. Memory, disk, the Route 53 health check and the RDS metrics are all live.

![CloudWatch dashboard with a CPU spike and all four alarms OK](docs/screenshots/cloudwatch-dashboard.png)

**The alarm emails, from that same test.** SNS sent one email when CPU crossed 80% (OK → ALARM) and another when it recovered (ALARM → OK).

| ALARM | OK |
|---|---|
| ![CloudWatch ALARM email: cpu-high entered ALARM at 86.6%](docs/screenshots/alarm-email-alarm.png) | ![CloudWatch OK email: cpu-high back to OK at 76.8%](docs/screenshots/alarm-email-ok.png) |

**Nginx access logs, live in CloudWatch Logs.** Docker's `awslogs` driver ships every container's logs. You can see the Route 53 health checkers calling `/health/` from several AWS regions every few seconds, and real browser requests to `/login/` in between (my own IP is redacted).

![CloudWatch Logs live tail of Nginx access logs](docs/screenshots/nginx-logs-live-tail.png)

---

## Architecture

```mermaid
flowchart LR
    dev([Developer]) -->|pull request| gh

    subgraph gh[GitHub]
        ci[CI workflow<br/>ruff · pytest · terraform fmt/validate · docker build]
        cd[Deploy workflow<br/>on merge to main]
    end

    cd -->|① OIDC token, no stored keys| sts[AWS STS<br/>deploy role]
    cd -->|② push image :sha| ecr[(Amazon ECR<br/>immutable tags)]
    cd -->|③ ssm send-command| ssm[SSM Run Command]
    cd -->|④ GET /health/ must be 200| nginx

    user([Users]) -->|HTTP :80| nginx

    subgraph vpc[VPC 10.20.0.0/16 · us-east-1 · 2 AZs]
        subgraph pub[Public subnets]
            subgraph ec2[EC2 t3.micro · Amazon Linux 2023 · Docker Compose]
                nginx[Nginx] --> app[Gunicorn + Django]
                agent[CloudWatch agent]
            end
        end
        subgraph priv[Private subnets · no internet route]
            rds[(RDS PostgreSQL 16<br/>db.t4g.micro)]
        end
        app -->|5432, from app SG only| rds
    end

    ssm --> ec2
    ec2 -->|pull image| ecr
    ec2 -->|read secrets| ps[SSM Parameter Store<br/>SecureString]

    ec2 -->|logs + mem/disk metrics| cw[CloudWatch<br/>Logs · Metrics · Dashboard · Alarms]
    r53[Route 53 health check] -->|/health/ every 30s| nginx
    r53 --> cw
    rds --> cw
    cw -->|ALARM and OK| sns[SNS topic] -->|email| me([Me])
```

**The request path:** a browser hits the server's public IP on port 80. Nginx (a container) proxies to Gunicorn running Django (another container) on port 8000. Django talks to RDS PostgreSQL over SSL. The database sits in private subnets with no route to the internet and only accepts port 5432 from the app server's security group.

**Terraform modules** (`infra/modules/`), wired together in `infra/envs/dev/main.tf`:

| Module | What it creates |
|---|---|
| `network` | VPC, 2 public + 2 private subnets across 2 AZs, internet gateway, route tables, app and DB security groups. No NAT gateway. |
| `ecr` | Private image registry: immutable tags, scan on push, lifecycle rule keeps the last 10 images. |
| `compute` | EC2 t3.micro (IMDSv2 required, encrypted 20 GB gp3, standard CPU credits), IAM role (SSM, ECR read, CloudWatch agent), `user_data` that installs Docker, Compose and the CloudWatch agent, and the agent's config in SSM. |
| `secrets` | Random DB password and Django secret key, stored as SSM SecureString. |
| `database` | RDS PostgreSQL 16, private, encrypted, daily automated backups. |
| `github-oidc` | GitHub OIDC identity provider and a least-privilege deploy role only `main` of this repo can assume. |
| `monitoring` | SNS topic + email subscription, log groups (14-day retention), Route 53 health check, 4 alarms, dashboard. |

Terraform state lives in a versioned, encrypted, private S3 bucket (`infra/bootstrap/`) with S3-native locking (`use_lockfile = true`), so there is no DynamoDB table to pay for. Every resource is tagged `Project`, `Owner`, `Environment` and `ManagedBy=terraform` through provider `default_tags`.

---

## How a change reaches production

```mermaid
sequenceDiagram
    autonumber
    participant D as Developer
    participant GH as GitHub
    participant AWS as AWS (STS, ECR, SSM)
    participant S as EC2 server
    D->>GH: open pull request
    GH->>GH: CI: ruff, pytest, terraform fmt/validate, docker build
    Note over GH: main is protected: all 3 checks must pass
    D->>GH: merge (squash)
    GH->>AWS: exchange OIDC token for 1-hour credentials
    GH->>AWS: build and push image tagged with commit SHA
    GH->>AWS: ssm send-command (deploy.sh)
    AWS->>S: fetch compose, nginx.conf, deploy.sh at that commit
    S->>S: update IMAGE in .env, pull, migrate, up -d, reload nginx, prune
    S->>S: curl localhost/health/
    GH->>S: curl http://SERVER_IP/health/ from the internet
    Note over GH: workflow fails unless it returns 200
```

**CI** (`.github/workflows/ci.yml`, every pull request to `main`):

- `lint-and-test`: `ruff check` and `pytest` (6 pytest-django tests: `/health/` returns 200 with the database up and 503 with it down, login redirect, login page renders, no default admin is created, `DEBUG` is off by default).
- `terraform`: `terraform fmt -check -recursive` and `terraform validate` (no backend, no AWS access needed).
- `build`: builds the Docker image to prove it still builds.

**Deploy** (`.github/workflows/deploy.yml`, every push to `main`):

- Signs in with `aws-actions/configure-aws-credentials` and OIDC. Nothing secret is stored in GitHub, only four plain repo variables: role ARN, ECR URL, instance ID and server IP.
- Tags the image with the short commit SHA. ECR tags are immutable, so if a re-run finds the tag already there it skips the build instead of failing.
- Deploys through **SSM Run Command**, not SSH. The server downloads `docker-compose.prod.yml`, `nginx.conf` and `deploy.sh` pinned to the exact commit being deployed, so config and code always match.
- `deploy/deploy.sh` runs migrations *before* starting the new app, so the app never starts against an old schema, then checks `/health/` locally and prints the last 50 app log lines if it fails.
- The workflow then checks `/health/` from the internet, and fails the run if it never returns 200.
- `concurrency: deploy-dev` with `cancel-in-progress: false`, so two merges can never deploy over each other or stop a deploy halfway.

**Branch protection on `main`:** the 3 CI checks are required, branches must be up to date, rules apply to admins too, and force pushes and deletion are blocked. Every change, this README included, goes through a pull request.

---

## Monitoring and alerting

| Signal | Source | Alarm |
|---|---|---|
| CPU | EC2 built-in metric | `cpu-high`: average > 80% over 5 minutes |
| Disk used on `/` | CloudWatch agent (EC2 does not report disk) | `disk-high`: > 80% |
| Memory used | CloudWatch agent (EC2 does not report memory) | on the dashboard |
| Is the site up from outside? | Route 53 HTTP health check on `/health/`, every 30 s | `health-check-failing`: unhealthy for 2 minutes |
| RDS free storage | RDS metric | `db-free-storage-low`: < 2 GiB |
| RDS CPU, connections | RDS metrics | on the dashboard |
| App and Nginx logs | Docker `awslogs` driver | log groups `/toga-runway-aws/dev/{app,nginx}`, 14-day retention |

- Every alarm sends **both** ALARM and OK notifications to one SNS topic, so I know when a problem starts *and* when it ends.
- **I tested it for real**: ran `stress-ng` on the server through SSM for 12 minutes. CPU hit ~100%, the ALARM email arrived, and the OK email arrived when the test stopped (screenshots above).
- `/health/` runs `SELECT 1` against the database and returns 503 if it can't, so "healthy" means the whole stack works, not just that the process is running.
- The dashboard is Terraform code, so it is rebuilt exactly the same way every time.
- The alert email address is a Terraform variable set in a gitignored `terraform.tfvars`, so it never appears in this public repo.

---

## Security choices

- **No AWS keys in GitHub.** GitHub Actions gets short-lived credentials through OIDC. The role trusts only the `main` branch of this repository, using GitHub's immutable subject format (`repo:owner@<owner-id>/repo@<repo-id>:ref:refs/heads/main`), so a deleted and recreated repo or account with the same name cannot assume it.
- **Least-privilege deploy role.** It can push to one ECR repository and run `AWS-RunShellScript` on one instance, and nothing else.
- **No SSH.** Port 22 is closed and there are no key pairs. Shell access and deploys both go through SSM Session Manager / Run Command, which are IAM-controlled and logged in CloudTrail.
- **Secrets never touch Git.** Terraform generates the DB password and Django `SECRET_KEY` and stores them as SSM SecureString. The server reads them with its instance role into a root-only (`chmod 600`) `.env`. `.env`, `*.tfvars` and `*.tfstate` are gitignored.
- **Private database.** RDS is not publicly accessible, lives in subnets with no internet route, accepts 5432 only from the app security group, and the app connects with `sslmode=require`. Storage is encrypted.
- **Hardened server and container.** IMDSv2 is required (blocks SSRF-style metadata theft), the root volume is encrypted, and the app container runs as a non-root user from a slim multi-stage image.
- **Immutable, scanned images.** Image tags are commit SHAs that can never be overwritten, so what runs is always traceable to a commit. ECR scans every push.
- **App hardening.** `DEBUG` is off by default, the app refuses to start without a real `SECRET_KEY`, and hardcoded credentials found in the original settings were removed (see the problems section).
- **Account hygiene.** Root user has MFA and no access keys; day-to-day work uses an IAM admin user; an AWS Budget alert was set before anything was built.

---

## Design decisions

**Why EC2 + Docker Compose, not ECS or EKS?** One small app does not need an orchestrator. EC2 with Compose is cheap, easy to debug, and shows the fundamentals (Linux, Docker, networking, IAM) that ECS hides. The image and deploy flow are already container-based, so moving to ECS Fargate later is a small step.

**Why no NAT gateway?** A NAT gateway costs roughly $32 a month before any traffic. The app server sits in a public subnet behind a tight security group, and the database is in private subnets and never needs to reach the internet. That keeps the private tier private without paying for egress it doesn't use.

**Why no load balancer?** An ALB is about $16+ a month and only helps with more than one server or with HTTPS termination. With one instance, Nginx on the box does the job. It's the first thing I'd add for real traffic.

**Why OIDC instead of access keys?** Long-lived keys in GitHub secrets can leak and must be rotated by hand. OIDC credentials last an hour, are issued only to a workflow running on `main` of this repo, and there is nothing to rotate.

**Why SSM instead of SSH?** No open port, no keys to manage or lose, access controlled by IAM and every session logged. The pipeline uses the same channel for deploys.

**Why SSM Parameter Store instead of Secrets Manager?** SecureString parameters are free and encrypted with KMS. Secrets Manager adds automatic rotation at $0.40 per secret per month, which this project doesn't need.

**Why a Route 53 health check as well as EC2 status checks?** EC2 status checks only say the VM is running. The Route 53 check calls `/health/` from outside AWS's network, from several regions, so it catches a crashed container, a broken Nginx config, a security group mistake or a dead database.

**Why `ignore_changes = [ami, user_data]` on the server?** `user_data` only runs on first boot. Without this, editing it (as Phase 6 did, to add the CloudWatch agent) would make Terraform stop or replace the running server, and because there's no Elastic IP the public IP would change. A rebuilt server still gets the new `user_data`.

**Why S3-native state locking?** Terraform 1.10+ can lock state with a lock file in S3 (`use_lockfile = true`), so the usual DynamoDB lock table isn't needed.

---

## How it was built, phase by phase

Each phase had a clear "done when" and ended in a commit, so the Git history tells the same story.

**Phase 0 — Accounts and tools.** Root MFA, an IAM admin user for daily work, a $10 AWS Budget alert, and Git, Docker, AWS CLI v2 and Terraform set up in WSL (Ubuntu). Swept every region for leftovers from older projects before starting. Created this repo with a `.gitignore` that blocks state, tfvars, `.env` and keys from day one.

**Phase 1 — Make the app production-ready.** Copied the Toga app into `app/` (without its database dump and build artefacts). Moved settings to environment variables (`SECRET_KEY`, `DEBUG`, `DATABASE_URL`, `ALLOWED_HOSTS`, `CSRF_TRUSTED_ORIGINS`), added a `/health/` endpoint that checks the database, wrote a multi-stage Dockerfile that runs Gunicorn as a non-root user, a local `docker-compose.yml` (Postgres + app + Nginx) and pytest-django tests. Done when `docker compose up` served the app at `http://localhost` and the tests passed in the container.

**Phase 2 — Terraform foundation.** A one-time `infra/bootstrap` stack creates the state bucket (versioned, encrypted, all public access blocked). `infra/envs/dev` uses it as an S3 backend with native locking, pins the AWS provider (`~> 6.0`) and tags everything.

**Phase 3 — Build the infrastructure.** Wrote the network, ECR, compute, secrets and database modules. Done when `terraform apply` built all 31 resources, I could open a shell on the server with Session Manager, and `terraform destroy` removed everything cleanly.

**Phase 4 — First deployment by hand.** Built and pushed an image tagged with the commit SHA, wrote the server's `.env` from Parameter Store, ran migrations against RDS and started the stack. Confirmed it from a phone on mobile data. Every command went into [`docs/runbook-manual-deploy.md`](docs/runbook-manual-deploy.md), which became the spec for the pipeline.

**Phase 5 — CI/CD.** Added the `github-oidc` module, `ci.yml`, `deploy.yml` and `deploy/deploy.sh`, then protected `main`. Done when a one-line app change, merged through a pull request, was live in about 50 seconds without touching the server.

**Phase 6 — Monitoring.** Added the `monitoring` module, the CloudWatch agent (memory and disk) via `user_data` and an SSM-stored config, and switched the containers to the `awslogs` driver. Done when a real `stress-ng` test triggered the CPU alarm email and the dashboard showed live data.

**Phase 7 — Document it.** This README.

---

## Problems I hit and how I fixed them

**1. The deploy role refused GitHub's token (`Not authorized to perform sts:AssumeRoleWithWebIdentity`).**
The trust policy expected the classic subject `repo:Reuben-jeffery/toga-runway-aws:ref:refs/heads/main`. I found the real `AssumeRoleWithWebIdentity` event in **CloudTrail** and saw the token carried GitHub's newer *immutable* subject, which includes the numeric owner and repo IDs: `repo:Reuben-jeffery@193407947/toga-runway-aws@1485123877:ref:refs/heads/main`. I updated the `github_repo` variable to match. This is actually safer: the IDs can't be reused if the repo or account is deleted and someone recreates the same name.

**2. The GitHub OIDC provider already existed in the account.**
An older project had created it, and an AWS account can have only one provider per URL, so `terraform apply` failed. Instead of creating a duplicate or managing it by hand, I brought it under Terraform with `terraform import`, so it's now part of this stack's state.

**3. Immutable tags would break re-runs of the deploy workflow.**
Tags can't be overwritten, so re-running a deploy for the same commit would try to push the same tag again and fail. The workflow checks `ecr describe-images` first and skips the build if that SHA is already there.

**4. `docker login` failed inside SSM Run Command.**
Run Command doesn't always set `HOME`, and the Docker CLI needs it to save credentials. `deploy.sh` sets `export HOME=/root`.

**5. The `awslogs` log driver needs its log groups to exist first.**
Otherwise the containers fail to start. Terraform creates both log groups (with retention) before the deploy runs, and the server role has `CloudWatchAgentServerPolicy` to write to them.

**6. The CloudWatch agent's config needs a specific name.**
The managed policy only allows reading SSM parameters whose names start with `AmazonCloudWatch-`, so the config parameter is named `AmazonCloudWatch-toga-runway-aws-dev`.

**7. Adding the agent to `user_data` would have replaced the running server.**
Fixed with `ignore_changes = [ami, user_data]` (see Design decisions) and installed the agent on the live server once through SSM Run Command. Any rebuilt server gets it from `user_data` automatically.

**8. Docker Compose isn't packaged for Amazon Linux 2023.**
`user_data` installs the Compose v2 CLI plugin directly from its GitHub release.

**9. The original app had secrets in its settings.**
`settings.py` contained a hardcoded email app password and a default `SECRET_KEY`, plus host-specific logic for a previous hosting provider, and the home view auto-created an admin user. I moved everything to environment variables, made `SECRET_KEY` required when `DEBUG` is off, removed the auto-admin code, and left the original database dump (real client data) out of the repo entirely. That password is still in the original repo's history, so it has to be revoked, not just deleted.

**10. Smaller ones.**
- `ruff` flagged unused imports in the original code; fixed them and scoped lint to real errors (`F` rules), excluding migrations.
- Local `docker compose up` failed because WSL already had a system Nginx on port 80; disabled it.
- Session Manager sessions time out when idle and reopen outside `/opt/toga`; runbook commands start with `cd /opt/toga`. `ssm-user` also needs `sudo` for Docker.
- Migrations run in a one-off container before `up -d`, so the new app never starts against an un-migrated database.

---

## Deploy it yourself

You need an AWS account, a GitHub fork of this repo, and Terraform 1.10+, AWS CLI v2, Docker, the Session Manager plugin and the GitHub CLI. Commands run from the repo root.

**1. Create the state bucket (once).**

```bash
terraform -chdir=infra/bootstrap init
terraform -chdir=infra/bootstrap apply
```

Then put the bucket name it prints into `infra/envs/dev/backend.tf`.

**2. Point the pipeline at your fork and set your alert email.** Create `infra/envs/dev/terraform.tfvars` (gitignored):

```hcl
alert_email = "you@example.com"
github_repo = "<owner>@<owner-id>/<repo>@<repo-id>"   # your repo's immutable OIDC subject
```

(If the account already has a GitHub OIDC provider, import it first: `terraform -chdir=infra/envs/dev import module.github_oidc.aws_iam_openid_connect_provider.github <provider-arn>`.)

**3. Build the environment** (about 10 minutes, mostly RDS), then click the SNS confirmation link AWS emails you.

```bash
terraform -chdir=infra/envs/dev init
terraform -chdir=infra/envs/dev apply
```

**4. First deploy by hand** to create `/opt/toga/.env` on the server from Parameter Store. Follow steps 2–7 of [`docs/runbook-manual-deploy.md`](docs/runbook-manual-deploy.md).

**5. Give GitHub the outputs** as repo variables:

```bash
gh variable set AWS_DEPLOY_ROLE_ARN --body "$(terraform -chdir=infra/envs/dev output -raw github_deploy_role_arn)"
gh variable set ECR_REPOSITORY_URL  --body "$(terraform -chdir=infra/envs/dev output -raw ecr_repository_url)"
gh variable set SERVER_INSTANCE_ID  --body "$(terraform -chdir=infra/envs/dev output -raw server_instance_id)"
gh variable set SERVER_PUBLIC_IP    --body "$(terraform -chdir=infra/envs/dev output -raw server_public_ip)"
```

**6. Ship a change.** Open a pull request, wait for the three checks, merge, and watch the Deploy workflow. Open `http://<server_public_ip>/` and `/health/`.

Run the app and tests locally with no AWS at all:

```bash
docker compose up --build                     # http://localhost
docker compose run --rm -u root app sh -c "pip install -q -r requirements-dev.txt && pytest -v"
```

---

## Cost

Approximate on-demand prices in us-east-1 while the environment is running:

| Item | ~ per month |
|---|---|
| EC2 t3.micro + 20 GB gp3 | $9 |
| RDS db.t4g.micro + 20 GB storage | $14 |
| Public IPv4 address | $3.60 |
| CloudWatch (agent metrics, alarms, dashboard, logs) | $2–4 |
| Route 53 health check | $0.50 |
| ECR, S3 state, SSM parameters | < $1 |
| **Total** | **about $28–32** |

What keeps it low: no NAT gateway (~$32 saved), no load balancer (~$16+ saved), no DynamoDB lock table, Parameter Store instead of Secrets Manager, 14-day log retention, an ECR lifecycle rule, and standard (not unlimited) CPU credits so bursts can't bill extra. It ran on AWS sign-up credits, behind a $10 budget alert, and was destroyed when the demo was done.

---

## Tear it down

```bash
terraform -chdir=infra/envs/dev destroy
```

That removes everything, including the imported OIDC provider. ECR has `force_delete` and RDS skips the final snapshot, so nothing blocks the destroy. To remove the state bucket too, empty all its object versions (it's versioned) and then run `terraform -chdir=infra/bootstrap destroy`.

---

## What I would change for real production traffic

- **HTTPS**: a domain, an ALB with an ACM certificate (or Let's Encrypt on Nginx), and HTTP → HTTPS redirects.
- **High availability**: an Auto Scaling group across two AZs behind the ALB, RDS Multi-AZ, and longer backup retention.
- **ECS Fargate** instead of managing Docker on EC2, with rolling or blue/green deploys.
- **Automatic rollback**: if the post-deploy health check fails, redeploy the previous SHA (it's still in ECR).
- **Security scanning in CI**: Trivy for the image and Checkov or tfsec for Terraform, failing the build on high findings.
- **Separate environments**: a `staging` env from the same modules, promoted to `prod` with a manual approval.
- **Slack or PagerDuty** alerts as well as email, and log-based alarms on 5xx rates.

---

## Interview talking points

- **"Walk me through a deploy."** PR → three required checks → merge → OIDC credentials → image tagged with SHA to ECR → SSM Run Command fetches config pinned to that commit → migrate, restart, health check on the box → health check from the internet decides pass or fail. About 50 seconds.
- **"How does GitHub get into AWS with no keys?"** GitHub signs a short-lived OIDC token describing the workflow. AWS STS checks it against an identity provider I created and a role whose trust policy only accepts `main` of this repo, then returns 1-hour credentials. I debugged a subject mismatch with CloudTrail and moved to GitHub's immutable subject format.
- **"Why is the database private?"** It has no public IP and no route to the internet, and its security group only accepts the app server's security group on 5432. Even with the password, you can't reach it from outside.
- **"What happens if a deploy breaks the app?"** `deploy.sh` checks `/health/` on the server and prints the app logs on failure, and the workflow fails if `/health/` doesn't return 200 from the internet. The Route 53 check also fires an alarm within about two minutes. To roll back, revert the commit; the old image is still in ECR.
- **"How do you know it works under load?"** I ran `stress-ng` and watched CPU cross the threshold, the alarm fire, the email arrive, and the OK email arrive on recovery.
- **"What did you get wrong?"** The OIDC subject, the existing OIDC provider, immutable tags on re-runs, `HOME` in Run Command, log groups before `awslogs`. Each one is written up above with the fix.
- **"What would you change for production?"** HTTPS, an ALB with an Auto Scaling group across two AZs, RDS Multi-AZ, automatic rollback, and image and IaC scanning in CI.
- **"How much does it cost and how do you control it?"** About $30 a month running, $0 destroyed. No NAT gateway or load balancer, a budget alert set before building anything, and everything is one `terraform destroy` away.

---

## Repository layout

```text
toga-runway-aws/
├── app/                        # Toga Fashion House (Django), Dockerfile, tests, ruff config
├── deploy/
│   ├── docker-compose.prod.yml # app + Nginx on EC2, logs to CloudWatch
│   ├── nginx.conf              # reverse proxy to Gunicorn
│   └── deploy.sh               # run on the server by the pipeline through SSM
├── infra/
│   ├── bootstrap/              # S3 state bucket (run once, local state)
│   ├── modules/
│   │   ├── network/  ecr/  compute/  secrets/
│   │   └── database/  github-oidc/  monitoring/
│   └── envs/dev/               # wires the modules together, S3 backend
├── .github/workflows/
│   ├── ci.yml                  # every pull request
│   └── deploy.yml              # every merge to main
├── docs/
│   ├── runbook-manual-deploy.md
│   └── screenshots/
└── docker-compose.yml          # local development: Postgres + app + Nginx
```

---

The application is **Toga Fashion House** by [Reuben-jeffery](https://github.com/Reuben-jeffery/TogaFashionHouse). This repository adds the production work around it: containerisation, infrastructure as code, CI/CD, secrets management and monitoring.
