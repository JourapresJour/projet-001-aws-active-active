# Projet 001 — Plateforme transactionnelle mondiale active-active

[![Deploy to Render](https://render.com/images/deploy-to-render-button.svg)](https://render.com/deploy?repo=https://github.com/JourapresJour/projet-001-aws-active-active)

> **Niveau :** Architect Pro
> **Défi :** garantir une cohérence transactionnelle sans conflit multi-région
> tout en maintenant une latence p99 sous les 20 ms.
> **Services :** Route 53 · CloudFront · VPC · EKS · Aurora DSQL · ElastiCache

Ce dossier contient un projet **complet et déployable** : documentation,
schéma, infrastructure Terraform, application Go de démonstration, manifestes
Kubernetes, scripts de déploiement, de test et de destruction.

![Architecture](docs/diagrams/architecture.svg)

---

## 1. Ce que fait la plateforme

Deux régions AWS sont **actives en même temps** (`us-east-1` et `us-west-2` par
défaut) :

- les utilisateurs web passent par **Route 53 → CloudFront** (edge TLS, cache,
  bascule d'origine) ;
- les appels d'API passent par **Route 53 en routage latence** vers l'ALB le
  plus proche, avec `evaluate_target_health = true` ;
- chaque région exécute la même API dans **EKS**, derrière un **ALB** ;
- les sessions sont servies par **ElastiCache Serverless** (Valkey, TLS) ;
- les transactions et les sessions sont persistées dans **Aurora DSQL** : deux
  clusters appairés dans les deux régions, avec une **région témoin**
  (`us-east-2`), une seule base logique et une cohérence forte sans
  split-brain.

L'application de démonstration est un **registre de comptes** :

| Endpoint | Rôle |
|---|---|
| `GET /healthz` | Liveness (aucune dépendance) |
| `GET /readyz` | Readiness (Redis + DSQL) |
| `GET /api/v1/info` | Région, version, services |
| `POST /api/v1/accounts` | Créer un compte |
| `GET /api/v1/accounts/{id}` | Lire un solde (DSQL) |
| `POST /api/v1/transfers` | Transfert ACID idempotent |
| `GET /api/v1/transfers/{idempotency_key}` | Relire un transfert |
| `POST /api/v1/sessions` | Créer une session (DSQL + cache) |
| `GET /api/v1/sessions/{id}` | Lire une session (Redis, repli DSQL) |

Détail des appels : [docs/api.md](docs/api.md).

---

## 2. Contenu du dossier

```text
projet-001/
├── README.md                     <- ce fichier
├── docs/
│   ├── architecture.md           <- conception détaillée, flux, compromis
│   ├── runbook.md                <- déploiement, vérifications, incidents
│   ├── cost-estimate.md          <- ordre de grandeur des coûts
│   ├── budget-demo.md            <- mode 0 €, démo 3 h, checklist destruction
│   ├── deploy-free-demo.md       <- démo en ligne gratuite (Render)
│   ├── playbook-reprise.md       <- méthode réutilisable pour les autres projets
│   ├── api.md                    <- contrat HTTP et exemples curl
│   └── diagrams/architecture.svg
├── terraform/                    <- infrastructure complète
│   ├── modules/network           <- VPC, subnets, NAT, endpoints, SG
│   ├── modules/eks               <- EKS, node group, Pod Identity, addons
│   ├── modules/elasticache       <- cache serverless + SG
│   ├── modules/alb               <- ALB, target group, TLS
│   ├── modules/region-stack      <- assemblage d'une région
│   ├── dsql.tf                   <- clusters DSQL + peering + témoin
│   ├── edge.tf                   <- Route 53, CloudFront, ACM, DNS
│   └── outputs.tf
├── app/                          <- API Go (DSQL ou PostgreSQL, Redis)
│   └── web/                      <- interface de démo + schéma embarqués
├── docker-compose.demo.yml       <- démo locale gratuite (Postgres + Redis)
├── render.yaml                   <- déploiement Render gratuit
├── k8s/templates/                <- manifeste paramétré (Deployment, Service…)
└── scripts/
    ├── preflight.sh              <- contrôles outils + permissions AWS
    ├── deploy.sh                 <- Terraform puis application
    ├── deploy-app.sh             <- build, push ECR, kubectl
    ├── smoke-test.py             <- test fonctionnel bout en bout
    ├── load-test.py              <- mesure p50/p95/p99
    └── destroy.sh
```

---

## 3. Prérequis

| Outil | Version | Usage |
|---|---|---|
| AWS CLI | v2 recommandé | credentials, ECR, kubeconfig |
| Terraform | ≥ 1.10 | infrastructure |
| kubectl | compatible EKS 1.36 | déploiement applicatif |
| Docker (ou Podman) | récent | image de l'API |
| Python | ≥ 3.10 | tests et scripts |

Installation Windows (winget) : [docs/tooling-windows.md](docs/tooling-windows.md).

Côté AWS, le principal utilisé doit pouvoir créer : VPC/EC2, EKS, IAM, ECR,
ElastiCache, Aurora DSQL, Route 53, CloudFront, ACM, CloudWatch. Le script
`preflight.sh` vérifie ces permissions en lecture seule et détecte notamment
les **SCP** bloquantes d'un compte d'organisation.

> **Compte restreint :** si votre compte est verrouillé par une SCP (deny
> explicite sur EC2/EKS/ElastiCache/ECR), le déploiement ne peut pas aboutir.
> Utilisez un compte sandbox autorisé.

Prérequis de région :

- Aurora DSQL doit être disponible dans les deux régions actives **et** dans la
  région témoin. La liste évolue : vérifiez la
  [documentation DSQL](https://docs.aws.amazon.com/aurora-dsql/latest/userguide/what-is-aurora-dsql.html).
- Les trois régions doivent être distinctes (garde-fou Terraform).

---

## 4. Démarrage rapide (sans domaine)

Sans domaine, la démonstration est accessible via l'URL CloudFront. Route 53
est tout de même décrit dans Terraform mais aucun enregistrement public n'est
créé (pas de zone sans domaine).

```bash
cp terraform/terraform.tfvars.example terraform/terraform.tfvars
# éditer éventuellement le fichier

./scripts/preflight.sh
./scripts/deploy.sh
python scripts/smoke-test.py
python scripts/load-test.py --url "$(terraform -chdir=terraform output -raw api_url)"
```

`deploy.sh` enchaîne :

1. `terraform init`
2. `terraform apply` (25 à 40 min : EKS, DSQL, ElastiCache, ALB, CloudFront)
3. `deploy-app.sh` : build Docker, push dans les deux ECR, `kubectl apply`
   dans les deux clusters, attente des rollouts et des cibles ALB saines.

Options utiles :

```bash
./scripts/deploy.sh --auto-approve   # sans confirmation Terraform
./scripts/deploy.sh --infra-only     # infrastructure seulement
IMAGE_TAG=v1 ./scripts/deploy-app.sh # tag d'image explicite
```

Sur Windows, exécutez les scripts dans **Git Bash** (ou WSL). Les commandes
Terraform fonctionnent aussi directement dans PowerShell.

---

## 4.1 Démo en ligne gratuite (0 €)

Pour montrer le fonctionnement sur LinkedIn **sans payer AWS**, l'application
possède un mode PostgreSQL + Redis et une interface web embarquée :

![Aperçu de l'interface de démo (données de démonstration)](docs/screenshots/demo.png)

```bash
docker compose -f docker-compose.demo.yml up --build
# http://localhost:8080 → bouton « Lancer le scénario complet »
```

Pour un lien public permanent :

1. ouvrir le bouton **Deploy to Render** ci-dessus (ou
   [ce lien](https://render.com/deploy?repo=https://github.com/JourapresJour/projet-001-aws-active-active)) ;
2. se connecter avec GitHub (gratuit) ;
3. Render lit `render.yaml` et crée le service web, le PostgreSQL et le Redis
   gratuits — aucun secret à saisir.

Guide complet et modèle de post LinkedIn :
[docs/deploy-free-demo.md](docs/deploy-free-demo.md).

> La démo en ligne n'est **pas** la stack AWS : elle utilise PostgreSQL/Redis
> managés pour rester gratuite. L'infrastructure EKS/DSQL/ElastiCache est dans
> Terraform et reste déployable avec le profil « démo courte » (3–4 €).

---

## 5. Déploiement avec domaine et TLS

CloudFront et les ALB utilisent des certificats ACM validés par DNS. Si
Terraform crée la zone Route 53, il faut **déléguer les nameservers avant**
l'application complète, sinon la validation ACM reste bloquée.

```bash
# 1) créer la zone seule
terraform -chdir=terraform init
terraform -chdir=terraform apply -target=aws_route53_zone.this

# 2) récupérer les NS et les déclarer chez le registrar
terraform -chdir=terraform output route53.nameservers

# 3) attendre la propagation DNS, puis appliquer le reste
terraform -chdir=terraform apply
```

Si la zone existe déjà, renseignez `route53_zone_id` dans
`terraform.tfvars` et sautez l'étape 1.

Avec un domaine, le déploiement expose :

- `https://app.<domaine>` → CloudFront → ALB primaire (failover ALB
  secondaire) ;
- `https://api.<domaine>` → Route 53 latence → ALB régional ;
- certificats ACM : CloudFront en `us-east-1`, un certificat ALB par région.

---

## 6. Vérifications

```bash
# pods et endpoints
aws eks update-kubeconfig --name <cluster> --region <region> --alias p1-primary
kubectl --context p1-primary -n ledger get pods -o wide

# cibles ALB
aws elbv2 describe-target-health --target-group-arn <arn> --region us-east-1

# test fonctionnel complet
python scripts/smoke-test.py --url https://api.exemple.com

# latence
python scripts/load-test.py --url https://api.exemple.com --requests 500 --concurrency 32
```

Le smoke test vérifie : santé, création de comptes, transfert ACID,
**idempotence** (rejeu), refus pour solde insuffisant, création de session,
lecture Redis puis repli DSQL.

---

## 7. Coûts et destruction

Une stack laissée allumée **24 h/24** coûte de l'ordre de **780 à 930 USD/mois**
selon le trafic et la région (EKS, EC2, NAT, endpoints, ALB, CloudFront, DSQL,
ElastiCache). Une **démo courte de 2 à 3 h** coûte plutôt **3 à 4 €**, avec le
profil `terraform.tfvars.demo.example`. Voir
[docs/cost-estimate.md](docs/cost-estimate.md) et
[docs/budget-demo.md](docs/budget-demo.md).

> Pour un budget de 80 € réparti sur 1000 projets : **ne pas déployer** chaque
> projet. Le pack est conçu pour être un livrable portfolio à 0 € ; le
> déploiement est une option réservée aux projets vitrines.

```bash
./scripts/destroy.sh
```

> La destruction supprime les clusters DSQL, les images ECR et, si elle a été
> créée par Terraform, la zone Route 53. Vérifiez
> `dsql_deletion_protection = false` avant.

---

## 8. État de validation

| Élément | Vérification |
|---|---|
| Terraform | `terraform fmt`, `terraform validate` OK (provider AWS 6.74) |
| Application Go | `go build`, `go vet` OK (Go 1.27, connecteur DSQL 0.5.0) |
| Interface web | servie par l'API, scénario complet, schéma embarqué |
| Démo Docker locale | `docker-compose.demo.yml` fourni, non exécuté ici (Docker absent du poste) |
| Démo en ligne Render | configuration `render.yaml` fournie, à activer sur ton compte |
| Déploiement AWS réel | **non exécuté** : à lancer sur un compte AWS autorisé |

Le code n'a pas été appliqué sur AWS depuis cet environnement. Les points à
surveiller au premier `apply` sont listés dans
[docs/runbook.md](docs/runbook.md).

---

## 9. Limites assumées (démo → production)

- **Mode démo gratuite** : PostgreSQL + Redis managés, pas AWS. Le même binaire
  bascule en mode Aurora DSQL + ElastiCache quand `DSQL_ENDPOINT` est défini.
- **Pas d'authentification applicative** : l'API est ouverte. En production,
  ajoutez Cognito/OIDC, un authorizer API Gateway ou une validation JWT dans
  l'ingress.
- **CloudFront → ALB en HTTP** dans le VPC, avec SG restreint aux plages
  CloudFront. Pour du chiffrement de bout en bout, utilisez un nom d'origine
  dédié avec certificat ACM ou mTLS.
- **Un seul NAT par région** (coût) : un incident AZ coupe la sortie Internet
  de cette AZ. En production, un NAT par AZ.
- **Pas de WAF, X-Ray, OpenTelemetry** : architecture prête à les recevoir,
  hors périmètre des services demandés.
- **p99 < 20 ms** : atteignable sur les lectures cache et les écritures locales
  non conflictuelles ; un commit inter-région DSQL paie le RTT WAN. La nuance
  est détaillée dans [docs/architecture.md](docs/architecture.md).

---

## 10. Reprise pour les autres projets

La méthode complète (structure, validation, GitHub, démo Render gratuite,
post LinkedIn, budget, checklist) est dans
[docs/playbook-reprise.md](docs/playbook-reprise.md).

Copie du playbook à la racine du workspace :
`C:\Users\citro\Downloads\AWSProject\PLAYBOOK-REPRISE-PROJETS.md`.
