# Aurora DSQL : deux clusters actifs dans deux regions, appaires via une
# region temoin. Les deux clusters presentent une seule base logique, avec
# coherence forte et sans split-brain : c'est le coeur du projet.

resource "aws_dsql_cluster" "primary" {
  deletion_protection_enabled = var.dsql_deletion_protection

  multi_region_properties {
    witness_region = var.witness_region
  }

  tags = merge(local.common_tags, {
    Name = "${local.name}-dsql-primary"
    Role = "peer-primary"
  })
}

resource "aws_dsql_cluster" "secondary" {
  provider = aws.secondary

  deletion_protection_enabled = var.dsql_deletion_protection

  multi_region_properties {
    witness_region = var.witness_region
  }

  tags = merge(local.common_tags, {
    Name = "${local.name}-dsql-secondary"
    Role = "peer-secondary"
  })
}

# Le peering est symetrique : chaque cluster declare l'autre comme pair.
resource "aws_dsql_cluster_peering" "primary" {
  identifier     = aws_dsql_cluster.primary.identifier
  clusters       = [aws_dsql_cluster.secondary.arn]
  witness_region = var.witness_region

  depends_on = [
    aws_dsql_cluster.primary,
    aws_dsql_cluster.secondary,
  ]
}

resource "aws_dsql_cluster_peering" "secondary" {
  provider = aws.secondary

  identifier     = aws_dsql_cluster.secondary.identifier
  clusters       = [aws_dsql_cluster.primary.arn]
  witness_region = var.witness_region

  depends_on = [
    aws_dsql_cluster.primary,
    aws_dsql_cluster.secondary,
    aws_dsql_cluster_peering.primary,
  ]
}
