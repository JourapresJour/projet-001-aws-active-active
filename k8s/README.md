# Manifestes Kubernetes

Le fichier `templates/ledger-api.yaml.tmpl` est un **modele**. Il contient des
placeholders (`__IMAGE__`, `__REGION__`, `__DSQL_ENDPOINT__`, `__REDIS_ADDR__`,
`__NODE_PORT__`, etc.) remplaces automatiquement par `scripts/deploy-app.sh` a
partir des sorties Terraform (`terraform output -json regional_config`).

Ne pas appliquer le template directement : les placeholders ne sont pas du YAML
valide pour Kubernetes.

## Ce que cree le manifeste

| Ressource | Role |
|---|---|
| Namespace `ledger` | Isolation logique |
| ConfigMap `ledger-config` | Region, endpoint DSQL, endpoint Redis |
| ServiceAccount `ledger-api` | Cible de l'association EKS Pod Identity |
| Deployment `ledger-api` | 3 replicas, anti-affinite de zone, probes |
| Service NodePort 30080 | Cible du Target Group de l'ALB Terraform |
| PodDisruptionBudget | Garantit 2 pods disponibles pendant les operations |

## Verification manuelle

```bash
kubectl --context projet001-dev-primary -n ledger get pods -o wide
kubectl --context projet001-dev-primary -n ledger rollout status deploy/ledger-api
```

## Changer le nombre de replicas

Modifier `app_replicas` dans Terraform, re-appliquer, puis relancer
`scripts/deploy-app.sh` (le script re-rend les manifestes avec le bon nombre).
