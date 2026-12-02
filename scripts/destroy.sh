#!/usr/bin/env bash
#
# Detruit toute l'infrastructure Terraform.
# Verifier que dsql_deletion_protection = false dans terraform.tfvars.
#
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

command -v terraform >/dev/null 2>&1 || { echo "terraform est requis" >&2; exit 1; }

printf '%sAttention :%s cette commande supprime VPC, EKS, ALB, ElastiCache,\n' $'\033[33m' $'\033[0m'
printf 'les clusters Aurora DSQL appaires, les repositories ECR (images incluses)\n'
printf 'et, si elle a ete creee par Terraform, la zone Route 53.\n\n'

if [[ "${1:-}" != "--auto-approve" ]]; then
  read -r -p "Taper 'destroy' pour confirmer : " answer
  [[ "$answer" == "destroy" ]] || { echo "Annule."; exit 1; }
fi

ARGS=()
if [[ "${1:-}" == "--auto-approve" ]]; then
  ARGS+=("-auto-approve")
fi

terraform -chdir=terraform destroy "${ARGS[@]}"
