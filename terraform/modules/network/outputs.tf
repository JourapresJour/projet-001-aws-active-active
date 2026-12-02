output "vpc_id" {
  value = aws_vpc.this.id
}

output "vpc_cidr" {
  value = aws_vpc.this.cidr_block
}

output "availability_zones" {
  value = local.azs
}

output "public_subnet_ids" {
  value = aws_subnet.public[*].id
}

output "private_subnet_ids" {
  value = aws_subnet.private[*].id
}

output "private_route_table_ids" {
  value = aws_route_table.private[*].id
}

output "endpoint_security_group_id" {
  value = aws_security_group.endpoints.id
}

# Alias explicite : le SG de l'endpoint DSQL accepte aussi le port 5432
# depuis les noeuds EKS (regle ajoutee par le region-stack).
output "dsql_endpoint_security_group_id" {
  value = aws_security_group.endpoints.id
}
