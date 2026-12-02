# Contrat HTTP — ledger-api

Base URL : `https://api.<domaine>` (Route 53 latence) ou l'URL CloudFront
retournée par `terraform output api_url` en mode sans domaine. En mode démo
gratuite, l'URL est celle de Render ou `http://localhost:8080`.

L'application expose aussi une **interface web** :

- `GET /` : page de démo interactive (scénario complet en un clic) ;
- `GET /architecture.svg` : schéma d'architecture ;
- `GET /api/v1` : index JSON des endpoints.

Toutes les réponses sont en JSON, avec les en-têtes :

- `X-Region` : région qui a traité la requête (`us-east-1`, `us-west-2`) ;
- `X-Request-Id` : identifiant de corrélation (fourni ou généré).

## Santé

### `GET /healthz`

Toujours 200 si le processus répond. Utilisé en liveness.

```json
{"status":"ok","region":"us-east-1"}
```

### `GET /readyz`

200 si DSQL répond ; 503 sinon. Redis dégradé ne retire pas le pod du Service :
les sessions sont relues depuis DSQL.

```json
{
  "status": "ready",
  "region": "us-east-1",
  "dsql": "ok",
  "redis": "ok"
}
```

Si Redis est tombé :

```json
{"status":"degraded","region":"us-east-1","dsql":"ok","redis":"degraded"}
```

### `GET /api/v1/info`

```json
{
  "service": "ledger-api",
  "version": "1.0.0",
  "region": "us-west-2",
  "store": "aurora-dsql",
  "cache": "elasticache-serverless"
}
```

## Comptes

### `POST /api/v1/accounts`

```bash
curl -sS -X POST "$API_URL/api/v1/accounts" \
  -H 'Content-Type: application/json' \
  -d '{"owner":"alice","initial_balance_cents":100000}'
```

`201 Created` :

```json
{
  "id": "f3b1...",
  "owner": "alice",
  "balance_cents": 100000,
  "currency": "EUR",
  "created_at": "2026-12-02T10:00:00Z",
  "updated_at": "2026-12-02T10:00:00Z"
}
```

### `GET /api/v1/accounts/{id}`

```bash
curl -sS "$API_URL/api/v1/accounts/<id>"
```

`200` avec le compte, `404` si inconnu.

## Transferts

### `POST /api/v1/transfers`

En-tête `Idempotency-Key` **obligatoire** (ou champ `idempotency_key` dans le
corps). La clé est unique dans DSQL : un rejeu ne débite pas deux fois.

```bash
curl -sS -X POST "$API_URL/api/v1/transfers" \
  -H 'Content-Type: application/json' \
  -H "Idempotency-Key: $(uuidgen)" \
  -d '{
    "from_account": "<alice-id>",
    "to_account": "<bob-id>",
    "amount_cents": 2500
  }'
```

Premier appel : `201 Created`.

```json
{
  "transfer": {
    "id": "9a2c...",
    "idempotency_key": "0d1e...",
    "from_account": "f3b1...",
    "to_account": "77aa...",
    "amount_cents": 2500,
    "status": "committed",
    "origin_region": "us-east-1",
    "created_at": "2026-12-02T10:01:00Z"
  },
  "idempotent_replay": false
}
```

Rejeu de la même clé et du même payload : `200 OK`, même `transfer.id`,
`idempotent_replay: true`.

Erreurs :

| Statut | Code | Cause |
|---|---|---|
| 400 | `invalid_json` / `invalid_request` | corps, compte, montant ou clé invalide |
| 404 | `not_found` | compte source ou destination inconnu |
| 409 | `insufficient_funds` | solde insuffisant (vérifié dans la transaction) |
| 409 | `idempotency_conflict` | même clé, payload différent |
| 500 | `internal_error` | erreur non prévue (logguée) |

### `GET /api/v1/transfers/{idempotency_key}`

```bash
curl -sS "$API_URL/api/v1/transfers/<idempotency-key>"
```

`200` avec le transfert, `404` si inconnu.

## Sessions

### `POST /api/v1/sessions`

```bash
curl -sS -X POST "$API_URL/api/v1/sessions" \
  -H 'Content-Type: application/json' \
  -d '{"subject":"user-42"}'
```

`201 Created` :

```json
{
  "session": {
    "id": "c0de...",
    "subject": "user-42",
    "region": "us-east-1",
    "created_at": "2026-12-02T10:02:00Z",
    "expires_at": "2026-12-02T10:32:00Z"
  },
  "cache": "dsql+redis"
}
```

### `GET /api/v1/sessions/{id}`

```bash
curl -sS "$API_URL/api/v1/sessions/<id>"
```

```json
{
  "session": { "...": "..." },
  "source": "redis"
}
```

`source` vaut `redis` (chemin chaud) ou `dsql` (cache froid, autre région,
repli après incident Redis). La durée de vie par défaut est de 30 minutes
(`SESSION_TTL`).

## Variables d'environnement du pod

Deux modes de stockage, choisis par les variables d'environnement :

| Variable | Mode AWS | Mode démo gratuite |
|---|---|---|
| `DSQL_ENDPOINT` | `<cluster-id>.<service-id>.<region>.on.aws` (PrivateLink) | — |
| `DATABASE_URL` | — | `postgresql://...` (Neon/Render/Postgres local) |
| `REDIS_ADDR` + `REDIS_TLS` | endpoint ElastiCache `host:6379`, TLS `true` | — |
| `REDIS_URL` | — | `redis://...` ou `rediss://...` (Upstash/local) |
| `APP_REGION` | région affichée (défaut : `AWS_REGION`) | `demo` ou `local` |
| `PORT` | `8080` | `8080` |
| `SESSION_TTL` | `30m` | `30m` |
| `LOG_LEVEL` | `info` / `debug` / `warn` / `error` | idem |

Si `DATABASE_URL` ou `REDIS_URL` est défini, le mode démo correspondant est
activé ; sinon l'application utilise le connecteur Aurora DSQL et
ElastiCache.

Les credentials AWS ne sont pas dans le manifeste : le SDK les obtient via
**EKS Pod Identity** (association Terraform entre le ServiceAccount
`ledger/ledger-api` et le rôle IAM). Le connecteur DSQL génère ensuite un token
IAM par connexion.

## Sécurité

Cette API de démonstration **n'authentifie pas** les clients. Avant toute
exposition publique, ajouter :

- un authorizer (Cognito, OIDC, API Gateway) ou une validation JWT ;
- une limitation de débit (WAF) ;
- une séparation des rôles base de données (l'utilisateur `admin` DSQL est
  utilisé ici pour simplifier).
