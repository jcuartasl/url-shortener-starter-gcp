variable "project_id" {
  type        = string
  description = "Google Cloud project ID where all resources are created."
}

variable "region" {
  type        = string
  description = "Region for Cloud Run, Cloud SQL and Artifact Registry."
  default     = "us-central1"
}

variable "backend_image" {
  type        = string
  description = "Full container image reference for the backend service (built and pushed later)."
}

variable "frontend_image" {
  type        = string
  description = "Full container image reference for the frontend service (built and pushed later)."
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
