# Mode budget serré — démo courte ou portfolio

## 1. Choisir son mode

| Mode | Coût AWS | Ce que ça prouve |
|---|---:|---|
| **Portfolio (0 €)** | 0 | code Terraform, app Go, docs, schéma, validation locale |
| **Démo courte (2–3 h)** | ~3–4 € | stack réelle multi-région, bascule, latence |
| **Stack permanente** | ~780–930 $/mois | NE PAS FAIRE dans un budget de 80 € |

Pour un défi de 1000 projets, la recommandation est claire : **0 € par projet**.
Le déploiement réel est réservé à 1 ou 2 projets « vitrine », ou à faire quand
des crédits AWS sont disponibles.

## 2. Ce qui coûte cher dans une stack laissée allumée

- 2 plans de contrôle EKS : ~146 $/mois ;
- 4 nœuds EC2 : ~120 $/mois ;
- 2 NAT Gateways : ~76 $/mois ;
- 5 endpoints d'interface par région : ~146 $/mois ;
- 2 caches ElastiCache Serverless : ~200 $/mois ;
- ALB, CloudFront, DSQL, ECR, logs : le reste.

Une stack oubliée coûte **~18–25 € par jour**. Détruire est la priorité.

## 3. Procédure de démo courte (2–3 h)

### Avant de commencer

1. Utiliser le profil `terraform.tfvars.demo.example` :
   ```bash
   cp terraform/terraform.tfvars.demo.example terraform/terraform.tfvars
   ```
2. Restreindre `eks_public_access_cidrs` à votre IP publique si possible.
3. Créer une alerte budget AWS (facultatif mais recommandé) :
   ```bash
   aws budgets create-budget \
     --account-id "$(aws sts get-caller-identity --query Account --output text)" \
     --budget '{"BudgetName":"projet001-demo","BudgetLimit":{"Amount":"10","Unit":"USD"},"TimeUnit":"MONTHLY","BudgetType":"COST"}' \
     --notifications-with-subscribers '[{"Notification":{"NotificationType":"ACTUAL","ComparisonOperator":"GREATER_THAN","Threshold":80,"ThresholdType":"PERCENTAGE"},"Subscribers":[{"SubscriptionType":"EMAIL","Address":"votre-email@exemple.com"}]}]'
   ```
   (Adapter ou ignorer si l'organisation bloque AWS Budgets.)
4. Vérifier les permissions :
   ```bash
   env -u AWS_ACCESS_KEY_ID -u AWS_SECRET_ACCESS_KEY -u AWS_SESSION_TOKEN \
     AWS_PROFILE=sandbox ./scripts/preflight.sh
   ```

### Chronologie type

| Étape | Durée | Action |
|---|---:|---|
| 1 | 25–40 min | `./scripts/deploy.sh` (infra + application) |
| 2 | 20–30 min | `smoke-test.py`, `load-test.py`, test de bascule |
| 3 | 10–20 min | `./scripts/destroy.sh` et vérification console |

Durée facturée réelle : ~1,5 à 2 h si le destroy suit immédiatement les tests.
Comptez ~3 h de sécurité, soit **~3–4 €** hors transfert de données.

### Après la démo — checklist de destruction

```bash
./scripts/destroy.sh
```

Vérifier dans la console AWS :

- [ ] 2 clusters EKS supprimés ;
- [ ] 2 clusters Aurora DSQL supprimés (et peerings) ;
- [ ] 2 ElastiCache Serverless supprimés ;
- [ ] 2 NAT Gateways et EIP libérés ;
- [ ] 2 ALB supprimés ;
- [ ] distribution CloudFront désactivée/supprimée ;
- [ ] zone Route 53 supprimée si créée par Terraform ;
- [ ] repositories ECR supprimés ;
- [ ] aucun snapshot/volume EBS orphelin.

## 4. Alternatives gratuites

- **Validation locale** : `terraform validate`, `go build`, `go vet`, rendu des
  manifestes Kubernetes — déjà fait dans ce pack, sans AWS.
- **Démo locale** : Docker Desktop + PostgreSQL + Redis + `kind` (Kubernetes
  local) pour montrer l'API et les manifestes. Ce n'est pas l'architecture AWS
  réelle, mais c'est gratuit.
- **Captures et documentation** : le schéma SVG, le README et le runbook sont
  souvent suffisants pour un portfolio.

## 5. Règle simple

> Un projet de 1000 ne justifie pas 1 % du budget total.
> On documente, on valide localement, et on ne déploie que les projets vitrines.
