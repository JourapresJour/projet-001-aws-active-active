# Architecture — Projet 001

## 1. Objectif et contraintes

Construire une plateforme transactionnelle mondiale **active-active** :

- deux régions AWS servent des lectures **et** des écritures en même temps ;
- les transactions sont **ACID** et ne divergent jamais entre régions ;
- les sessions sont lues en **quelques millisecondes** ;
- l'infrastructure reste disponible en cas de perte d'une AZ, d'un ALB, d'un
  cache ou d'une région active ;
- le tout avec les services imposés : Route 53, CloudFront, VPC, EKS,
  Aurora DSQL, ElastiCache.

Non-objectifs de cette livraison (démo) : authentification applicative,
WAF, observabilité distribuée complète, chiffrement CloudFront→ALB de bout en
bout.

![Schéma d'architecture](diagrams/architecture.svg)

---

## 2. Vue d'ensemble

### Plan de contrôle et plan de données

| Couche | Composants | Rôle |
|---|---|---|
| Edge | Route 53, CloudFront, ACM | Résolution latence, TLS, cache, bascule d'origine |
| Réseau | VPC ×2, subnets publics/privés, NAT, VPC endpoints | Isolation, sortie maîtrisée, accès privé aux services |
| Compute | EKS ×2, node groups managés, ALB ×2 | Exécution et exposition de l'API |
| Cache | ElastiCache Serverless ×2 | Sessions, données chaudes |
| Données | Aurora DSQL ×2 appairés + témoin | Transactions fortes, réplication active-active |
| Identité | IAM, EKS Pod Identity | Aucun secret statique dans les pods |

### Flux 1 — utilisateur web

```text
Client → Route 53 (app.<domain>) → CloudFront → ALB primaire → Service
NodePort → pod ledger-api
```

- CloudFront termine le TLS viewer ;
- l'origine est un **origin group** : ALB `us-east-1` primaire, ALB
  `us-west-2` en failover sur 5xx/timeout ;
- le cache est désactivé pour l'API (`Managed-CachingDisabled`) ; le cache edge
  peut être activé plus tard pour des assets ou des GET publics.

### Flux 2 — client API

```text
Client → Route 53 (api.<domain>) → record latence → ALB de la région la plus
proche → pod ledger-api
```

- deux records A latence, un par région ;
- `evaluate_target_health = true` : si tous les targets d'un ALB sont malsains,
  Route 53 retire ce record et envoie le trafic vers l'autre région ;
- l'ALB expose HTTPS 443 aux clients API et HTTP 80 à CloudFront uniquement
  (SG limité à la prefix list CloudFront).

### Flux 3 — transfert d'argent

```text
POST /api/v1/transfers
  → pod → transaction DSQL (BEGIN / UPDATE comptes / INSERT transfert / COMMIT)
  → validation de solde dans la requête UPDATE
  → retry OCC automatique sur conflit
  → réponse { transfer, idempotent_replay }
```

- la clé `Idempotency-Key` est une contrainte `UNIQUE` : un rejeu ne débite
  jamais deux fois ;
- `UPDATE accounts SET balance = balance - $1 WHERE id = $2 AND balance >= $1`
  empêche un solde négatif même sous concurrence ;
- l'insertion du transfert et les deux mises à jour de solde sont dans la même
  transaction ACID.

### Flux 4 — session

```text
POST /api/v1/sessions → INSERT DSQL + SET Redis (TTL)
GET  /api/v1/sessions/{id}
  → Redis (source=redis)     (chemin chaud)
  → sinon DSQL + re-cache     (repli, autre région, cache froid)
```

- DSQL est la **source de vérité** : une session créée en `us-east-1` reste
  lisible depuis `us-west-2` ;
- ElastiCache est un cache régional : il accélère la lecture locale mais ne
  porte aucune donnée critique.

---

## 3. Composants détaillés

### 3.1 Route 53

| Enregistrement | Cible | Politique |
|---|---|---|
| `app.<domain>` A/AAAA | CloudFront | alias |
| `api.<domain>` A | ALB primaire | latence, `set_identifier=primary-<region>` |
| `api.<domain>` A | ALB secondaire | latence, `set_identifier=secondary-<region>` |

Sans domaine, aucune zone n'est créée et la démo utilise l'URL CloudFront.
Avec un domaine, Terraform crée la zone si `route53_zone_id` est vide ; il faut
déléguer les NS avant la validation ACM.

La santé région par région s'appuie sur `evaluate_target_health` de l'alias
ALB, donc sur les health checks du target group (`/healthz`). Pas de health
check Route 53 séparé à maintenir.

### 3.2 CloudFront

- distribution globale, TLS viewer, HTTP/2, IPv6 ;
- deux origines ALB et un `origin_group` avec `failover_criteria` sur
  `500, 502, 503, 504` ;
- `origin_protocol_policy = http-only` : le certificat ALB est émis pour
  `api.<domain>`, pas pour le nom DNS `*.elb.amazonaws.com`. CloudFront valide
  le nom d'hôte de l'origine en HTTPS ; utiliser HTTP à l'intérieur du VPC,
  avec un SG restreint à la prefix list CloudFront, évite un certificat
  impossible à obtenir. Pour du chiffrement de bout en bout, utiliser un nom
  d'origine dédié + certificat ACM ou mTLS.
- cache désactivé pour l'API ; le projet est prêt à ajouter des behaviors
  cache pour des assets statiques.

### 3.3 VPC (par région)

| Élément | Primaire | Secondaire |
|---|---|---|
| CIDR | `10.0.0.0/16` | `10.1.0.0/16` |
| AZ | 2 | 2 |
| Public | 2 × `/20` | 2 × `/20` |
| Privé | 2 × `/20` | 2 × `/20` |
| NAT | 1 (coût) | 1 (coût) |
| Endpoints | S3 (gateway), ECR api/dkr, STS, Logs, DSQL connexion (interface) | idem |

- les nœuds EKS et les caches sont en privé ;
- les endpoints d'interface gardent le trafic AWS dans le VPC ;
- DSQL est joint via un **endpoint de connexion PrivateLink spécifique au
  cluster** (`vpc_endpoint_service_name`, ex. `com.amazonaws.us-east-1.dsql-fnh4`)
  avec DNS privé. Le hostname utilisé par l'application est
  `<cluster-id>.<service-id>.<region>.on.aws`, pas le hostname public
  `<cluster-id>.dsql.<region>.on.aws` ;
- le NAT unique est un compromis de coût assumé : en production, un NAT par AZ.

### 3.4 EKS

- cluster managé 1.36 par défaut, logs `api` et `audit` vers CloudWatch ;
- endpoint public (restreignable par `eks_public_access_cidrs`) + endpoint
  privé ;
- node group managé AL2023, 2 × `t3.medium` par région, launch template avec
  IMDSv2 obligatoire, volume gp3 chiffré ;
- addons : `vpc-cni`, `kube-proxy`, `coredns`, `eks-pod-identity-agent` ;
- **EKS Pod Identity** : association entre le ServiceAccount
  `ledger/ledger-api` et un rôle IAM autorisé à `dsql:DbConnect` /
  `dsql:DbConnectAdmin` sur les deux clusters DSQL. Aucune clé statique.
- un seul security group partagé plan de contrôle + nœuds, avec règle self :
  couvre control-plane↔kubelet et pod-to-pod inter-nœuds.

Choix : l'ALB est **créé par Terraform** avec un target group de type instance
et un `aws_autoscaling_attachment` sur l'ASG du node group. Cela rend les noms
DNS déterministes pour Route 53 et CloudFront, sans dépendre du déploiement de
l'AWS Load Balancer Controller. L'application expose un `NodePort` 30080. En
production, on privilégiera l'AWS Load Balancer Controller + Ingress, au prix
d'une découverte DNS asynchrone.

### 3.5 ElastiCache Serverless

- moteur Valkey, TLS en transit, subnet privé, SG limité aux nœuds EKS ;
- plafonds de stockage et d'ECPU configurables (`cache_max_data_gb`,
  `cache_max_ecpu`) ;
