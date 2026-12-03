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
