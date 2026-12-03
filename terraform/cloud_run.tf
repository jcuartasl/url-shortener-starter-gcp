# The backend and frontend services each run in their own Cloud Run service
# with their own service account. The backend service account needs access to
# the Cloud SQL instance and the secrets; the frontend service account needs
# access only to the shared secret. The backend service is private and can be
# invoked only by the frontend service account; the frontend service is public.
resource "google_service_account" "backend" {
  project      = var.project_id
  account_id   = "url-shortener-backend"
  display_name = "url-shortener backend"
  depends_on   = [google_project_service.enabled]
}

resource "google_service_account" "frontend" {
  project      = var.project_id
  account_id   = "url-shortener-frontend"
  display_name = "url-shortener frontend"
  depends_on   = [google_project_service.enabled]
}

# Backend needs both secrets and Cloud SQL access.
resource "google_secret_manager_secret_iam_member" "backend_db_password" {
  project   = var.project_id
  secret_id = google_secret_manager_secret.db_password.secret_id
  role      = "roles/secretmanager.secretAccessor"
  member    = "serviceAccount:${google_service_account.backend.email}"
}

resource "google_secret_manager_secret_iam_member" "backend_shared_secret" {
  project   = var.project_id
  secret_id = google_secret_manager_secret.shared_secret.secret_id
  role      = "roles/secretmanager.secretAccessor"
  member    = "serviceAccount:${google_service_account.backend.email}"
}

resource "google_project_iam_member" "backend_cloudsql_client" {
  project = var.project_id
  role    = "roles/cloudsql.client"
  member  = "serviceAccount:${google_service_account.backend.email}"
}

# Frontend needs only the shared secret (it never touches the DB).
resource "google_secret_manager_secret_iam_member" "frontend_shared_secret" {
  project   = var.project_id
  secret_id = google_secret_manager_secret.shared_secret.secret_id
  role      = "roles/secretmanager.secretAccessor"
  member    = "serviceAccount:${google_service_account.frontend.email}"
}

# ---------------------------------------------------------------------------
# Backend service.
# Ingress is ALL and the only run.invoker grant is the frontend's service
# account. Two controls guard it, one platform-level and one app-level; see
# terraform/README.md for the honest trade-off between them.
# ---------------------------------------------------------------------------
resource "google_cloud_run_v2_service" "backend" {
  project  = var.project_id
  name     = "url-shortener-backend"
  location = var.region
  ingress  = "INGRESS_TRAFFIC_ALL"

  labels = {
    app  = "url-shortener"
    role = "backend"
  }

  deletion_protection = false

  template {
    service_account = google_service_account.backend.email

    scaling {
      min_instance_count = 0
      max_instance_count = 2
    }

    # Mount the Cloud SQL instance so DB_HOST can be the /cloudsql socket path.
    volumes {
      name = "cloudsql"
      cloud_sql_instance {
        instances = [google_sql_database_instance.postgres.connection_name]
      }
    }

    containers {
      image = var.backend_image

      volume_mounts {
        name       = "cloudsql"
        mount_path = "/cloudsql"
      }

      # Unix socket path for the Cloud SQL Postgres connection.
      env {
        name  = "DB_HOST"
        value = "/cloudsql/${google_sql_database_instance.postgres.connection_name}"
      }
      env {
        name  = "DB_NAME"
        value = var.db_name
      }
      env {
        name  = "DB_USER"
        value = var.db_user
      }
      env {
        name = "DB_PASSWORD"
        value_source {
          secret_key_ref {
            secret  = google_secret_manager_secret.db_password.secret_id
            version = "latest"
          }
        }
      }
      env {
        name = "SHARED_SECRET"
        value_source {
          secret_key_ref {
            secret  = google_secret_manager_secret.shared_secret.secret_id
            version = "latest"
          }
        }
      }
    }
  }

  depends_on = [
    google_project_service.enabled,
    google_secret_manager_secret_version.db_password,
    google_secret_manager_secret_version.shared_secret,
    google_secret_manager_secret_iam_member.backend_db_password,
    google_secret_manager_secret_iam_member.backend_shared_secret,
    google_sql_user.shortener,
  ]
}

# Only the frontend's service account may invoke the backend (platform-level
# control). Note the app sends x-shared-secret but no Google ID token, so this
# IAM binding does not actually gate the frontend's real calls today; see
# terraform/README.md for what it does and does not buy.
resource "google_cloud_run_v2_service_iam_member" "backend_invoker_frontend" {
  project  = var.project_id
  location = google_cloud_run_v2_service.backend.location
  name     = google_cloud_run_v2_service.backend.name
  role     = "roles/run.invoker"
  member   = "serviceAccount:${google_service_account.frontend.email}"
}

# ---------------------------------------------------------------------------
# Frontend service: public, unauthenticated ingress.
# ---------------------------------------------------------------------------
resource "google_cloud_run_v2_service" "frontend" {
  project  = var.project_id
  name     = "url-shortener-frontend"
  location = var.region
  ingress  = "INGRESS_TRAFFIC_ALL"

  labels = {
    app  = "url-shortener"
    role = "frontend"
  }

  deletion_protection = false

  template {
    service_account = google_service_account.frontend.email

    scaling {
      min_instance_count = 0
      max_instance_count = 2
    }

    containers {
      image = var.frontend_image

      env {
        name  = "BACKEND_URL"
        value = google_cloud_run_v2_service.backend.uri
      }
      env {
        name = "SHARED_SECRET"
        value_source {
          secret_key_ref {
            secret  = google_secret_manager_secret.shared_secret.secret_id
            version = "latest"
          }
        }
      }
    }
  }

  depends_on = [
    google_project_service.enabled,
    google_secret_manager_secret_version.shared_secret,
    google_secret_manager_secret_iam_member.frontend_shared_secret,
  ]
}

# Anyone on the internet may invoke the frontend.
resource "google_cloud_run_v2_service_iam_member" "frontend_public" {
  project  = var.project_id
  location = google_cloud_run_v2_service.frontend.location
  name     = google_cloud_run_v2_service.frontend.name
  role     = "roles/run.invoker"
  member   = "allUsers"
}