- pas de réplication inter-région : le cache est régional par conception, DSQL
  fournit la vérité globale ;
- pas d'authentification IAM Redis dans la démo (TLS + SG). En production,
  activer l'authentification IAM et un user group dédié.

### 3.6 Aurora DSQL

Deux clusters DSQL créés dans les deux régions actives, chacun avec :

```hcl
multi_region_properties {
  witness_region = var.witness_region   # us-east-2
}
```

puis deux ressources `aws_dsql_cluster_peering` symétriques. Les clusters
appairés présentent **une seule base logique** :

- lectures et écritures actives dans les deux régions ;
- cohérence forte (pas de convergence éventuelle) ;
- contrôle de concurrence **optimiste** : un conflit renvoie `OC000`, `OC001`
  ou `SQLSTATE 40001` ; le connecteur `occretry` rejoue la transaction ;
- la région **témoin** participe au quorum et empêche le split-brain : la perte
  d'une région active ne coupe pas l'autre.

Le schéma est créé de façon idempotente au démarrage (`CREATE TABLE IF NOT
EXISTS`) ; les deux régions peuvent le faire en parallèle, les conflits DDL
sont rejoués.

---

## 4. Active-active et cohérence

### Ce qui est fortement cohérent

- soldes de comptes ;
- écritures de transfert et clés d'idempotence ;
- sessions (source de vérité DSQL).

