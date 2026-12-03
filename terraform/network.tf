# ---------------------------------------------------------------------------
# Private network for frontend -> backend traffic.
#
# The backend's ingress is INTERNAL (see cloud_run.tf): the public internet
# cannot reach it. For the frontend to still call it, the frontend egresses
# into this VPC with Direct VPC egress (see cloud_run.tf, vpc_access block),
# so its request to the backend's run.app URL travels Google's internal path
# and is accepted by the backend's internal ingress.
#
# This is the modern, GA service-to-service pattern for Cloud Run and needs no
# Serverless VPC Access connector. A full internal HTTP(S) Load Balancer (URL
# map, target proxy, forwarding rule) would also work but is disproportionate
# for one internal call; see terraform/README.md for the trade-off.
# ---------------------------------------------------------------------------
resource "google_compute_network" "main" {
  project                 = var.project_id
  name                    = "url-shortener-vpc"
  auto_create_subnetworks = false

  depends_on = [google_project_service.enabled]
}

resource "google_compute_subnetwork" "main" {
  project       = var.project_id
  name          = "url-shortener-subnet"
  region        = var.region
  network       = google_compute_network.main.id
  ip_cidr_range = "10.8.0.0/28"
}
