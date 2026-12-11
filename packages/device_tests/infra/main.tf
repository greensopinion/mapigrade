# The Google Cloud resources that `run.sh cloud` needs (design D422 of the
# add-device-tests change). CONTRIBUTING.md describes the setup.

terraform {
  required_version = ">= 1.7"
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 6.0"
    }
  }
}

variable "project_id" {
  description = "The ID of an existing Google Cloud project that has no other use."
  type        = string
}

variable "billing_account" {
  description = "The ID of the billing account that pays for the runs, as `gcloud billing accounts list` prints it."
  type        = string
}

variable "developer" {
  description = "The email address of the Google account that runs the tests."
  type        = string
}

# The billing budget API needs a quota project with a user's credentials.
provider "google" {
  project               = var.project_id
  billing_project       = var.project_id
  user_project_override = true
}

# Reads the project and enables its APIs, which a quota project needs first.
provider "google" {
  alias = "setup"
}

data "google_project" "device_tests" {
  provider   = google.setup
  project_id = var.project_id
}

resource "google_billing_project_info" "device_tests" {
  provider        = google.setup
  project         = data.google_project.device_tests.project_id
  billing_account = var.billing_account
}

resource "google_project_service" "apis" {
  provider = google.setup
  for_each = toset([
    "billingbudgets.googleapis.com",
    "cloudbilling.googleapis.com",
    "cloudresourcemanager.googleapis.com",
    "devicerun.googleapis.com",
    "serviceusage.googleapis.com",
    "storage.googleapis.com",
  ])
  project            = data.google_project.device_tests.project_id
  service            = each.value
  disable_on_destroy = false

  depends_on = [google_billing_project_info.device_tests]
}

resource "google_storage_bucket" "results" {
  name                        = "${data.google_project.device_tests.project_id}-results"
  location                    = "us-central1"
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
  force_destroy               = true

  lifecycle_rule {
    condition {
      age = 30
    }
    action {
      type = "Delete"
    }
  }

  # Without this, deleted objects stay for 7 days and are billed.
  soft_delete_policy {
    retention_duration_seconds = 0
  }

  depends_on = [google_project_service.apis]
}

resource "google_storage_bucket_iam_member" "access" {
  for_each = {
    developer     = "user:${var.developer}"
    service_agent = "serviceAccount:service-${data.google_project.device_tests.number}@gcp-sa-devicerun.iam.gserviceaccount.com"
  }
  bucket = google_storage_bucket.results.name
  role   = "roles/storage.objectUser"
  member = each.value
}

resource "google_billing_budget" "monthly" {
  billing_account = var.billing_account
  display_name    = "Mapigrade device tests"

  budget_filter {
    projects = ["projects/${data.google_project.device_tests.number}"]
  }

  # In the billing account's currency. By default Google Cloud emails the
  # billing account's administrators at each threshold.
  amount {
    specified_amount {
      units = "10"
    }
  }
  threshold_rules {
    threshold_percent = 0.5
  }
  threshold_rules {
    threshold_percent = 1.0
  }

  depends_on = [google_project_service.apis]
}

output "project_id" {
  value = data.google_project.device_tests.project_id
}

output "bucket" {
  value = google_storage_bucket.results.name
}
