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
provider "aws" {
  region              = var.region
  allowed_account_ids = ["980573775279"]
  default_tags {
    tags = { owner = "c2c", purpose = "tfstate-matching-test" }
  }
}
locals {
  name = "c2c-tfstate-test"
}
data "aws_availability_zones" "available" { state = "available" }
data "aws_ami" "al2023" {
  most_recent = true
  owners      = ["amazon"]
  filter {
    name   = "name"
    values = ["al2023-ami-*-x86_64"]
  }
}
resource "aws_vpc" "vpc" {
  cidr_block = "10.20.0.0/16"
  tags       = { Name = "${local.name}-vpc" }
}
resource "aws_subnet" "subnet" {
  vpc_id            = aws_vpc.vpc.id
  cidr_block        = "10.20.1.0/24"
  availability_zone = data.aws_availability_zones.available.names[0]
  tags              = { Name = "${local.name}-subnet" }
}
resource "aws_security_group" "sg" {
  name        = "${local.name}-sg"
  description = "C2C tfstate test - egress only"
  vpc_id      = aws_vpc.vpc.id
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
  tags = { Name = "${local.name}-sg" }
}
resource "aws_iam_role" "vm" {
  name = "${local.name}-vm-role"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Action = "sts:AssumeRole", Principal = { Service = "ec2.amazonaws.com" } }]
  })
}
resource "aws_iam_instance_profile" "vm" {
  name = "${local.name}-vm-profile"
  role = aws_iam_role.vm.name
}
resource "aws_instance" "vm" {
  ami                         = data.aws_ami.al2023.id
  instance_type               = "t3.micro"
  subnet_id                   = aws_subnet.subnet.id
  vpc_security_group_ids      = [aws_security_group.sg.id]
  iam_instance_profile        = aws_iam_instance_profile.vm.name
  associate_public_ip_address = false
  metadata_options {
    http_tokens = "required"
  }
  root_block_device {
    volume_size = 8
    encrypted   = true
  }
  tags = { Name = "${local.name}-vm" }
}
output "resources" {
  value = {
    vm     = aws_instance.vm.id
    vpc    = aws_vpc.vpc.id
    subnet = aws_subnet.subnet.id
    sg     = aws_security_group.sg.id
    role   = aws_iam_role.vm.arn
  }
}
