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

## Option B — En ligne permanent, 0 € (Render uniquement)

Le fichier `render.yaml` crée **en un seul Blueprint** :

- un service web Docker gratuit (`projet001-ledger-demo`) ;
- un PostgreSQL gratuit (`projet001-db`) ;
- un Redis gratuit (`projet001-redis`, Key Value).

Les URLs sont injectées automatiquement : **aucun secret à copier**.

### Étapes

1. Ouvrir le lien de déploiement direct :

   <https://render.com/deploy?repo=https://github.com/JourapresJour/projet-001-aws-active-active>

2. Se connecter avec GitHub (compte gratuit).
3. Autoriser Render à lire le dépôt si demandé.
4. Render lit `render.yaml` et propose le service web, le PostgreSQL et le
   Redis ; cliquer sur **Apply** / **Deploy Blueprint**.
5. Attendre le premier déploiement (5–10 min).
6. Ouvrir l'URL du service, du type :
   `https://projet001-ledger-demo.onrender.com`.

### Limites du gratuit

- Le service web **s'endort après 15 min** d'inactivité ; la première requête
  peut prendre 30–60 s (cold start). C'est normal.
- Le PostgreSQL Render gratuit **expire après 30 jours**. Il suffit de recréer
  la base (ou de resynchroniser le Blueprint) pour prolonger la démo.
- Redis gratuit : quotas mémoire limités, suffisants pour la démo.
- Pas d'authentification : n'y mettez aucune donnée réelle.
- Les comptes créés restent en base entre deux visites.

### Après les 30 jours

Deux options :

- supprimer l'ancienne base et resynchroniser le Blueprint (nouvelle base
  gratuite) ;
- ou passer à un PostgreSQL gratuit externe (Neon) et remplacer `DATABASE_URL`
  dans le dashboard Render — le code ne change pas.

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

Dépôt public :

<https://github.com/JourapresJour/projet-001-aws-active-active>

Pour mettre à jour :

```bash
git add .
git commit -m "mise à jour de la démo"
git push
```

Render redéploie automatiquement (`autoDeploy: true`).

Vérifier avant publication :

- aucun fichier `terraform.tfvars` réel ;
- aucune clé AWS ou secret ;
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
> 💻 Code + Terraform + schéma : <https://github.com/JourapresJour/projet-001-aws-active-active>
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