### Ce qui est régional et volatile

- cache ElastiCache (TTL, rehydratation depuis DSQL) ;
- connexions HTTP et sessions TCP (le client re-route via DNS/CloudFront) ;
- caches DNS et edge CloudFront.

### Conflits d'écriture

Deux transferts simultanés depuis le même compte, dans deux régions :

1. les deux transactions lisent un solde compatible ;
2. la première à committer gagne ;
3. la seconde reçoit un conflit OCC et est rejouée ;
4. la clause `balance >= amount` est réévaluée sur l'état à jour ;
5. en cas de solde devenu insuffisant, l'API renvoie `409`.

Aucun verrou distribué applicatif n'est nécessaire : DSQL fournit l'ordre et
l'atomicité, `occretry` fournit la politique de rejeu.

---

## 5. Budget de latence

Mesures indicatives, réseau AWS réel variable :

| Segment | Ordre de grandeur |
|---|---|
| Résolution DNS (cache resolver) | 0–20 ms (souvent < 2 ms) |
| TLS edge CloudFront (handshake) | 10–30 ms ; ~0 ms en keep-alive |
| CloudFront → ALB (intra-AWS) | 1–10 ms |
| ALB → pod | 1–3 ms |
| pod → ElastiCache | 0,3–2 ms |
| pod → DSQL local (lecture) | 2–10 ms |
| commit DSQL intra-région | 5–15 ms |
| commit DSQL avec conflit inter-région | RTT WAN + commit, ~70–120 ms US |

### Position sur le « p99 < 20 ms »

Le p99 < 20 ms est tenu sur le **chemin chaud** : `/healthz`, `/api/v1/info`,
lecture de session servie par ElastiCache, et lectures DSQL locales. Il ne peut
pas couvrir un commit qui doit coordonner deux régions distantes : la vitesse
de la lumière impose le RTT WAN. Le projet isole donc :

- les lectures massives dans le cache régional ;
- les écritures non conflictuelles sur le cluster DSQL local ;
- les conflits inter-région sur un SLO séparé (cible < 150 ms), avec retry
  borné et idempotence.

C'est le compromis honnête entre cohérence forte mondiale et latence p99. Une
approche « tout en < 20 ms » imposerait de renoncer à la cohérence forte
(global tables, réplication asynchrone) ou de servir les écritures dans une
seule région.

---

## 6. Sécurité

| Domaine | Mesure |
|---|---|
| Identité pod | EKS Pod Identity, rôle IAM par cluster, actions DSQL limitées |
| Réseau | nœuds privés, ALB public, SG least-privilege, endpoints PrivateLink |
| Chiffrement | TLS viewer (CloudFront/ALB), TLS Redis, TLS DSQL (verify-full), EBS chiffré |
| Images | distroless, nonroot, root FS read-only, pas de privilèges |
| ECR | scan on push, lifecycle 10 images |
| Audit | logs EKS api/audit dans CloudWatch, logs JSON applicatifs |
| Secrets | aucun secret statique ; tokens DSQL générés par le connecteur |

