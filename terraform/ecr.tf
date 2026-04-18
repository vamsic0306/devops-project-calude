# ecr.tf
# terraform/ecr.tf
resource "aws_ecr_repository" "backend" {
  name                 = "shopease/backend"
  image_tag_mutability = "MUTABLE"

  image_scanning_configuration { scan_on_push = true }  # Free built-in scanning

  lifecycle { prevent_destroy = true }
}

resource "aws_ecr_repository" "frontend" {
  name                 = "shopease/frontend"
  image_tag_mutability = "MUTABLE"
  image_scanning_configuration { scan_on_push = true }
}

# ECR Lifecycle Policy — keep last 10 images per repo
resource "aws_ecr_lifecycle_policy" "backend" {
  repository = aws_ecr_repository.backend.name
  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "Keep last 10 images"
      selection = {
        tagStatus   = "any"
        countType   = "imageCountMoreThan"
        countNumber = 10
      }
      action = { type = "expire" }
    }]
  })
}

output "ecr_backend_url"  { value = aws_ecr_repository.backend.repository_url }
output "ecr_frontend_url" { value = aws_ecr_repository.frontend.repository_url }
output "cluster_name"     { value = module.eks.cluster_name }