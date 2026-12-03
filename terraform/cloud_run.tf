# ---------------------------------------------------------------------------
# Service accounts: one per service, least privilege.
# Each gets secretAccessor on only the secrets it needs, plus cloudsql.client.
# ---------------------------------------------------------------------------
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
# Off the public internet: ingress is INTERNAL, so Cloud Run blocks all public
# internet traffic at the network perimeter (before IAM is even evaluated).
# Only traffic from this project's VPC reaches it, and the frontend egresses
# into that VPC (Direct VPC egress, see below), so its call travels Google's
# internal path and is accepted.
#
# Why allUsers run.invoker instead of the frontend SA only: the frontend app
# authenticates to the backend with the SHARED_SECRET header, not a Google ID
# token (app/frontend/main.py attaches no Authorization bearer token, and we
# must not change it). A frontend-SA-only run.invoker binding would therefore
# 403 every real request. Security instead rests on two layers that DO hold:
# (1) INTERNAL ingress blocks the public internet before IAM, so only VPC
# traffic arrives; (2) the backend rejects any request without the correct
# SHARED_SECRET header. See terraform/README.md for the trade-off.
# ---------------------------------------------------------------------------
resource "google_cloud_run_v2_service" "backend" {
  project  = var.project_id
  name     = "url-shortener-backend"
  location = var.region
  ingress  = "INGRESS_TRAFFIC_INTERNAL"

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

# run.invoker for allUsers. This is NOT public exposure: INTERNAL ingress has
# already dropped every public-internet request before IAM runs, so "allUsers"
# here means "any caller that reached the service", i.e. only VPC traffic. It
# exists so the frontend's token-less calls (SHARED_SECRET header only) are not
# rejected at the IAM layer. The app-level SHARED_SECRET check is the real
# authn between the two services.
resource "google_cloud_run_v2_service_iam_member" "backend_invoker_internal" {
  project  = var.project_id
  location = google_cloud_run_v2_service.backend.location
  name     = google_cloud_run_v2_service.backend.name
  role     = "roles/run.invoker"
  member   = "allUsers"
}

# ---------------------------------------------------------------------------
# Frontend service: public, unauthenticated ingress.
# ---------------------------------------------------------------------------
resource "google_cloud_run_v2_service" "frontend" {
  project  = var.project_id
  name     = "url-shortener-frontend"
  location = var.region
  ingress  = "INGRESS_TRAFFIC_ALL"

  deletion_protection = false

  template {
    service_account = google_service_account.frontend.email

    scaling {
      min_instance_count = 0
      max_instance_count = 2
    }

    # Direct VPC egress: the frontend sends outbound traffic through the VPC so
    # it can reach the backend's INTERNAL-ingress service over Google's internal
    # path. ALL_TRAFFIC routes the backend's run.app request through the VPC;
    # the frontend makes no other outbound calls.
    vpc_access {
      egress = "ALL_TRAFFIC"
      network_interfaces {
        network    = google_compute_network.main.id
        subnetwork = google_compute_subnetwork.main.id
      }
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
    google_compute_subnetwork.main,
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
