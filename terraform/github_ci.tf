# Keyless authentication for GitHub Actions (Workload Identity Federation).
# The CI pipeline exchanges its short-lived GitHub OIDC token for a GCP access
# token and impersonates a service account that can only push images to the
# Artifact Registry repository. No service account key is ever created.
#
# Note: a deleted pool or provider ID stays reserved for 30 days. After a
# `terraform destroy`, a re-apply within that window must undelete it or use
# a different ID.

resource "google_iam_workload_identity_pool" "github" {
  project                   = var.project_id
  workload_identity_pool_id = "github"
  display_name              = "GitHub Actions"
  description               = "Identities issued by GitHub Actions OIDC."

  depends_on = [google_project_service.enabled]
}

resource "google_iam_workload_identity_pool_provider" "github" {
  project                            = var.project_id
  workload_identity_pool_id          = google_iam_workload_identity_pool.github.workload_identity_pool_id
  workload_identity_pool_provider_id = "github-oidc"
  display_name                       = "GitHub OIDC"

  attribute_mapping = {
    "google.subject"       = "assertion.sub"
    "attribute.repository" = "assertion.repository"
    "attribute.ref"        = "assertion.ref"
  }

  # Only tokens issued for this repository can use the provider.
  attribute_condition = "assertion.repository == \"${var.github_repository}\""

  oidc {
    issuer_uri = "https://token.actions.githubusercontent.com"
  }
}

resource "google_service_account" "github_ci" {
  project      = var.project_id
  account_id   = "github-ci"
  display_name = "GitHub Actions CI (image push only)"
}

# Least privilege: write access to this one repository, nothing else.
resource "google_artifact_registry_repository_iam_member" "github_ci_writer" {
  project    = var.project_id
  location   = google_artifact_registry_repository.images.location
  repository = google_artifact_registry_repository.images.name
  role       = "roles/artifactregistry.writer"
  member     = "serviceAccount:${google_service_account.github_ci.email}"
}

# Lets workflows of this repository impersonate the service account.
# The workflow itself only authenticates on pushes to main.
resource "google_service_account_iam_member" "github_ci_wif" {
  service_account_id = google_service_account.github_ci.name
  role               = "roles/iam.workloadIdentityUser"
  member             = "principalSet://iam.googleapis.com/${google_iam_workload_identity_pool.github.name}/attribute.repository/${var.github_repository}"
}
