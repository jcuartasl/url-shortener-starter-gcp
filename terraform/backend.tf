# Remote state in a GCS bucket.
#
# The bucket is NOT created by Terraform (Terraform cannot create the bucket it
# needs to boot). The owner created it by hand (see terraform/README.md):
#
#   bucket   = bucket-tfstate-url-shortener
#   location = US-EAST1 (regional) -- matches region us-east1
#   uniform_bucket_level_access = true, public_access_prevention = enforced
#
# Nothing secret lives here: the bucket name is public and the state objects
# themselves are kept in a private, access-prevented bucket.
terraform {
  backend "gcs" {
    bucket = "bucket-tfstate-url-shortener"
    prefix = "terraform/state"
  }
}
