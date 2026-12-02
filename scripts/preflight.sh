#!/usr/bin/env bash
#
# Verification prealable : outils, identite AWS et permissions minimales.
# Aucun appel d'ecriture : ce script ne cree rien et ne coute rien.
#
set -uo pipefail

PRIMARY_REGION="${PRIMARY_REGION:-us-east-1}"
SECONDARY_REGION="${SECONDARY_REGION:-us-west-2}"

RED=$'\033[31m'; GREEN=$'\033[32m'; YELLOW=$'\033[33m'; BOLD=$'\033[1m'; RESET=$'\033[0m'
FAILURES=0
WARNINGS=0

ok()   { printf '%s[ OK ]%s %s\n'   "$GREEN"  "$RESET" "$*"; }
warn() { printf '%s[WARN]%s %s\n'   "$YELLOW" "$RESET" "$*"; WARNINGS=$((WARNINGS + 1)); }
fail() { printf '%s[FAIL]%s %s\n'   "$RED"    "$RESET" "$*"; FAILURES=$((FAILURES + 1)); }
section() { printf '\n%s%s%s\n' "$BOLD" "$*" "$RESET"; }

section "1. Outils"
for tool in aws terraform kubectl python; do
  if command -v "$tool" >/dev/null 2>&1; then
    ok "$tool : $(command -v "$tool")"
  else
    fail "$tool introuvable dans le PATH"
  fi
done

if command -v docker >/dev/null 2>&1; then
  ok "docker : $(docker --version 2>/dev/null | head -n1)"
elif command -v podman >/dev/null 2>&1; then
  ok "podman : $(podman --version 2>/dev/null | head -n1)"
else
  fail "docker (ou podman) requis pour construire l'image applicative"
fi

if command -v terraform >/dev/null 2>&1; then
  TF_VERSION="$(terraform version -json 2>/dev/null | python -c 'import json,sys; print(json.load(sys.stdin).get("terraform_version","?"))' 2>/dev/null || echo "?")"
  case "$TF_VERSION" in
    1.[0-8].*) fail "Terraform $TF_VERSION : 1.9+ requis" ;;
    *) ok "Terraform $TF_VERSION" ;;
  esac
fi

section "2. Identite AWS"
if IDENTITY="$(aws sts get-caller-identity --output json 2>&1)"; then
  ACCOUNT="$(printf '%s' "$IDENTITY" | python -c 'import json,sys; print(json.load(sys.stdin)["Account"])' 2>/dev/null)"
  ARN="$(printf '%s' "$IDENTITY" | python -c 'import json,sys; print(json.load(sys.stdin)["Arn"])' 2>/dev/null)"
  ok "Compte $ACCOUNT"
  ok "Principal $ARN"
else
  fail "aws sts get-caller-identity a echoue : $IDENTITY"
  printf '\n%sConfigurez des credentials AWS avant de continuer.%s\n' "$YELLOW" "$RESET"
  exit 1
fi

section "3. Permissions minimales (lecture seule)"
check_read() {
  local label="$1"; shift
  local out
  if out="$("$@" 2>&1)"; then
    ok "$label"
  else
    fail "$label -> $(printf '%s' "$out" | tr '\n' ' ' | cut -c1-320)"
  fi
}

check_read "EC2 DescribeVpcs ($PRIMARY_REGION)" aws ec2 describe-vpcs --region "$PRIMARY_REGION" --max-items 1 --query 'Vpcs[0].VpcId'
check_read "EC2 DescribeAvailabilityZones ($PRIMARY_REGION)" aws ec2 describe-availability-zones --region "$PRIMARY_REGION" --query 'AvailabilityZones[0].ZoneName'
check_read "EKS ListClusters ($PRIMARY_REGION)" aws eks list-clusters --region "$PRIMARY_REGION" --max-items 1
check_read "ElastiCache DescribeServerlessCaches ($PRIMARY_REGION)" aws elasticache describe-serverless-caches --region "$PRIMARY_REGION" --max-items 1
check_read "ECR DescribeRepositories ($PRIMARY_REGION)" aws ecr describe-repositories --region "$PRIMARY_REGION" --max-items 1
check_read "IAM ListRoles" aws iam list-roles --max-items 1 --query 'Roles[0].RoleName'
check_read "Route 53 ListHostedZones" aws route53 list-hosted-zones --max-items 1 --query 'HostedZones[0].Id'
check_read "CloudFront ListDistributions" aws cloudfront list-distributions --max-items 1 --query 'DistributionList.Quantity'

# DSQL : un identifiant invalide doit renvoyer ValidationException.
# Une AccessDenied signifie que le service est bloque (SCP ou politique IAM).
DSQL_OUT="$(aws dsql get-cluster --region "$PRIMARY_REGION" --identifier 00000000000000000000000000 2>&1)"
if printf '%s' "$DSQL_OUT" | grep -qi "AccessDenied\|not authorized\|explicit deny"; then
  fail "Aurora DSQL est bloque pour ce principal : $(printf '%s' "$DSQL_OUT" | tr '\n' ' ' | cut -c1-320)"
else
  ok "Aurora DSQL GetCluster joignable (ValidationException/NotFound attendu)"
fi

check_read "Region secondaire accessible ($SECONDARY_REGION)" aws ec2 describe-vpcs --region "$SECONDARY_REGION" --max-items 1 --query 'Vpcs[0].VpcId'

section "4. Domaine et TLS"
if [[ -n "${DOMAIN_NAME:-}" ]]; then
  ok "DOMAIN_NAME=$DOMAIN_NAME : Route 53 + ACM seront configures"
else
  warn "DOMAIN_NAME vide : deploiement sans DNS/TLS public, demo via URL CloudFront (aucune zone Route 53 ne sera creee)"
fi

section "Resultat"
if (( FAILURES > 0 )); then
  printf '%s%d verification(s) en echec, %d avertissement(s).%s\n' "$RED" "$FAILURES" "$WARNINGS" "$RESET"
  printf '\nSi les erreurs mentionnent "explicit deny in a service control policy" (SCP),\n'
  printf 'le compte AWS courant est verrouille par son organisation : utilisez un compte\n'
  printf 'sandbox autorise (EC2, EKS, ElastiCache, ECR, DSQL, Route 53, CloudFront).\n'
  exit 1
fi

printf '%sToutes les verifications sont passees (%d avertissement(s)).%s\n' "$GREEN" "$WARNINGS" "$RESET"
printf 'Etape suivante : terraform -chdir=terraform init && terraform -chdir=terraform apply\n'
