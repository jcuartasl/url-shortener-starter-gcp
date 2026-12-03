# This file configures the backend for Terraform state storage.
terraform {
  backend "gcs" {
    bucket = "bucket-tfstate-url-shortener"
    prefix = "terraform/state"
  }
}
