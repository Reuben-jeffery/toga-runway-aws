# Runbook: manual deployment (Phase 4)

The first deployment, done by hand. Phase 5's GitHub Actions pipeline automates these same steps.

## 1. Build the environment (your PC)

    terraform -chdir=infra/envs/dev apply

Outputs used below: `server_instance_id`, `server_public_ip`, `ecr_repository_url`, `db_endpoint`.

## 2. Build and push the image, tagged with the git commit SHA (your PC)

    aws ecr get-login-password --region us-east-1 | docker login --username AWS --password-stdin <account>.dkr.ecr.us-east-1.amazonaws.com
    IMAGE=<ecr_repository_url>:$(git rev-parse --short HEAD)
    docker build -t "$IMAGE" ./app && docker push "$IMAGE"

ECR tags are immutable, so each SHA can be pushed only once.

## 3. Open a shell on the server (no SSH, no port 22)

    aws ssm start-session --target <server_instance_id> --region us-east-1

## 4. Fetch the deploy files, pinned to a commit (server)

    sudo mkdir -p /opt/toga && cd /opt/toga
    sudo curl -fsSL -o docker-compose.prod.yml https://raw.githubusercontent.com/Reuben-jeffery/toga-runway-aws/<commit>/deploy/docker-compose.prod.yml
    sudo curl -fsSL -o nginx.conf https://raw.githubusercontent.com/Reuben-jeffery/toga-runway-aws/<commit>/deploy/nginx.conf

## 5. Write .env from SSM Parameter Store (server)

Secrets are read with the instance role and never shown or committed. `.env` is root-only (chmod 600).

    DB_PASS=$(aws ssm get-parameter --region us-east-1 --name /toga-runway-aws/dev/db_password --with-decryption --query Parameter.Value --output text)
    DJ_KEY=$(aws ssm get-parameter --region us-east-1 --name /toga-runway-aws/dev/django_secret_key --with-decryption --query Parameter.Value --output text)
    # write IMAGE, DEBUG=false, SECRET_KEY, DATABASE_URL (postgres://toga_admin:...@<db_endpoint>:5432/toga?sslmode=require),
    # ALLOWED_HOSTS=<server_public_ip>,localhost and CSRF_TRUSTED_ORIGINS to /opt/toga/.env with sudo tee, then:
    sudo chmod 600 /opt/toga/.env && unset DB_PASS DJ_KEY

## 6. Pull, migrate, start (server)

    aws ecr get-login-password --region us-east-1 | sudo docker login --username AWS --password-stdin <account>.dkr.ecr.us-east-1.amazonaws.com
    cd /opt/toga
    sudo docker compose -f docker-compose.prod.yml pull
    sudo docker compose -f docker-compose.prod.yml run --rm app python manage.py migrate --noinput
    sudo docker compose -f docker-compose.prod.yml up -d

## 7. Verify

    curl -s -w "\nHTTP %{http_code}\n" http://localhost/health/          # on the server
    curl -s -w "\nHTTP %{http_code}\n" http://<server_public_ip>/health/  # from anywhere

Expected: `{"status": "ok", "database": "ok"}` and HTTP 200. Checked on 7 Dec 2026 from a PC browser and a phone on mobile data.

## Gotchas

- Session Manager sessions time out when idle, and a new session doesn't start in /opt/toga, so `cd /opt/toga` first.
- ssm-user needs `sudo` for every docker command.
- Run migrations before `up -d`, so the app never starts against an empty database.
