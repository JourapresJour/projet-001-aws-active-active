#!/usr/bin/env bash
#
# Provisionne l'infrastructure puis deploie l'application.
# Usage :
#   ./scripts/deploy.sh                 # terraform apply interactif
#   ./scripts/deploy.sh --auto-approve  # sans confirmation
#   ./scripts/deploy.sh --infra-only    # Terraform uniquement
#
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

AUTO_APPROVE=0
INFRA_ONLY=0
for arg in "$@"; do
  case "$arg" in
    --auto-approve) AUTO_APPROVE=1 ;;
    --infra-only)   INFRA_ONLY=1 ;;
    -h|--help)
      sed -n '2,9p' "$0"
      exit 0
      ;;
    *) echo "Option inconnue : $arg" >&2; exit 2 ;;
  esac
done

command -v terraform >/dev/null 2>&1 || { echo "terraform est requis" >&2; exit 1; }
command -v aws >/dev/null 2>&1 || { echo "aws CLI est requis" >&2; exit 1; }

if [[ ! -f terraform/terraform.tfvars ]]; then
  printf '[INFO] terraform/terraform.tfvars absent : valeurs par defaut utilisees.\n'
  printf '       Pour personnaliser : cp terraform/terraform.tfvars.example terraform/terraform.tfvars\n\n'
fi

terraform -chdir=terraform init -input=false

if (( AUTO_APPROVE )); then
  terraform -chdir=terraform apply -input=false -auto-approve
else
  terraform -chdir=terraform apply -input=false
fi

if (( INFRA_ONLY )); then
  printf '\nInfrastructure prete. Etape suivante : ./scripts/deploy-app.sh\n'
  exit 0
fi

exec "$ROOT_DIR/scripts/deploy-app.sh"
