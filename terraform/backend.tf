# Remote state in a GCS bucket.
#
# The bucket is NOT created by Terraform (Terraform cannot create the bucket it
# needs to boot). The owner creates it by hand (see terraform/README.md) and
# supplies the bucket name at init time with a PARTIAL backend config:
#
#   terraform init -backend-config="bucket=YOUR_STATE_BUCKET_NAME"
#
# Optionally also pass -backend-config="prefix=url-shortener" to namespace the
# state. Nothing secret lives here; the bucket name is the only value the owner
# fills, and it is provided at init, never committed.
terraform {
  backend "gcs" {
    # bucket  = supplied at init via -backend-config
    prefix = "url-shortener"
  }
}
