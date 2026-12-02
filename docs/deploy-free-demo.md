# Démo en ligne gratuite (0 €)

Objectif : avoir un lien cliquable pour LinkedIn qui montre **l'application qui
fonctionne**, sans payer AWS. La démo utilise PostgreSQL + Redis managés ;
l'infrastructure AWS du projet (Route 53, CloudFront, EKS, Aurora DSQL,
ElastiCache) reste décrite dans Terraform et déployable séparément.

> Cette démo n'est **pas** la stack AWS. Elle prouve l'API, les transferts
> idempotents, les sessions et le cache. Le schéma et le code Terraform prouvent
> la conception AWS.

---

## Option A — Local, 0 €, 2 minutes (Docker)

```bash
docker compose -f docker-compose.demo.yml up --build
```

Ouvrir <http://localhost:8080>, cliquer sur **Lancer le scénario complet**.

Arrêt :

```bash
docker compose -f docker-compose.demo.yml down -v
```

---

## Option B — En ligne permanent, 0 € (Render + Neon + Upstash)

### 1. Base PostgreSQL gratuite — Neon

1. Créer un compte sur <https://neon.tech>.
2. Créer un projet (région proche de toi).
3. Copier la **connection string** `postgresql://...` et vérifier qu'elle
   contient `sslmode=require`.

### 2. Redis gratuit — Upstash

1. Créer un compte sur <https://upstash.com>.
2. Créer une base Redis (région proche).
3. Copier l'URL **TLS** `rediss://default:...@...upstash.io:6379`.

### 3. Hébergement gratuit — Render

1. Pousser ce projet sur un dépôt GitHub **public** (voir section 5).
2. Sur <https://render.com> : **New → Blueprint**.
3. Connecter le dépôt ; Render lit `render.yaml`.
4. Renseigner les secrets demandés :
   - `DATABASE_URL` = URL Neon ;
   - `REDIS_URL` = URL Upstash (`rediss://...`).
5. Appliquer le Blueprint et attendre le premier déploiement.
6. Ouvrir `https://projet001-ledger-demo.onrender.com`.

### Limites du gratuit

- Le service Render gratuit **s'endort après 15 min** d'inactivité ; la première
  requête peut prendre 30–60 s (cold start). C'est normal.
- Neon/Upstash ont des quotas gratuits ; suffisants pour une démo LinkedIn.
- Pas d'authentification : n'y mettez aucune donnée réelle.
- Les comptes créés restent en base entre deux visites.

---

## 4. Captures et vidéo pour LinkedIn

1. Ouvrir la démo en ligne.
2. Cliquer sur **Lancer le scénario complet** : comptes, transfert, sessions.
3. Attendre le journal « Scénario complet terminé ».
4. Capturer :
   - la page complète avec les soldes et le journal ;
   - le schéma d'architecture (`/architecture.svg`) ;
   - éventuellement une courte vidéo (30–60 s) qui clique sur le scénario.
5. Publier le lien de la démo + le dépôt GitHub.

---

## 5. Dépôt GitHub

Le projet n'est pas encore un dépôt git. Pour le publier :

```bash
git init
git add .
git commit -m "projet 001: plateforme transactionnelle active-active"
gh repo create JourapresJour/projet-001-aws-active-active --public --source=. --push
```

Vérifier avant publication :

- aucun fichier `terraform.tfvars` réel ;
- aucune clé AWS, aucun secret Upstash/Neon ;
- `.gitignore` présent.

---

## 6. Modèle de post LinkedIn

> **Projet 001/1000 — plateforme transactionnelle mondiale active-active**
>
> J'ai conçu une architecture AWS multi-région active-active :
> Route 53 (latence) → CloudFront → ALB → EKS dans 2 régions, Aurora DSQL
> appairé avec région témoin, ElastiCache pour les sessions, transferts ACID
> idempotents avec retry OCC.
>
> 🟢 Démo en ligne (gratuite) : `<URL_RENDER>`
> 💻 Code + Terraform + schéma : `<URL_GITHUB>`
>
> La démo en ligne tourne sur PostgreSQL/Redis managés pour rester gratuite ;
> l'infrastructure AWS réelle est décrite dans Terraform et validée localement.
> Une démo AWS courte peut être déployée pour ~3–4 €.
>
> #AWS #Cloud #Terraform #Kubernetes #Go #Architecture

Rester honnête : la démo en ligne **n'est pas** EKS/DSQL. Elle prouve l'API et
la logique ; le dépôt prouve la conception AWS.

---

## 7. Alternative : démo AWS réelle enregistrée (~3–4 €)

Voir [budget-demo.md](budget-demo.md). C'est la preuve la plus forte : stack
réelle, test de bascule, puis destruction. À réserver à un projet vitrine.
