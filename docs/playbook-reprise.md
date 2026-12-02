# Playbook de reprise — 1000 projets AWS

Ce document est le mode d'emploi réutilisable pour tous les autres projets.
Le projet 001 (plateforme transactionnelle active-active) sert de référence :

- dépôt : <https://github.com/JourapresJour/projet-001-aws-active-active>
- démo : bouton **Deploy to Render** dans le README
- coût : **0 €** (hors démo AWS courte optionnelle)

---

## 1. La règle d'or

> **0 € par projet.** On documente, on valide localement, on publie un dépôt
> GitHub et, pour les projets vitrines, une démo en ligne gratuite.
> On ne déploie pas 1000 stacks AWS.

| Mode | Coût | Usage |
|---|---:|---|
| Portfolio : code + docs + schéma | 0 € | **tous les projets** |
| Dépôt GitHub public + démo Render | 0 € | projets vitrines |
| Démo AWS réelle courte (2–3 h) | ~3–4 € | 1 à 3 projets maximum |
| Stack AWS 24/7 | ~780–930 $/mois | jamais dans ce budget |

Budget 80 € : garder 0 € pour les 1000 projets, réserver ~10 € à 2–3 démos
AWS enregistrées, et conserver le reste en sécurité.

---

## 2. Définition de « projet terminé »

Un projet est terminé quand il a :

