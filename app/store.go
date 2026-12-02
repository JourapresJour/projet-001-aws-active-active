package main

import (
	"context"
	"crypto/rand"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"time"

	"github.com/awslabs/aurora-dsql-connectors/go/pgx/occretry"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/redis/go-redis/v9"
)

var (
	errNotFound            = errors.New("ressource introuvable")
	errAccountNotFound     = errors.New("compte introuvable")
	errInsufficientFunds   = errors.New("solde insuffisant")
	errIdempotencyConflict = errors.New("cle d'idempotence reutilisee avec un payload different")
)

type Account struct {
	ID           string    `json:"id"`
	Owner        string    `json:"owner"`
	BalanceCents int64     `json:"balance_cents"`
	Currency     string    `json:"currency"`
	CreatedAt    time.Time `json:"created_at"`
	UpdatedAt    time.Time `json:"updated_at"`
}

type Transfer struct {
	ID             string    `json:"id"`
	IdempotencyKey string    `json:"idempotency_key"`
	FromAccount    string    `json:"from_account"`
	ToAccount      string    `json:"to_account"`
	AmountCents    int64     `json:"amount_cents"`
	Status         string    `json:"status"`
	OriginRegion   string    `json:"origin_region"`
	CreatedAt      time.Time `json:"created_at"`
}

type Session struct {
	ID        string    `json:"id"`
	Subject   string    `json:"subject"`
	Region    string    `json:"region"`
	CreatedAt time.Time `json:"created_at"`
	ExpiresAt time.Time `json:"expires_at"`
}

type Store struct {
	db         occretry.DB
	cache      *redis.Client
	region     string
	storage    string
	cacheLabel string
	sessionTTL time.Duration
	logger     *slog.Logger
}

func (s *Store) EnsureSchema(ctx context.Context) error {
	ctx, cancel := context.WithTimeout(ctx, 3*time.Minute)
	defer cancel()

	statements := []string{
		`CREATE TABLE IF NOT EXISTS accounts (
			id TEXT PRIMARY KEY,
			owner TEXT NOT NULL,
			balance_cents BIGINT NOT NULL CHECK (balance_cents >= 0),
			currency TEXT NOT NULL DEFAULT 'EUR',
			created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
			updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
		)`,
		`CREATE TABLE IF NOT EXISTS transfers (
			id TEXT PRIMARY KEY,
			idempotency_key TEXT NOT NULL UNIQUE,
			from_account TEXT NOT NULL,
			to_account TEXT NOT NULL,
			amount_cents BIGINT NOT NULL CHECK (amount_cents > 0),
			status TEXT NOT NULL,
			origin_region TEXT NOT NULL,
			created_at TIMESTAMPTZ NOT NULL DEFAULT now()
		)`,
		`CREATE TABLE IF NOT EXISTS sessions (
			id TEXT PRIMARY KEY,
			subject TEXT NOT NULL,
			region TEXT NOT NULL,
			created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
			expires_at TIMESTAMPTZ NOT NULL
		)`,
	}

	for _, stmt := range statements {
		if _, err := s.db.Exec(ctx, stmt); err != nil {
			return fmt.Errorf("creation du schema: %w", err)
		}
	}
	return nil
}

// Check renvoie separement l'etat DSQL (critique) et Redis (degradable).
// L'API reste prete si DSQL repond : les sessions sont alors relues depuis
// DSQL et le cache se rehydrate quand Redis revient.
func (s *Store) Check(ctx context.Context) (dsqlErr, redisErr error) {
	// DSQL d'abord : si Redis bloque, on veut deja savoir si le chemin
	// critique est disponible.
	var one int
	if err := s.db.QueryRow(ctx, "SELECT 1").Scan(&one); err != nil {
		dsqlErr = fmt.Errorf("dsql: %w", err)
	}

	if err := s.cache.Ping(ctx).Err(); err != nil {
		redisErr = fmt.Errorf("redis: %w", err)
	}
	return dsqlErr, redisErr
}

// ---------------------------------------------------------------------------
// Comptes
// ---------------------------------------------------------------------------

