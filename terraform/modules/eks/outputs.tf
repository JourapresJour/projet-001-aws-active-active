output "cluster_name" {
  value = aws_eks_cluster.this.name
}

output "cluster_endpoint" {
  value = aws_eks_cluster.this.endpoint
}

output "cluster_certificate_authority_data" {
  value = aws_eks_cluster.this.certificate_authority[0].data
}

output "cluster_version" {
  value = aws_eks_cluster.this.version
}

output "security_group_id" {
  description = "SG partage par le plan de controle, les noeuds et les pods."
  value       = aws_security_group.eks.id
}

output "node_group_asg_name" {
  value = aws_eks_node_group.this.resources[0].autoscaling_groups[0].name
}

output "node_role_arn" {
  value = aws_iam_role.node.arn
}

output "app_role_arn" {
  description = "Role IAM assume par le ServiceAccount via EKS Pod Identity."
  value       = aws_iam_role.app.arn
}

output "pod_identity_association_arn" {
  value = aws_eks_pod_identity_association.app.association_arn
}
