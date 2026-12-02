output "name" {
  value = aws_elasticache_serverless_cache.this.name
}

output "endpoint_address" {
  value = aws_elasticache_serverless_cache.this.endpoint[0].address
}

output "endpoint_port" {
  value = aws_elasticache_serverless_cache.this.endpoint[0].port
}

output "redis_addr" {
  value = "${aws_elasticache_serverless_cache.this.endpoint[0].address}:${aws_elasticache_serverless_cache.this.endpoint[0].port}"
}

output "security_group_id" {
  value = aws_security_group.cache.id
}