func (s *Store) CreateAccount(ctx context.Context, owner string, initialBalance int64) (Account, error) {
	if owner == "" {
		return Account{}, errors.New("owner est requis")
	}
	if initialBalance < 0 {
		return Account{}, errors.New("initial_balance_cents doit etre >= 0")
	}

	id := newUUID()
	if _, err := s.db.Exec(ctx,
		`INSERT INTO accounts (id, owner, balance_cents) VALUES ($1, $2, $3)`,
		id, owner, initialBalance,
	); err != nil {
		return Account{}, err
	}
	return s.GetAccount(ctx, id)
}

func (s *Store) GetAccount(ctx context.Context, id string) (Account, error) {
	var a Account
	err := s.db.QueryRow(ctx,
		`SELECT id, owner, balance_cents, currency, created_at, updated_at
		 FROM accounts WHERE id = $1`, id,
	).Scan(&a.ID, &a.Owner, &a.BalanceCents, &a.Currency, &a.CreatedAt, &a.UpdatedAt)
	if errors.Is(err, pgx.ErrNoRows) {
		return Account{}, errNotFound
	}
	return a, err
}

// ---------------------------------------------------------------------------
// Transferts : transaction ACID + idempotence + retry OCC
// ---------------------------------------------------------------------------

func (s *Store) Transfer(ctx context.Context, from, to string, amount int64, idempotencyKey string) (Transfer, bool, error) {
	if from == "" || to == "" {
		return Transfer{}, false, errors.New("from_account et to_account sont requis")
	}
	if from == to {
		return Transfer{}, false, errors.New("les comptes source et destination doivent differer")
	}
	if amount <= 0 {
		return Transfer{}, false, errors.New("amount_cents doit etre > 0")
	}
	if idempotencyKey == "" {
		return Transfer{}, false, errors.New("idempotency_key est requis")
	}

	// Rejeu rapide : la cle existe deja.
	existing, err := s.getTransferByIdempotencyKey(ctx, idempotencyKey)
	if err == nil {
		if existing.FromAccount != from || existing.ToAccount != to || existing.AmountCents != amount {
			return Transfer{}, true, errIdempotencyConflict
		}
		return existing, true, nil
	}
	if !errors.Is(err, errNotFound) {
		return Transfer{}, false, err
	}

	var result Transfer
	err = s.db.WithTransaction(ctx, func(tx pgx.Tx) error {
		tag, err := tx.Exec(ctx,
			`UPDATE accounts
			 SET balance_cents = balance_cents - $1, updated_at = now()
			 WHERE id = $2 AND balance_cents >= $1`,
			amount, from,
		)
		if err != nil {
			return err
		}
		if tag.RowsAffected() != 1 {
			var exists bool
			if err := tx.QueryRow(ctx, `SELECT EXISTS(SELECT 1 FROM accounts WHERE id = $1)`, from).Scan(&exists); err != nil {
				return err
			}
			if !exists {
				return errAccountNotFound
			}
			return errInsufficientFunds
		}

		tag, err = tx.Exec(ctx,
			`UPDATE accounts
			 SET balance_cents = balance_cents + $1, updated_at = now()
			 WHERE id = $2`,
			amount, to,
		)
		if err != nil {
			return err
		}
		if tag.RowsAffected() != 1 {
			return errAccountNotFound
		}

		id := newUUID()
		if _, err := tx.Exec(ctx,
			`INSERT INTO transfers
				(id, idempotency_key, from_account, to_account, amount_cents, status, origin_region)
			 VALUES ($1, $2, $3, $4, $5, 'committed', $6)`,
			id, idempotencyKey, from, to, amount, s.region,
		); err != nil {
			return err
		}

		return tx.QueryRow(ctx,
			`SELECT id, idempotency_key, from_account, to_account, amount_cents, status, origin_region, created_at
			 FROM transfers WHERE id = $1`, id,
		).Scan(
			&result.ID, &result.IdempotencyKey, &result.FromAccount, &result.ToAccount,
			&result.AmountCents, &result.Status, &result.OriginRegion, &result.CreatedAt,
		)
	})

	if err != nil {
		var pgErr *pgconn.PgError
		if errors.As(err, &pgErr) && pgErr.Code == "23505" {
			// Un autre pod a insere la meme cle entre-temps : la transaction a
			// ete annulee et le solde n'a pas ete modifie.
			replay, getErr := s.getTransferByIdempotencyKey(ctx, idempotencyKey)
			if getErr != nil {
				return Transfer{}, false, getErr
			}
			if replay.FromAccount != from || replay.ToAccount != to || replay.AmountCents != amount {
				return Transfer{}, true, errIdempotencyConflict
			}
			return replay, true, nil
		}
		return Transfer{}, false, err
	}

	return result, false, nil
}

