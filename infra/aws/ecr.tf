# Private Docker registries (Amazon ECR) for the two images.

resource "aws_ecr_repository" "app" {
  for_each             = toset(["linkup-backend", "linkup-web"])
  name                 = each.key
  image_tag_mutability = "MUTABLE" # "latest" is re-pointed on every deploy
  force_delete         = true      # lets terraform destroy remove repos that still hold images

  image_scanning_configuration {
    scan_on_push = true # free basic vulnerability scan
  }
}

# Keep only the 10 newest images so storage stays tiny.
resource "aws_ecr_lifecycle_policy" "keep_10" {
  for_each   = aws_ecr_repository.app
  repository = each.value.name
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
