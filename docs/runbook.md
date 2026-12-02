# Runbook d'exploitation — Projet 001

## 1. Préparation

```bash
cp terraform/terraform.tfvars.example terraform/terraform.tfvars
# adapter régions, domaine, tailles
./scripts/preflight.sh
```

Si le poste a des variables `AWS_ACCESS_KEY_ID` / `AWS_SECRET_ACCESS_KEY` /
`AWS_SESSION_TOKEN` dans l'environnement, elles priment sur le profil. Pour
utiliser un profil explicite :

```bash
env -u AWS_ACCESS_KEY_ID -u AWS_SECRET_ACCESS_KEY -u AWS_SESSION_TOKEN \
  AWS_PROFILE=sandbox ./scripts/preflight.sh
```

Le preflight ne fait que des lectures. Il échoue si les credentials AWS sont
absents, si un outil manque ou si une SCP bloque les services requis.

Vérifier aussi :

- les quotas Aurora DSQL du compte (création de clusters, multi-région) ;
- que les trois régions sont éligibles DSQL ;
- que la version EKS choisie est en support standard ;
- que Docker Desktop (ou Podman) est démarré.

## 2. Premier déploiement

```bash
terraform -chdir=terraform init
terraform -chdir=terraform plan -out=tfplan
terraform -chdir=terraform apply tfplan
./scripts/deploy-app.sh
```

Durée indicative : 25 à 40 minutes. Terraform crée d'abord les clusters DSQL
(les stacks régionales en dépendent), puis les VPC, EKS, ElastiCache, ALB,
Route 53 et CloudFront.

### Points à surveiller au premier apply

| Symptôme | Cause probable | Action |
|---|---|---|
| `InvalidParameterValue` sur DSQL | région non supportée / witness invalide | changer `primary_region`, `secondary_region` ou `witness_region` |
| `ServiceQuotaExceeded` DSQL | quota multi-région à 0 | demander une augmentation de quota |
| `Unsupported Kubernetes version` | version EKS retirée | mettre `kubernetes_version` à une version en support |
| `Valkey 8 not available` | version moteur indisponible dans la région | passer `engine_version = "7"` (module elasticache) ou `engine = "redis"` |
| ACM validation bloquée | nameservers non délégués | voir §3 |
| CloudFront `CNAMEAlreadyExists` | alias déjà utilisé par une autre distribution | changer `app_domain` ou supprimer l'ancienne distribution |
| Node group `NodeCreationFailure` | sous-réseau plein, IAM, AMI, SG | vérifier `describe-nodegroup`, sous-réseaux et rôle nœud |

## 3. Domaine et certificats

Si Terraform crée la zone :

```bash
terraform -chdir=terraform apply -target=aws_route53_zone.this
terraform -chdir=terraform output route53.nameservers
# déclarer ces NS chez le registrar
# attendre la propagation (dig NS exemple.com)
terraform -chdir=terraform apply
```

Si la zone existe déjà, renseigner `route53_zone_id` et ne pas créer de zone.

Pour diagnostiquer ACM :

```bash
aws acm list-certificates --region us-east-1
aws acm describe-certificate --region us-east-1 --certificate-arn <arn>
dig +short CNAME _<token>.app.exemple.com
```

## 4. Vérifications post-déploiement

```bash
# sorties utiles
terraform -chdir=terraform output
terraform -chdir=terraform output -json regional_config

# clusters
aws eks update-kubeconfig --name projet001-dev-primary --region us-east-1 --alias p1-primary
aws eks update-kubeconfig --name projet001-dev-secondary --region us-west-2 --alias p1-secondary

kubectl --context p1-primary -n ledger get pods -o wide
kubectl --context p1-secondary -n ledger get pods -o wide

# cibles ALB
aws elbv2 describe-target-health --region us-east-1 \
  --target-group-arn "$(terraform -chdir=terraform output -json regional_config | python -c 'import json,sys;print(json.load(sys.stdin)["primary"]["target_group_arn"])')"

# application
python scripts/smoke-test.py
python scripts/load-test.py --url "$(terraform -chdir=terraform output -raw api_url)"
```

> Le hostname DSQL affiché dans `regional_config` est le hostname **PrivateLink**
> (`<cluster-id>.<service-id>.<region>.on.aws`). Il ne résout que depuis le VPC
> régional, via l'endpoint de connexion créé par Terraform. Pour un `psql`
> depuis un poste hors VPC, utilisez l'endpoint public
> `<cluster-id>.dsql.<region>.on.aws` et un token IAM.

Critères de succès :

- 3 pods `Running` et `Ready` par région, répartis sur 2 AZ si possible ;
- cibles ALB `healthy` dans les deux régions ;
- `smoke-test.py` : succès ;
- p99 health/info conforme au SLO (voir architecture) ;
- logs applicatifs sans erreur DSQL/Redis répétée.

## 5. Test de bascule d'une région

But : vérifier Route 53 (`evaluate_target_health`) et CloudFront (origin
failover). **À faire hors production.**

```bash
# 1. couper l'application primaire (les ALB n'ont plus de cible saine)
kubectl --context p1-primary -n ledger scale deployment/ledger-api --replicas=0

# 2. observer : target group unhealthy, puis Route 53 retire la région
watch -n 5 'aws elbv2 describe-target-health --region us-east-1 --target-group-arn <arn> --query "TargetHealthDescriptions[].TargetHealth.State"'

# 3. tester l'API et noter X-Region
for i in $(seq 1 20); do
  curl -sS -o /dev/null -D - "$(terraform -chdir=terraform output -raw api_url)/healthz" | grep -i x-region
  sleep 5
done

# 4. restaurer
kubectl --context p1-primary -n ledger scale deployment/ledger-api --replicas=3
kubectl --context p1-primary -n ledger rollout status deployment/ledger-api
```

