# The evaluator service account is used by Vincent to review the 
# project. It needs only the viewer role to see the resources and the
# projectDeleter role to delete the project after the review is done.
resource "google_project_iam_member" "evaluator_viewer" {
  project = var.project_id
  role    = "roles/viewer"
  member  = var.evaluator_member
}

resource "google_project_iam_member" "evaluator_project_deleter" {
  project = var.project_id
  role    = "roles/resourcemanager.projectDeleter"
  member  = var.evaluator_member
}
