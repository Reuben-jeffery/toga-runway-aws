terraform {
  backend "s3" {
    bucket       = "toga-runway-tfstate-737710549266"
    key          = "dev/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }
}
