output "cluster_name" {
  value = module.eks.cluster_name
}

output "cluster_endpoint" {
  value = module.eks.cluster_endpoint
}

output "alb_dns_name" {
  value = module.alb.alb_dns_name
}

output "alb_zone_id" {
  value = module.alb.alb_zone_id
}

output "alb_arn" {
  value = module.alb.alb_arn
}

output "target_group_arn" {
  value = module.alb.target_group_arn
}

output "app_role_arn" {
  value = module.eks.app_role_arn
}

output "node_security_group_id" {
  value = module.eks.security_group_id
}

output "redis_endpoint" {
  value = module.cache.redis_addr
}

output "cache_name" {
  value = module.cache.name
}
