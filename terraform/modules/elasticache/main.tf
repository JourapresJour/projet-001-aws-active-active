resource "aws_security_group" "cache" {
  name        = "${var.name}-cache"
  description = "Acces au cache ElastiCache Serverless ${var.name}"
  vpc_id      = var.vpc_id

  egress {
    description = "Sortie du cache"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(var.tags, {
    Name = "${var.name}-cache"
  })
}

resource "aws_vpc_security_group_ingress_rule" "redis_from_nodes" {
  security_group_id            = aws_security_group.cache.id
  description                  = "Redis/Valkey depuis les noeuds EKS"
  referenced_security_group_id = var.node_security_group_id
  from_port                    = 6379
  to_port                      = 6379
  ip_protocol                  = "tcp"
}

resource "aws_elasticache_serverless_cache" "this" {
  name                 = substr("${var.name}-cache", 0, 40)
  engine               = var.engine
  major_engine_version = var.engine_version
  description          = "Sessions et donnees chaudes - ${var.name}"
  subnet_ids           = var.subnet_ids
  security_group_ids   = [aws_security_group.cache.id]

  cache_usage_limits {
    data_storage {
      maximum = var.max_data_gb
      unit    = "GB"
    }

    ecpu_per_second {
      maximum = var.max_ecpu
    }
  }

  daily_snapshot_time      = "03:00"
  snapshot_retention_limit = 1

  tags = merge(var.tags, {
    Name = "${var.name}-cache"
  })
}
