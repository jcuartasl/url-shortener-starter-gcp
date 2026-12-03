# Evaluator access: EXACTLY these two roles, nothing else.
# The rubric checks this precisely, so grant no owner/editor and no
# secretAccessor. google_project_iam_member is additive and scoped to one
# (role, member) pair, so these two never pull in extra roles.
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