- [ ] un **README** clair : objectif, services, architecture, coût, limites ;
- [ ] un **schéma d'architecture** (SVG ou PNG) ;
- [ ] une **documentation technique** : flux, choix, sécurité, runbook ;
- [ ] de l'**IaC Terraform** (ou CloudFormation selon le projet) ;
- [ ] une **validation locale** : `terraform fmt/validate`, build, tests ;
- [ ] des **scripts** de déploiement/test/destruction ;
- [ ] un **dépôt GitHub public** avec description et topics ;
- [ ] une **démo en ligne gratuite** (si le projet s'y prête) ;
- [ ] un **post LinkedIn** avec lien démo + dépôt ;
- [ ] une ligne dans le **tableau de suivi** (§15).

Pas besoin de déployer AWS pour cocher ces cases.

---

## 3. Arborescence standard

```text
projet-XXX-slug/
├── README.md
├── .gitignore
├── .gitattributes
├── render.yaml                  # démo gratuite Render (si app)
├── docker-compose.demo.yml      # démo locale gratuite
├── docs/
│   ├── architecture.md
│   ├── runbook.md
│   ├── cost-estimate.md
│   ├── budget-demo.md
│   ├── deploy-free-demo.md
│   ├── api.md                   # si API
│   ├── playbook-reprise.md      # ce fichier
│   ├── diagrams/architecture.svg
│   └── screenshots/demo.png
├── terraform/
│   ├── versions.tf
│   ├── providers.tf
│   ├── variables.tf
│   ├── locals.tf
│   ├── main.tf
│   ├── outputs.tf
│   ├── terraform.tfvars.example
│   ├── terraform.tfvars.demo.example
│   └── modules/...
├── app/                         # si démo applicative
│   ├── Dockerfile
│   ├── go.mod / package.json / requirements.txt
│   ├── web/index.html           # interface de démo
│   └── src...
├── k8s/templates/               # si EKS
└── scripts/
    ├── preflight.sh
    ├── deploy.sh
    ├── deploy-app.sh
    ├── smoke-test.py
    ├── load-test.py
    └── destroy.sh
```

---

## 4. Étape 1 — Cadrage (15 min)

1. Ouvrir la fiche du projet dans le catalogue.
2. Noter :
   - le **niveau** (Associate / Pro / Specialty) ;
   - les **services imposés** ;
   - le **défi technique clé** ;
   - les **flux** décrits.
3. Dessiner l'architecture cible sur papier ou en SVG :
   - utilisateurs → edge → régions → données ;
   - un seul schéma lisible vaut mieux qu'un diagramme exhaustif.
4. Décider du **type de démo** (§7.1).

---

## 5. Étape 2 — Documentation (45–90 min)

Écrire d'abord, coder ensuite. Quatre documents suffisent :

| Fichier | Contenu |
|---|---|
| `README.md` | pitch, architecture, quick start, coûts, limites, liens |
| `docs/architecture.md` | flux, composants, choix, compromis, pannes |
| `docs/runbook.md` | déploiement, vérifications, incidents, destruction |
| `docs/cost-estimate.md` | coût 24/7, coût démo courte, leviers |

Règles :

- toujours distinguer **ce qui est prouvé** (code validé, démo) de **ce qui est
  décrit** (stack AWS non déployée) ;
- documenter honnêtement les limites ;
- ne pas promettre une latence impossible (voir projet 001, nuance p99) ;
- inclure le schéma dès le README.

---

## 6. Étape 3 — IaC Terraform (1–2 h)

1. Reprendre les modules du projet 001 quand c'est pertinent.
2. Adapter les services imposés au projet.
3. Ajouter des **garde-fous** : régions distinctes, validation des variables,
   `terraform_data` avec `precondition`.
4. Prévoir un **profil démo courte** :
   - petites instances ;
   - 1 AZ ou 1 NAT si possible ;
   - pas de domaine ;
   - suppression sans protection.
5. Valider sans déployer :

```bash
terraform fmt -recursive
terraform init -backend=false
terraform validate
```

6. Ne **pas** lancer `terraform apply` sur AWS par défaut. Si une démo AWS est
   prévue, utiliser `docs/budget-demo.md` et détruire immédiatement.

---

## 7. Étape 4 — Démo applicative (1–2 h)

### 7.1 Choisir le type de démo

| Type de projet | Démo recommandée | Backend |
|---|---|---|
| Architect / API / web | Application + interface + PostgreSQL/Redis | réel |
| DevOps / CI-CD | Pipeline simulé + dashboard de déploiements | mock ou PostgreSQL |
| Data / analytics | Petit jeu de données + dashboard + requêtes | PostgreSQL |
| ML / IA | Interface + réponses simulées, jamais d'API payante | mock |
| Security | Dashboard d'alertes/règles simulées | mock |
| IoT | Simulateur de télémétrie + graphes | mock ou PostgreSQL |
| FinOps | Dashboard de coûts + scénarios | mock |
| Réseau / DR | Schéma interactif + bouton « simuler une panne » | mock |
| Projet sans interface | Page statique : schéma + explications + captures | aucun |

> Ne jamais déployer publiquement un lab de sécurité volontairement vulnérable.
> Utiliser une simulation ou une démo locale.

### 7.2 Mode démo gratuit

Le patron du projet 001 :

- API + interface servies par le même binaire ;
- `DATABASE_URL` → PostgreSQL standard ;
- `REDIS_URL` → Redis standard ;
- `APP_REGION=demo` ;
- bouton **Lancer le scénario complet** qui prouve le fonctionnement ;
- bandeau qui précise : « démo gratuite, pas la stack AWS ».

Bascule de mode :

```text
AWS       : DSQL_ENDPOINT + REDIS_ADDR + AWS_REGION
Démo      : DATABASE_URL  + REDIS_URL  + APP_REGION=demo
```

Le même code sert aux deux modes.

---

## 8. Étape 5 — Validation locale (15 min)

```bash
# Terraform
terraform -chdir=terraform fmt -recursive -check
terraform -chdir=terraform init -backend=false
terraform -chdir=terraform validate

# Application
cd app && gofmt -l . && go build ./... && go vet ./... && go test ./...
# ou npm test / pytest

# Manifestes Kubernetes rendus (si applicable)
python - <<'PY'
import yaml
for doc in yaml.safe_load_all(open('k8s/templates/app.yaml.tmpl')):
    assert doc is None or 'kind' in doc
print('YAML OK')
PY

# Schéma
python -c "import xml.etree.ElementTree as ET; ET.parse('docs/diagrams/architecture.svg'); print('SVG OK')"
```

Si Docker est disponible :

```bash
docker compose -f docker-compose.demo.yml up --build
```

---

## 9. Étape 6 — Publication GitHub (15 min)

### Nommage

```text
projet-001-aws-active-active
projet-002-multi-az-failover
projet-003-microservices-observability
```

Format : `projet-<ID 3 chiffres>-<slug court>`.

### Création

```bash
cd projet-XXX-slug
git init -b main
git config user.name "<TON_COMPTE_GITHUB>"
git config user.email "<TON_COMPTE_GITHUB>@users.noreply.github.com"

# vérifier les secrets AVANT
grep -RInE "AKIA[0-9A-Z]{16}|aws_secret_access_key|BEGIN .*PRIVATE KEY" . \
  --exclude-dir=.git || echo "aucun secret"

git add .
git commit -m "projet XXX: <titre court>"
gh repo create <TON_COMPTE_GITHUB>/projet-XXX-slug \
  --public --source=. --remote=origin --push \
  --description "<titre> — <services> + démo web"
gh repo edit <TON_COMPTE_GITHUB>/projet-XXX-slug \
  --add-topic aws --add-topic terraform --add-topic architecture
```

Ajouter des topics spécifiques : `eks`, `aurora-dsql`, `glue`, `bedrock`, etc.

### Règles de sécurité

- jamais de `terraform.tfvars`, `.env`, clé AWS ou token ;
- `.gitignore` et `.gitattributes` présents ;
- email de commit en `noreply` ;
- vérifier `git status` avant `git push`.

---

## 10. Étape 7 — Démo en ligne Render (15 min + build)

### Bouton dans le README

```markdown
[![Deploy to Render](https://render.com/images/deploy-to-render-button.svg)](https://render.com/deploy?repo=https://github.com/<TON_COMPTE_GITHUB>/projet-XXX-slug)
```

### Modèle `render.yaml`

```yaml
databases:
  - name: projet-xxx-db
    databaseName: app
    user: app
    plan: free
    region: oregon
    postgresMajorVersion: "16"

services:
  - type: keyvalue
    name: projet-xxx-redis
    plan: free
    region: oregon
    ipAllowList: []
    maxmemoryPolicy: allkeys-lru
    persistenceMode: "off"

  - type: web
    name: projet-xxx-demo
    runtime: docker
    plan: free
    region: oregon
    rootDir: app
    dockerfilePath: ./Dockerfile
    healthCheckPath: /healthz
    autoDeploy: true
    envVars:
      - key: DATABASE_URL
        fromDatabase:
          name: projet-xxx-db
          property: connectionString
      - key: REDIS_URL
        fromService:
          type: keyvalue
          name: projet-xxx-redis
          property: connectionString
      - key: APP_REGION
        value: demo
```

### Modèle `docker-compose.demo.yml`

```yaml
name: projet-xxx-demo
services:
  postgres:
    image: postgres:16-alpine
    environment:
      POSTGRES_USER: app
      POSTGRES_PASSWORD: app
      POSTGRES_DB: app
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U app -d app"]
      interval: 3s
      timeout: 3s
      retries: 20
  redis:
    image: redis:7-alpine
  api:
    build: ./app
    environment:
      DATABASE_URL: postgres://app:app@postgres:5432/app?sslmode=disable
      REDIS_URL: redis://redis:6379/0
      APP_REGION: local
      PORT: "8080"
    ports: ["8080:8080"]
    depends_on:
      postgres: { condition: service_healthy }
      redis: { condition: service_started }
```

### Limites Render gratuites

- service web endormi après 15 min (cold start 30–60 s) ;
- PostgreSQL gratuit limité à 1 Go et **expire après 30 jours** ;
- un seul PostgreSQL gratuit par workspace ;
- ressources limitées : suffisant pour une démo LinkedIn.

### Après 30 jours

Recréer la base via le Blueprint, ou utiliser un PostgreSQL externe gratuit
(Neon) et remplacer `DATABASE_URL` dans le dashboard Render. Le code ne change
pas.

---

## 11. Étape 8 — Post LinkedIn (20 min)

1. Ouvrir la démo, cliquer sur le scénario complet.
2. Capturer la page (soldes + journal) et le schéma.
3. Publier avec le modèle ci-dessous.
4. Mettre le lien de la démo dans la description du dépôt GitHub.

### Modèle de post

```text
🚀 Projet XXX/1000 — <Titre>

J'ai conçu <une phrase d'architecture>.
Services : <services imposés>.
Défi : <défi technique> → <réponse en une phrase>.

🟢 Démo en ligne (gratuite) : <URL_RENDER>
💻 Code + Terraform + schéma : <URL_GITHUB>

La démo en ligne tourne sur PostgreSQL/Redis managés pour rester gratuite ;
l'infrastructure AWS réelle est décrite dans Terraform et validée localement.
Une démo AWS courte peut être déployée pour ~3–4 €.

#AWS #Cloud #Terraform #Architecture <3–5 hashtags spécifiques>
```

Rester honnête :

- ne pas prétendre que la démo Render est EKS/DSQL/Glue/Bedrock ;
- dire clairement « architecture AWS dans Terraform, démo applicative gratuite » ;
- joindre la capture et le schéma.

---

## 12. Étape 9 — Démo AWS courte optionnelle (~3–4 €)

Uniquement pour 1 à 3 projets vitrines.

1. Compte AWS autorisé et profil configuré.
2. `terraform.tfvars.demo.example` : petites instances, pas de domaine,
   protection de suppression désactivée.
3. Prévenir : 25–40 min de déploiement, 20–30 min de tests, 10–20 min de
   destruction.
4. Enregistrer une vidéo : déploiement, smoke test, bascule, console.
5. **Détruire immédiatement** et vérifier la console.
6. Publier la vidéo + le dépôt.

Voir le modèle complet du projet 001 :
`docs/budget-demo.md`.

---

## 13. Modèles prêts à copier

### `.gitignore`

```gitignore
.terraform/
*.tfstate
*.tfstate.*
*.tfplan
terraform.tfvars
backend.tf

app/bin/
app/.env
node_modules/
__pycache__/
*.pyc

.tools/
*.pem
.env
.DS_Store
.idea/
.vscode/
```

### `.gitattributes`

```gitattributes
* text=auto eol=lf
*.png binary
*.jpg binary
```

### Squelette de README

```markdown
# Projet XXX — <Titre>

> Niveau | Services | Défi technique

[![Deploy to Render](https://render.com/images/deploy-to-render-button.svg)](<URL_RENDER_DEPLOY>)

## 1. Ce que fait le projet
## 2. Architecture
![Architecture](docs/diagrams/architecture.svg)
## 3. Démo en ligne (gratuite)
<URL_RENDER>
## 4. Démarrage local
## 5. Validation
## 6. Coûts
## 7. Limites assumées
```

---

## 14. Checklist finale

Avant de publier :

- [ ] aucun secret dans le dépôt ;
- [ ] `terraform validate` OK ;
- [ ] build + tests OK ;
- [ ] README avec schéma, coûts, limites ;
- [ ] démo testée (scénario complet) ;
- [ ] capture d'écran sans données personnelles ;
- [ ] post LinkedIn honnête (démo ≠ AWS) ;
- [ ] dépôt public avec description et topics ;
- [ ] URL de démo ajoutée dans le README et la description GitHub ;
- [ ] ligne ajoutée au tableau de suivi.

---

## 15. Tableau de suivi

À recopier dans un fichier `SUIVI.md` à la racine du workspace :

| ID | Titre | Niveau | Dépôt | Démo | AWS courte | Statut |
|---|---|---|---|---|---|---|
| 001 | Plateforme active-active | Architect Pro | [lien](https://github.com/JourapresJour/projet-001-aws-active-active) | Render | non | publié |
| 002 | Application multi-AZ | Architect Associate | — | — | — | à faire |
| 003 | Microservices observabilité | Architect Pro | — | — | — | à faire |

Statuts : `à faire`, `en cours`, `pack prêt`, `publié`, `démo en ligne`.

---

## 16. Erreurs fréquentes

| Erreur | Conséquence | Correction |
|---|---|---|
| Déployer AWS pour chaque projet | budget explosé | 0 € par projet, démo Render |
| Oublier `terraform destroy` | ~18–25 €/jour | checklist + alerte budget |
| Post LinkedIn qui laisse croire que Render = AWS | perte de crédibilité | préciser « démo applicative » |
| Secrets dans Git | fuite | `grep` + `.gitignore` avant commit |
| Démo sans bouton scénario | visiteur perdu | bouton « Lancer le scénario complet » |
| Docs qui promettent l'impossible | mauvaise évaluation | documenter les compromis |
| Repo sans README/schéma | projet invisible | README + SVG obligatoires |
| PostgreSQL Render expiré | démo cassée | recréer la base / Neon |

---

## 17. Référence projet 001

- Dépôt : <https://github.com/JourapresJour/projet-001-aws-active-active>
- Architecture : `docs/architecture.md`
- Démo gratuite : `docs/deploy-free-demo.md`
- Budget : `docs/budget-demo.md`
- Runbook AWS : `docs/runbook.md`
- Contrat API : `docs/api.md`

Pour le projet suivant : copier ce playbook, remplacer `XXX` et le slug,
puis suivre les étapes 1 à 9. Le reste du pack 001 sert de gabarit.
