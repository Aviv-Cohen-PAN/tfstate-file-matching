terraform {
  required_version = ">= 1.3"
  required_providers {
    google = { source = "hashicorp/google", version = "~> 5.0" }
    random = { source = "hashicorp/random", version = "~> 3.6" }
  }
  # The state bucket is passed at init: -backend-config="bucket=<STATE_BUCKET>"
  # The state object will be <prefix>/default.tfstate
  backend "gcs" {
    prefix = "c2c-tfstate-test"
  }
}

variable "project_id" { type = string }
variable "region" {
  type    = string
  default = "us-central1"
}
variable "zone" {
  type    = string
  default = "us-central1-a"
}

provider "google" {
  project = var.project_id
  region  = var.region
}

locals {
  name   = "c2c-tfstate-test"
  labels = { owner = "c2c", purpose = "tfstate-matching-test" }
}

resource "random_id" "suffix" { byte_length = 3 }

resource "google_compute_network" "vpc" {
  name                    = "${local.name}-vpc"
  auto_create_subnetworks = false
}

resource "google_compute_subnetwork" "subnet" {
  name          = "${local.name}-subnet"
  region        = var.region
  network       = google_compute_network.vpc.id
  ip_cidr_range = "10.10.0.0/24"
}

resource "google_compute_firewall" "iap_ssh" {
  name          = "${local.name}-iap-ssh"
  network       = google_compute_network.vpc.id
  source_ranges = ["35.235.240.0/20"] # IAP only
  allow {
    protocol = "tcp"
    ports    = ["22"]
  }
}

resource "google_service_account" "vm" {
  account_id   = "${local.name}-vm"
  display_name = "C2C tfstate test VM"
}

resource "google_compute_instance" "vm" {
  name         = "${local.name}-vm"
  machine_type = "e2-micro"
  zone         = var.zone
  labels       = local.labels

  boot_disk {
    initialize_params {
      image = "debian-cloud/debian-12"
      size  = 10
    }
  }

  network_interface {
    subnetwork = google_compute_subnetwork.subnet.id # no external IP
  }

  service_account {
    email  = google_service_account.vm.email
    scopes = ["cloud-platform"]
  }

  shielded_instance_config {
    enable_secure_boot = true
  }
}

resource "google_storage_bucket" "data" {
  name                        = "${local.name}-data-${random_id.suffix.hex}"
  location                    = var.region
  uniform_bucket_level_access = true
  force_destroy               = true
  labels                      = local.labels
}

output "resources" {
  value = {
    vm      = google_compute_instance.vm.self_link
    bucket  = google_storage_bucket.data.url
    network = google_compute_network.vpc.self_link
    sa      = google_service_account.vm.email
  }
}
