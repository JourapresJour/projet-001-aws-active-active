terraform {
  required_version = ">= 1.10.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }

  # Backend local par defaut (fichier terraform.tfstate dans ce dossier).
  # Pour une equipe, copier backend.tf.example vers backend.tf et adapter.
}

# Garde-fou : les trois regions DSQL doivent etre distinctes et supportees.
resource "terraform_data" "region_guard" {
  lifecycle {
    precondition {
      condition = (
        var.primary_region != var.secondary_region &&
        var.witness_region != var.primary_region &&
        var.witness_region != var.secondary_region
      )
      error_message = "primary_region, secondary_region et witness_region doivent etre trois regions distinctes (cluster DSQL multi-region + temoin)."
    }

  }
}
