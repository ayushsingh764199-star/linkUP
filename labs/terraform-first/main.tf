terraform {
  required_providers {
    local = {
      source  = "hashicorp/local"
      version = "~> 2.5"
    }
  }
}

variable "friend" {
  description = "Who should the note greet?"
  type        = string
  default     = "Ayush"
}

resource "local_file" "note" {
  filename = "${path.module}/note.txt"
  content  = "Hello ${var.friend}, Terraform made this file.\n"
}

output "where" {
  value = local_file.note.filename
}
