# Artifact Registry for Docker images
# This service allows us to store the frontend and backend docker images
# in a private repository, which is required for Cloud Run to pull them. 
resource "google_artifact_registry_repository" "images" {
  project       = var.project_id
  location      = var.region
  repository_id = "url-shortener"
  description   = "Docker images for the url-shortener frontend and backend."
  format        = "DOCKER"

  depends_on = [google_project_service.enabled]
}