func (s *Store) GetTransfer(ctx context.Context, idempotencyKey string) (Transfer, error) {
	return s.getTransferByIdempotencyKey(ctx, idempotencyKey)
}

func (s *Store) getTransferByIdempotencyKey(ctx context.Context, key string) (Transfer, error) {
	var t Transfer
	err := s.db.QueryRow(ctx,
		`SELECT id, idempotency_key, from_account, to_account, amount_cents, status, origin_region, created_at
		 FROM transfers WHERE idempotency_key = $1`, key,
	).Scan(
		&t.ID, &t.IdempotencyKey, &t.FromAccount, &t.ToAccount,
		&t.AmountCents, &t.Status, &t.OriginRegion, &t.CreatedAt,
	)
	if errors.Is(err, pgx.ErrNoRows) {
		return Transfer{}, errNotFound
	}
	return t, err
}

// ---------------------------------------------------------------------------
// Sessions : DSQL = source de verite, ElastiCache = cache local
// ---------------------------------------------------------------------------

func (s *Store) CreateSession(ctx context.Context, subject string) (Session, error) {
	if subject == "" {
		return Session{}, errors.New("subject est requis")
	}

	now := time.Now().UTC()
	session := Session{
		ID:        newUUID(),
		Subject:   subject,
		Region:    s.region,
		CreatedAt: now,
		ExpiresAt: now.Add(s.sessionTTL),
	}

	if _, err := s.db.Exec(ctx,
		`INSERT INTO sessions (id, subject, region, created_at, expires_at)
		 VALUES ($1, $2, $3, $4, $5)`,
		session.ID, session.Subject, session.Region, session.CreatedAt, session.ExpiresAt,
	); err != nil {
		return Session{}, err
	}

	s.cacheSession(ctx, session)
	return session, nil
}

func (s *Store) GetSession(ctx context.Context, id string) (Session, string, error) {
	key := sessionKey(id)

	payload, err := s.cache.Get(ctx, key).Bytes()
	if err == nil {
		var session Session
		if err := json.Unmarshal(payload, &session); err == nil {
			return session, "redis", nil
		}
		s.logger.Warn("payload de session invalide dans redis", "session_id", id)
	} else if !errors.Is(err, redis.Nil) {
		s.logger.Warn("lecture redis impossible, repli DSQL", "error", err, "session_id", id)
	}

	var session Session
	err = s.db.QueryRow(ctx,
		`SELECT id, subject, region, created_at, expires_at
		 FROM sessions WHERE id = $1 AND expires_at > now()`, id,
	).Scan(&session.ID, &session.Subject, &session.Region, &session.CreatedAt, &session.ExpiresAt)
	if errors.Is(err, pgx.ErrNoRows) {
		return Session{}, "", errNotFound
	}
	if err != nil {
		return Session{}, "", err
	}

	s.cacheSession(ctx, session)
	return session, "dsql", nil
}

func (s *Store) cacheSession(ctx context.Context, session Session) {
	payload, err := json.Marshal(session)
	if err != nil {
		return
	}
	ttl := time.Until(session.ExpiresAt)
	if ttl <= 0 {
		return
	}
	if err := s.cache.Set(ctx, sessionKey(session.ID), payload, ttl).Err(); err != nil {
		s.logger.Warn("ecriture redis impossible", "error", err, "session_id", session.ID)
	}
}

func sessionKey(id string) string {
	return "projet001:session:" + id
}

// ---------------------------------------------------------------------------
// Utilitaires
// ---------------------------------------------------------------------------

func newUUID() string {
	var b [16]byte
	if _, err := rand.Read(b[:]); err != nil {
		panic(fmt.Sprintf("crypto/rand: %v", err))
	}
	b[6] = (b[6] & 0x0f) | 0x40 // version 4
	b[8] = (b[8] & 0x3f) | 0x80 // variant RFC 4122

	return fmt.Sprintf("%x-%x-%x-%x-%x", b[0:4], b[4:6], b[6:8], b[8:10], b[10:16])
}
