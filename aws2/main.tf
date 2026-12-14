terraform {
  required_version = ">= 1.3"
  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 5.0" }
    tls = { source = "hashicorp/tls", version = "~> 4.0" }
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
  name     = "c2c-tfstate-test-2"
  vpc_cidr = "10.30.0.0/16"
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
  cidr_block           = local.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = { Name = "${local.name}-vpc" }
}
# EC2_VPC_DHCP_OPTIONS (dopt-)
resource "aws_vpc_dhcp_options" "dopt" {
  domain_name         = "${local.name}.internal"
  domain_name_servers = ["AmazonProvidedDNS"]
  tags                = { Name = "${local.name}-dopt" }
}
resource "aws_vpc_dhcp_options_association" "dopt" {
  vpc_id          = aws_vpc.vpc.id
  dhcp_options_id = aws_vpc_dhcp_options.dopt.id
}
resource "aws_subnet" "subnet" {
  vpc_id            = aws_vpc.vpc.id
  cidr_block        = "10.30.1.0/24"
  availability_zone = data.aws_availability_zones.available.names[0]
  tags              = { Name = "${local.name}-subnet" }
}
# EC2_INTERNET_GATEWAY (igw-)
resource "aws_internet_gateway" "igw" {
  vpc_id = aws_vpc.vpc.id
  tags   = { Name = "${local.name}-igw" }
}
# EC2_VPC_ROUTE_TABLE (rtb-)
resource "aws_route_table" "rtb" {
  vpc_id = aws_vpc.vpc.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.igw.id
  }
  tags = { Name = "${local.name}-rtb" }
}
resource "aws_route_table_association" "rtb" {
  subnet_id      = aws_subnet.subnet.id
  route_table_id = aws_route_table.rtb.id
}
# EC2_NETWORK_ACL (acl-)
resource "aws_network_acl" "acl" {
  vpc_id     = aws_vpc.vpc.id
  subnet_ids = [aws_subnet.subnet.id]
  ingress {
    rule_no    = 100
    protocol   = "-1"
    action     = "allow"
    cidr_block = local.vpc_cidr
    from_port  = 0
    to_port    = 0
  }
  ingress {
    rule_no    = 110
    protocol   = "tcp"
    action     = "allow"
    cidr_block = "0.0.0.0/0"
    from_port  = 1024
    to_port    = 65535
  }
  egress {
    rule_no    = 100
    protocol   = "-1"
    action     = "allow"
    cidr_block = "0.0.0.0/0"
    from_port  = 0
    to_port    = 0
  }
  tags = { Name = "${local.name}-acl" }
}
resource "aws_security_group" "sg" {
  name        = "${local.name}-sg"
  description = "C2C tfstate test 2 - egress only"
  vpc_id      = aws_vpc.vpc.id
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
  tags = { Name = "${local.name}-sg" }
}
# EC2_NETWORK_INTERFACE (eni-)
resource "aws_network_interface" "eni" {
  subnet_id       = aws_subnet.subnet.id
  private_ips     = ["10.30.1.10"]
  security_groups = [aws_security_group.sg.id]
  description     = "${local.name} standalone ENI"
  tags            = { Name = "${local.name}-eni" }
}
# EC2_KEY_PAIR (key-)
resource "tls_private_key" "key" {
  algorithm = "ED25519"
}
resource "aws_key_pair" "key" {
  key_name   = "${local.name}-key"
  public_key = tls_private_key.key.public_key_openssh
  tags       = { Name = "${local.name}-key" }
}
# AMAZON_EC2_LAUNCH_TEMPLATE (lt-)
resource "aws_launch_template" "lt" {
  name                   = "${local.name}-lt"
  image_id               = data.aws_ami.al2023.id
  instance_type          = "t3.micro"
  key_name               = aws_key_pair.key.key_name
  vpc_security_group_ids = [aws_security_group.sg.id]
  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required"
  }
  block_device_mappings {
    device_name = "/dev/xvda"
    ebs {
      volume_size = 8
      volume_type = "gp3"
      encrypted   = true
    }
  }
  tag_specifications {
    resource_type = "instance"
    tags          = { Name = "${local.name}-vm" }
  }
  tags = { Name = "${local.name}-lt" }
}
output "resources" {
  value = {
    vpc             = aws_vpc.vpc.id
    subnet          = aws_subnet.subnet.id
    route_table     = aws_route_table.rtb.id
    network_acl     = aws_network_acl.acl.id
    internet_gw     = aws_internet_gateway.igw.id
    eni             = aws_network_interface.eni.id
    key_pair_id     = aws_key_pair.key.key_pair_id
    dhcp_options    = aws_vpc_dhcp_options.dopt.id
    launch_template = aws_launch_template.lt.id
    sg              = aws_security_group.sg.id
  }
}