Points à durcir avant production : authentification de l'API, restriction de
l'endpoint public EKS, WAF sur CloudFront, authentification IAM Redis, NAT par
AZ, alerting CloudWatch.

---

## 7. Observabilité

Disponible immédiatement :

- probes `/healthz` (liveness) et `/readyz` (DSQL critique, Redis dégradable) ;
- logs JSON par requête (méthode, chemin, statut, durée, request-id, région) ;
- logs du plan de contrôle EKS (`api`, `audit`) ;
- métriques ALB (latence cible, 5xx, UnHealthyHostCount), CloudFront, DSQL,
  ElastiCache dans CloudWatch.

À ajouter : dashboard CloudWatch, alarmes sur `UnHealthyHostCount` et p99 ALB,
OpenTelemetry/X-Ray, logs d'accès ALB/CloudFront vers S3.

---

## 8. Modes de défaillance

| Panne | Effet | Réponse |
|---|---|---|
| Perte d'une AZ | pods de l'AZ indisponibles | 3 réplicas répartis, ALB multi-AZ, RDS-like DSQL multi-AZ |
| Perte d'un ALB | région retirée du DNS latence | `evaluate_target_health`, CloudFront bascule d'origine |
| Perte d'un pod | capacité réduite | readiness, rollout, PDB minAvailable=2 |
| Perte de Redis | lectures session plus lentes | repli DSQL, readiness `degraded` mais 200 |
| Perte d'une région active | capacité mondiale réduite | Route 53 + CloudFront routent vers l'autre région ; DSQL continue avec le peer + témoin |
| Perte de la région témoin | pas d'impact immédiat | quorum maintenu par les deux peers |
| Conflit OCC | transaction rejouée | `occretry`, p99 séparé |
| Épuisement NAT (1 seul) | sortie Internet d'une AZ coupée | assumé en démo ; NAT/AZ en production |

---

## 9. Alternatives considérées

| Option | Pourquoi non |
|---|---|
| Aurora Global Database | réplication asynchrone, écritures dans une seule région : pas active-active en écriture |
| DynamoDB global tables | multi-maître mais cohérence éventuelle : incompatible avec le défi |
| CockroachDB/Spanner-like auto-hébergé | hors services imposés, charge opérationnelle |
| Écritures dans une seule région + cache global | ne répond pas à l'active-active demandé |
| Aurora DSQL | cohérence forte, actif-actif, sans serveur : retenu |

---

## 10. Mode démo gratuite

Pour montrer le fonctionnement sans budget AWS, le même binaire supporte :

- `DATABASE_URL` : PostgreSQL standard (Neon, Render, local) à la place du
  connecteur DSQL ;
- `REDIS_URL` : Redis standard (Upstash, local) à la place d'ElastiCache ;
- l'interface web embarquée (`/`) qui exécute un scénario complet : création de
  comptes, transfert idempotent, session, deux lectures (Redis puis repli).

Ce mode ne remplace pas l'architecture AWS : il prouve l'API et la logique
transactionnelle. La démo en ligne gratuite est documentée dans
[deploy-free-demo.md](deploy-free-demo.md).

## 11. Conformité au cahier des charges

| Exigence | Implémentation |
|---|---|
| Requêtes routées par Route 53 | records latence API + alias CloudFront |
| Distributions CloudFront | distribution edge + origin group |
| Équilibreurs dans des VPC régionaux | un ALB public par région |
| Clusters EKS | un cluster par région, 3 réplicas |
| Transactions synchronisées sans serveur, cohérence stricte | Aurora DSQL appairé + témoin |
| Mise en cache ultra-rapide des sessions | ElastiCache Serverless + repli DSQL |
| Absence de conflit multi-région | OCC + idempotence + quorum témoin |
| p99 < 20 ms | chemin chaud edge/cache ; nuance documentée |
