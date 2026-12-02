#!/usr/bin/env bash
#
# Construit l'image, la pousse dans les deux ECR, configure kubectl et
# deploie l'API dans les deux clusters EKS. Terraform doit avoir ete applique.
#
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

RED=$'\033[31m'; GREEN=$'\033[32m'; YELLOW=$'\033[33m'; RESET=$'\033[0m'
info() { printf '%s==>%s %s\n' "$GREEN" "$RESET" "$*"; }
die()  { printf '%s[ERREUR]%s %s\n' "$RED" "$RESET" "$*" >&2; exit 1; }

for tool in terraform aws kubectl python; do
  command -v "$tool" >/dev/null 2>&1 || die "$tool est requis"
done

if command -v docker >/dev/null 2>&1; then
  CONTAINER_BIN="docker"
elif command -v podman >/dev/null 2>&1; then
  CONTAINER_BIN="podman"
else
  die "docker ou podman est requis pour construire l'image"
fi

CONFIG_JSON="$(terraform -chdir=terraform output -json regional_config)" || die "impossible de lire les sorties Terraform (apply effectue ?)"
PROJECT_JSON="$(terraform -chdir=terraform output -json project)"

json_value() {
  # json_value <primary|secondary> <champ>
  printf '%s' "$CONFIG_JSON" | python -c "import json,sys; print(json.load(sys.stdin)['$1']['$2'])"
}
PROJECT_NAME="$(printf '%s' "$PROJECT_JSON" | python -c 'import json,sys; print(json.load(sys.stdin)["name"])')"

APP_JSON="$(terraform -chdir=terraform output -json app)"
NS="$(printf '%s' "$APP_JSON" | python -c 'import json,sys; print(json.load(sys.stdin)["namespace"])')"
SA="$(printf '%s' "$APP_JSON" | python -c 'import json,sys; print(json.load(sys.stdin)["service_account"])')"
REPLICAS="$(printf '%s' "$APP_JSON" | python -c 'import json,sys; print(json.load(sys.stdin)["replicas"])')"
NODE_PORT="$(printf '%s' "$APP_JSON" | python -c 'import json,sys; print(json.load(sys.stdin)["node_port"])')"

IMAGE_TAG="${IMAGE_TAG:-$(date -u +%Y%m%d%H%M%S)}"

declare -A REGION CLUSTER REPO DSQL REDIS TG CTX IMAGE

for key in primary secondary; do
  REGION[$key]="$(json_value "$key" region)"
  CLUSTER[$key]="$(json_value "$key" cluster_name)"
  REPO[$key]="$(json_value "$key" ecr_repository_url)"
  DSQL[$key]="$(json_value "$key" dsql_endpoint)"
  REDIS[$key]="$(json_value "$key" redis_addr)"
  TG[$key]="$(json_value "$key" target_group_arn)"
  CTX[$key]="${PROJECT_NAME}-${key}"
  IMAGE[$key]="${REPO[$key]}:${IMAGE_TAG}"
done

info "Image : ${IMAGE[primary]}:${IMAGE_TAG}"

# ---------------------------------------------------------------------------
# 1. Build et push
# ---------------------------------------------------------------------------
info "Construction de l'image applicative ($CONTAINER_BIN)"
"$CONTAINER_BIN" build -t "${IMAGE[primary]}" -t "${IMAGE[secondary]}" "$ROOT_DIR/app"

for key in primary secondary; do
  registry="${REPO[$key]%%/*}"
  info "Login ECR ${REGION[$key]}"
  aws ecr get-login-password --region "${REGION[$key]}" \
    | "$CONTAINER_BIN" login --username AWS --password-stdin "$registry" >/dev/null

  info "Push vers ${REGION[$key]}"
  "$CONTAINER_BIN" push "${IMAGE[$key]}"
done

# ---------------------------------------------------------------------------
# 2. kubectl + manifestes
# ---------------------------------------------------------------------------
TEMPLATE="$ROOT_DIR/k8s/templates/ledger-api.yaml.tmpl"

render() {
  local key="$1"
  sed \
    -e "s|__NAMESPACE__|${NS}|g" \
    -e "s|__SERVICE_ACCOUNT__|${SA}|g" \
    -e "s|__IMAGE__|${IMAGE[$key]}|g" \
    -e "s|__REGION__|${REGION[$key]}|g" \
    -e "s|__DSQL_ENDPOINT__|${DSQL[$key]}|g" \
    -e "s|__REDIS_ADDR__|${REDIS[$key]}|g" \
    -e "s|__REPLICAS__|${REPLICAS}|g" \
    -e "s|__NODE_PORT__|${NODE_PORT}|g" \
    "$TEMPLATE"
}

for key in primary secondary; do
  info "Configuration kubectl : ${CLUSTER[$key]} (${REGION[$key]})"
  aws eks update-kubeconfig \
    --name "${CLUSTER[$key]}" \
    --region "${REGION[$key]}" \
    --alias "${CTX[$key]}" >/dev/null

  info "Application du manifeste dans ${REGION[$key]}"
  render "$key" | kubectl --context "${CTX[$key]}" apply -f -

  info "Attente du rollout dans ${REGION[$key]}"
  kubectl --context "${CTX[$key]}" -n "$NS" rollout status deployment/ledger-api --timeout=300s
done

# ---------------------------------------------------------------------------
# 3. Attente des cibles ALB saines
# ---------------------------------------------------------------------------
wait_targets() {
  local key="$1"
  local deadline=$((SECONDS + 240))
  while (( SECONDS < deadline )); do
    local states
    states="$(aws elbv2 describe-target-health \
      --region "${REGION[$key]}" \
      --target-group-arn "${TG[$key]}" \
      --query 'TargetHealthDescriptions[].TargetHealth.State' \
      --output text 2>/dev/null || true)"

    if [[ "$states" == *healthy* && "$states" != *unhealthy* && "$states" != *unused* ]]; then
      info "Cibles saines dans ${REGION[$key]} : $states"
      return 0
    fi
    printf '    cibles %s : %s\n' "${REGION[$key]}" "${states:-indisponibles}"
    sleep 10
  done
  printf '%s[WARN]%s cibles non saines apres 4 min dans %s ; verifier le Service NodePort %s et les security groups.\n' \
    "$YELLOW" "$RESET" "${REGION[$key]}" "$NODE_PORT"
}

for key in primary secondary; do
  wait_targets "$key"
done

# ---------------------------------------------------------------------------
# 4. Resume
# ---------------------------------------------------------------------------
API_URL="$(terraform -chdir=terraform output -raw api_url)"
CF_URL="$(terraform -chdir=terraform output -json cloudfront | python -c 'import json,sys; print(json.load(sys.stdin)["app_url"])')"

printf '\n%sDeploiement applicatif termine.%s\n' "$GREEN" "$RESET"
printf '  API latence Route 53 : %s\n' "$API_URL"
printf '  App CloudFront       : %s\n' "$CF_URL"
printf '  Test rapide          : python scripts/smoke-test.py --url %s\n' "$API_URL"
printf '  Charge locale        : python scripts/load-test.py --url %s\n' "$API_URL"
