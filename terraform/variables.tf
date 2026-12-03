variable "project_id" {
  type        = string
  description = "Google Cloud project ID where all resources are created."
}

variable "region" {
  type        = string
  description = "Region for Cloud Run, Cloud SQL and Artifact Registry."
  default     = "us-east1"
}

# No resource here consumes a zone: Cloud Run, Cloud SQL and Artifact Registry
# are all regional and use var.region. This variable is declared for
# completeness and to document the intended zone; nothing references it today.
variable "zone" {
  type        = string
  description = "Compute zone (us-east1-a). Unused by the current resources, which are all regional; kept for completeness."
  default     = "us-east1-a"
}

variable "backend_image" {
  type        = string
  description = "Full Artifact Registry image path for the backend, e.g. REGION-docker.pkg.dev/PROJECT/url-shortener/backend:TAG. Build and push it before the first apply (see terraform/README.md, 'Primer apply')."
}

variable "frontend_image" {
  type        = string
  description = "Full Artifact Registry image path for the frontend, e.g. REGION-docker.pkg.dev/PROJECT/url-shortener/frontend:TAG. Build and push it before the first apply (see terraform/README.md, 'Primer apply')."
}

variable "db_tier" {
  type        = string
  description = "Cloud SQL machine tier. Smallest shared-core tier by default."
  default     = "db-f1-micro"
}

variable "db_name" {
  type        = string
  description = "PostgreSQL database name consumed by the backend."
  default     = "shortener"
}

variable "db_user" {
  type        = string
  description = "PostgreSQL user the backend connects as."
  default     = "shortener"
}

variable "evaluator_member" {
  type        = string
  description = "IAM member for the course evaluator (must stay exactly this account)."
  default     = "user:vdrestrepot@unal.edu.co"
}
