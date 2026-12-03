# Enable every API the downstream resources need. Newly enabled APIs take a few
# seconds to propagate, so downstream resources depend_on these to reduce the
# 403 / IAM_PERMISSION_DENIED race the README warns about.
locals {
  required_apis = [
    "run.googleapis.com",
    "sqladmin.googleapis.com",
    "secretmanager.googleapis.com",
    "artifactregistry.googleapis.com",
    "cloudbuild.googleapis.com",
    "iam.googleapis.com",
    "compute.googleapis.com",
    "servicenetworking.googleapis.com",
  ]
}

resource "google_project_service" "enabled" {
  for_each = toset(local.required_apis)

  project = var.project_id
  service = each.value

  # Keep APIs enabled if the config is destroyed; disabling them can break other
  # resources in a shared project.
  disable_on_destroy         = false
  disable_dependent_services = false
}
