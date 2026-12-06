output "frontend_url" {
  description = "Public URL of the frontend service."
  value       = google_cloud_run_v2_service.frontend.uri
}

output "backend_url" {
  description = "URL of the backend service (not publicly invokable)."
  value       = google_cloud_run_v2_service.backend.uri
}

output "sql_instance_connection_name" {
  description = "Cloud SQL connection name (PROJECT:REGION:INSTANCE), used in the /cloudsql socket path."
  value       = google_sql_database_instance.postgres.connection_name
}

output "project_id" {
  description = "Google Cloud project ID."
  value       = var.project_id
}

output "github_workload_identity_provider" {
  description = "Value for the GCP_WIF_PROVIDER GitHub Actions variable."
  value       = google_iam_workload_identity_pool_provider.github.name
}

output "github_ci_service_account" {
  description = "Value for the GCP_CI_SERVICE_ACCOUNT GitHub Actions variable."
  value       = google_service_account.github_ci.email
}
