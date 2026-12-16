terraform {
  required_version = ">= 1.3"
  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 5.0" }
  }
}

variable "region" {
  type    = string
  default = "us-east-1"
}

variable "name_suffix" {
  description = "Makes the bucket names globally unique"
  type        = string
}

provider "aws" {
  region              = var.region
  allowed_account_ids = ["980573775279"]
  default_tags {
    tags = { owner = "c2c", purpose = "tfstate-matching-test" }
  }
}

# U: the address exists only in this repository. It makes the state file trace into this repository.
resource "aws_s3_bucket" "tiebreak_unique" {
  bucket = "c2c-tiebreak-unique-${var.name_suffix}"
}

# D: the same address also exists in repository B. One real bucket, two IaC candidates.
resource "aws_s3_bucket" "tiebreak_shared" {
  bucket = "c2c-tiebreak-shared-${var.name_suffix}"
}
