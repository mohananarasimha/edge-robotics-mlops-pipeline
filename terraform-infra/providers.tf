provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project   = "Robotics-MLOps"
      ManagedBy = "Terraform"
    }
  }
}

provider "awscc" {
  region = var.aws_region
}
