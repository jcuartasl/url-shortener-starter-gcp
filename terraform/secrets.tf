# Secrets for the project. These are used by the backend and frontend services to
# connect to the database and to each other. The secrets are stored in Secret
# Manager, and the service accounts are granted access to the secrets they need.
resource "random_password" "shared_secret" {
  length  = 32
  special = false
}

resource "google_secret_manager_secret" "db_password" {
  project   = var.project_id
  secret_id = "DB_PASSWORD"

  replication {
    auto {}
  }

  depends_on = [google_project_service.enabled]
}

resource "google_secret_manager_secret_version" "db_password" {
  secret      = google_secret_manager_secret.db_password.id
  secret_data = random_password.db.result
}

resource "google_secret_manager_secret" "shared_secret" {
  project   = var.project_id
  secret_id = "SHARED_SECRET"

  replication {
    auto {}
  }

  depends_on = [google_project_service.enabled]
}

resource "google_secret_manager_secret_version" "shared_secret" {
  secret      = google_secret_manager_secret.shared_secret.id
  secret_data = random_password.shared_secret.result
}