Attendre la remontée des cibles ALB (1 à 3 min) avant de conclure. Un client
DNS peut garder l'ancien record jusqu'au TTL ; tester avec un nouveau resolver
ou `curl --resolve`.

Test CloudFront seul : couper les deux cibles de l'ALB primaire (scale 0) et
vérifier que `app.<domain>` répond toujours via l'origine secondaire. CloudFront
bascule sur 500/502/503/504 et timeout.

Test DSQL : ne pas supprimer un cluster. Utiliser AWS Fault Injection Service
ou une simulation réseau contrôlée pour observer le comportement d'un conflit
ou d'une latence inter-région. Vérifier que les écritures continuent via le
peer survivant et que les erreurs OCC sont rejouées.

## 6. Playbooks d'incident

### Pods en `CrashLoopBackOff`

```bash
kubectl --context <ctx> -n ledger logs deploy/ledger-api --previous
kubectl --context <ctx> -n ledger describe pod <pod>
```

Causes fréquentes :

- `DSQL_ENDPOINT` ou `AWS_REGION` erroné ;
- Pod Identity non associée (vérifier `aws eks list-pod-identity-associations`) ;
- rôle IAM sans `dsql:DbConnect` ;
- endpoint DSQL privé inaccessible (SG, endpoint VPC, DNS privé) ;
- Redis TLS : `REDIS_TLS=true` attendu pour ElastiCache Serverless.

### Pods en `ImagePullBackOff`

- l'image a-t-elle été poussée dans l'ECR de **la région du cluster** ?
- le rôle nœud a-t-il `AmazonEC2ContainerRegistryReadOnly` ?
- l'endpoint ECR et le gateway S3 existent-ils ?
- le tag correspond-il à `regional_config` ?

### Cibles ALB `unhealthy`

- le Service écoute-t-il bien sur `nodePort: 30080` ?
- le SG des nœuds autorise-t-il l'ALB sur 30080 ?
- `/healthz` répond-il 200 dans le pod ?
- le node group a-t-il des instances enregistrées dans l'ASG ?

### CloudFront 502/504

- cibles ALB saines ?
- SG ALB → nœud 30080 correct ?
- l'ALB écoute-t-il sur 80 pour CloudFront ?
- l'application répond-elle en < 30 s (`origin_read_timeout`) ?

### Readiness `degraded` (Redis)

L'API reste dans le Service (200) et sert les sessions depuis DSQL. Vérifier :

```bash
kubectl --context <ctx> -n ledger logs deploy/ledger-api --tail=100
aws elasticache describe-serverless-caches --region <region>
```

Contrôler le SG du cache (6379 depuis le SG EKS), les sous-réseaux, et la
sortie DNS privée.

### Pic de conflits OCC

- logs : rechercher `OC000`, `OC001`, `40001`, `retry` ;
- identifier les comptes chauds (même paire de comptes en boucle) ;
- réduire la contention applicative (files par compte) ou augmenter les
  tentatives du connecteur ;
- ne pas passer en `READ COMMITTED` : DSQL gère la cohérence, le rejeu est la
  bonne réponse.

### Validation ACM bloquée

- NS délégués chez le registrar ?
- record CNAME de validation visible (`dig`) ?
- zone correcte (`route53_zone_id`) ?
- ne pas recréer le certificat en boucle : Terraform attend la validation.

## 7. Exploitation courante

### Changer le nombre de réplicas

```bash
# modifier app_replicas dans terraform.tfvars
terraform -chdir=terraform apply
./scripts/deploy-app.sh
```

### Mettre à jour l'image

```bash
IMAGE_TAG=v1.2.3 ./scripts/deploy-app.sh
```

Le script construit l'image, la pousse dans les deux ECR et applique le
manifeste avec le nouveau tag ; le rollout est progressif
(`maxUnavailable: 0`).

### Monter la version EKS

1. changer `kubernetes_version` ;
2. `terraform apply` (contrôle plane) ;
3. créer/mettre à jour le node group (Terraform gère la version via AMI) ;
4. vérifier les addons et `kubectl get nodes`.

### Rotation des credentials

Aucun secret statique : le connecteur DSQL génère un token IAM par connexion
(15 min par défaut). Les credentials du pod viennent de Pod Identity et sont
renouvelés automatiquement.

## 8. Destruction

```bash
# vérifier dsql_deletion_protection = false
./scripts/destroy.sh
```

La destruction supprime :

- les clusters DSQL et leurs peerings ;
- les clusters EKS, node groups, VPC, NAT, ALB ;
- ElastiCache, ECR (images comprises pour un environnement non-prod) ;
- CloudFront, certificats ACM, zone Route 53 si créée par Terraform.

Si `terraform destroy` échoue sur DSQL : vérifier `deletion_protection`, les
peerings restants et l'ordre de suppression. Ne jamais supprimer un cluster
DSQL appairé à la main sans retirer le peering des deux côtés.

## 9. Sauvegarde et restauration

- DSQL est répliqué de façon synchrone entre les deux régions et conçu pour
  survivre à la perte d'une région ; ce n'est pas une sauvegarde logique.
- Pour une restauration logique (suppression accidentelle de lignes), prévoir
  un export applicatif périodique ou la fonction de sauvegarde DSQL de votre
  région ; vérifier la documentation AWS à jour avant de définir la politique.
- Le cache ElastiCache n'a pas besoin d'être sauvegardé : il se rehydrate.
