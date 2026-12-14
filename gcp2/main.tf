terraform {
  required_version = ">= 1.3"
  required_providers {
    google = { source = "hashicorp/google", version = "~> 5.0" }
    random = { source = "hashicorp/random", version = "~> 3.6" }
  }
  # The state bucket is passed at init: -backend-config="bucket=<STATE_BUCKET>"
  # The state object will be <prefix>/default.tfstate
  backend "gcs" {
    prefix = "c2c-tfstate-test-2"
  }
}

variable "project_id" { type = string }
variable "region" {
  type    = string
  default = "us-central1"
}

provider "google" {
  project = var.project_id
  region  = var.region
}

locals {
  name   = "c2c-tfstate-test-2"
  labels = { owner = "c2c", purpose = "tfstate-matching-test" }

  # APIs needed by the resources below. Left enabled on destroy so other
  # workloads in the project are not affected.
  apis = toset([
    "artifactregistry.googleapis.com",
    "bigquery.googleapis.com",
    "logging.googleapis.com",
    "pubsub.googleapis.com",
    "secretmanager.googleapis.com",
  ])
}

resource "google_project_service" "apis" {
  for_each           = local.apis
  service            = each.value
  disable_on_destroy = false
}

# Pub/Sub
resource "google_pubsub_topic" "topic" {
  name       = "${local.name}-topic"
  labels     = local.labels
  depends_on = [google_project_service.apis]
}

resource "google_pubsub_subscription" "sub" {
  name                       = "${local.name}-sub"
  topic                      = google_pubsub_topic.topic.id
  ack_deadline_seconds       = 20
  message_retention_duration = "604800s"
  labels                     = local.labels

  expiration_policy {
    ttl = "" # never expire
  }
}

# BigQuery (dataset IDs allow only letters, numbers and underscores)
resource "google_bigquery_dataset" "ds" {
  dataset_id                 = replace("${local.name}_ds", "-", "_")
  location                   = var.region
  delete_contents_on_destroy = true
  labels                     = local.labels
  depends_on                 = [google_project_service.apis]
}

resource "google_bigquery_table" "events" {
  dataset_id          = google_bigquery_dataset.ds.dataset_id
  table_id            = "events"
  deletion_protection = false
  labels              = local.labels

  schema = jsonencode([
    { name = "id", type = "STRING", mode = "REQUIRED" },
    { name = "created_at", type = "TIMESTAMP", mode = "REQUIRED" },
    { name = "payload", type = "JSON", mode = "NULLABLE" },
  ])
}

# Secret Manager. The generated value is stored in plain text in the tfstate.
resource "random_password" "secret" {
  length  = 24
  special = false
}

resource "google_secret_manager_secret" "secret" {
  secret_id = "${local.name}-secret"
  labels    = local.labels

  replication {
    auto {}
  }

  depends_on = [google_project_service.apis]
}

resource "google_secret_manager_secret_version" "secret" {
  secret      = google_secret_manager_secret.secret.id
  secret_data = random_password.secret.result
}

# Artifact Registry (empty repository)
resource "google_artifact_registry_repository" "repo" {
  repository_id = "${local.name}-repo"
  location      = var.region
  format        = "DOCKER"
  description   = "C2C tfstate test 2"
  labels        = local.labels
  depends_on    = [google_project_service.apis]
}

# Cloud Logging
resource "google_logging_metric" "errors" {
  name        = "${local.name}-pubsub-errors"
  description = "C2C tfstate test 2 - Pub/Sub errors"
  filter      = "resource.type=\"pubsub_topic\" AND resource.labels.topic_id=\"${google_pubsub_topic.topic.name}\" AND severity>=ERROR"

  metric_descriptor {
    metric_kind = "DELTA"
    value_type  = "INT64"
  }

  depends_on = [google_project_service.apis]
}

output "resources" {
  value = {
    topic          = google_pubsub_topic.topic.id
    subscription   = google_pubsub_subscription.sub.id
    dataset        = google_bigquery_dataset.ds.id
    table          = google_bigquery_table.events.id
    secret         = google_secret_manager_secret.secret.id
    repository     = google_artifact_registry_repository.repo.id
    logging_metric = google_logging_metric.errors.id
  }
}
