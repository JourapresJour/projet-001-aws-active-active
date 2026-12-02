# Estimation de coûts — Projet 001

> Ordres de grandeur en **USD**, hors taxes, pour deux régions US et un trafic
> de démonstration. Les prix AWS évoluent : vérifiez la calculatrice AWS avant
> engagement. Cette stack est faite pour être **détruite après la démo**.

## Hypothèses

| Paramètre | Valeur |
|---|---|
| Régions | `us-east-1` + `us-west-2`, témoin `us-east-2` |
| EKS | 2 clusters, 2 nœuds `t3.medium` on-demand par cluster |
| Stockage nœuds | 30 Go gp3 × 4 |
| ALB | 1 par région |
| NAT | 1 par région |
| VPC endpoints | 5 interface × 2 AZ par région + S3 gateway |
| ElastiCache | Serverless, 1 Go de données, ECPU faible |
| CloudFront | PriceClass_100, trafic de test |
| DSQL | 2 clusters appairés, usage de démo |
| Durée | 730 h/mois |

## Tableau mensuel indicatif

| Poste | Calcul approximatif | USD/mois |
|---|---|---:|
| EKS control plane | 2 × 0,10 $/h × 730 | 146 |
| EC2 nœuds | 4 × t3.medium × ~30 $ | 120 |
| EBS gp3 | 4 × 30 Go × 0,08 $ | 10 |
| ALB | 2 × (16 $ fixe + ~8 $ LCU) | 48 |
| NAT Gateway | 2 × (33 $ fixe + ~5 $ data) | 76 |
| VPC interface endpoints | 20 endpoint-AZ × ~7,3 $ | 146 |
| ElastiCache Serverless | 2 × (stockage ~90 $ + ECPU ~10 $) | ~200 |
| CloudFront + Route 53 | edge, requêtes, zone | 10–25 |
| ECR / S3 / CloudWatch | images, logs, métriques | 15–40 |
| Aurora DSQL | DPU + stockage, usage faible | 30–100 |
| **Total** | | **~780–930** |

Fourchette basse si le cache reste au minimum, peu de logs, pas de domaine ;
fourchette haute avec du trafic de test soutenu, des logs longs et plusieurs
images ECR.

## Ce qui coûte cher (et comment réduire)

| Levier | Économie | Contrepartie |
|---|---|---|
| `terraform destroy` après la démo | ~100 % | reconstruire la stack |
| Supprimer les VPC interface endpoints non utilisés | ~30–60 $/région | trafic AWS via NAT (coût data) |
| Un seul NAT | déjà appliqué | SPOF AZ |
| `t3.small` au lieu de `t3.medium` | ~40 $ | moins de marge pour pods + addons |
| Spot pour les nœuds | ~60 % sur EC2 | interruptions, à éviter pour le plan de données |
| ElastiCache au minimum (1 Go) | variable | moins de marge de cache |
| CloudFront `PriceClass_100` | déjà appliqué | pas d'edge Amérique du Sud/Australie |
| Réduire la rétention CloudWatch | quelques dollars | moins d'historique |
| Un seul cluster EKS | ~73 $ + nœuds | **ne respecte plus l'active-active** |

## Points de vigilance

- **EKS control plane** est facturé même sans nœud.
- **NAT Gateway** est facturé à l'heure même sans trafic.
- **VPC interface endpoints** sont facturés par AZ et par heure.
- **ElastiCache Serverless** facture le stockage à l'heure ; un plancher de
  1 Go s'applique côté limites de cache.
- **DSQL** est sans serveur mais facturé à l'usage (DPU, stockage) ; une démo
  inactive reste peu coûteuse, mais vérifiez vos quotas.
- **CloudFront** facture les requêtes et la sortie data ; un load test massif
  se voit sur la facture.
- Les prix varient selon la région ; `us-east-1` est généralement la moins
  chère des deux régions US.

## Garde-fous recommandés

1. Tagguer toutes les ressources (`Project`, `Environment`, `Owner`) — c'est
   déjà fait via `default_tags`.
2. Créer un budget AWS avec alerte à 50/80/100 %.
3. Ne pas laisser la stack allumée la nuit.
4. Lancer les tests de charge avec des volumes bornés (500–1000 requêtes).
5. Détruire avec `./scripts/destroy.sh` et vérifier la console (NAT, EKS, DSQL,
   CloudFront, Route 53).
