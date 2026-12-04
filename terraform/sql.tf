resource "google_sql_database_instance" "postgres" {
  project          = var.project_id
  name             = "url-shortener-pg"
  region           = var.region
  database_version = "POSTGRES_15"

  deletion_protection = false

  settings {
    tier              = var.db_tier
    availability_type = "ZONAL"
    disk_type         = "PD_HDD"
    disk_size         = 10
    disk_autoresize   = false

    backup_configuration {
      enabled = false
    }

    ip_configuration {
      # Public IP enabled for provisioning/admin. The Cloud SQL API rejects an
      # instance with no connectivity mode (no public IP, private IP, or PSC).
      # This does not change how the app connects: the backend still reaches the
      # instance through the Cloud SQL Unix socket (/cloudsql/<connection_name>)
      # using the cloudsql.client IAM role and the DB user's Secret Manager
      # password. No authorized networks are opened.
      ipv4_enabled = true
    }
  }

  depends_on = [google_project_service.enabled]
}

resource "google_sql_database" "shortener" {
  project  = var.project_id
  name     = var.db_name
  instance = google_sql_database_instance.postgres.name
}

# Password for the DB user: generated, never written in plaintext in .tf.
resource "random_password" "db" {
  length  = 32
  special = false
}

resource "google_sql_user" "shortener" {
  project  = var.project_id
  name     = var.db_user
  instance = google_sql_database_instance.postgres.name
  password = random_password.db.result
}
