package main

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"log/slog"
	"net/http"
	"strings"
	"time"
)

type API struct {
	store  *Store
	logger *slog.Logger
	region string
}

type createAccountRequest struct {
	Owner               string `json:"owner"`
	InitialBalanceCents int64  `json:"initial_balance_cents"`
}

type createTransferRequest struct {
	FromAccount    string `json:"from_account"`
	ToAccount      string `json:"to_account"`
	AmountCents    int64  `json:"amount_cents"`
	IdempotencyKey string `json:"idempotency_key"`
}

type createSessionRequest struct {
	Subject string `json:"subject"`
}

func (a *API) index(w http.ResponseWriter, _ *http.Request) {
	page, err := webFS.ReadFile("web/index.html")
	if err != nil {
		a.logger.Error("page de demo introuvable", "error", err)
		writeError(w, http.StatusInternalServerError, "internal_error", "page indisponible")
		return
	}
	w.Header().Set("Content-Type", "text/html; charset=utf-8")
	w.Header().Set("Cache-Control", "no-cache")
	_, _ = w.Write(page)
}

func (a *API) architecture(w http.ResponseWriter, _ *http.Request) {
	page, err := webFS.ReadFile("web/architecture.svg")
	if err != nil {
		writeError(w, http.StatusInternalServerError, "internal_error", "schema indisponible")
		return
	}
	w.Header().Set("Content-Type", "image/svg+xml")
	w.Header().Set("Cache-Control", "public, max-age=3600")
	_, _ = w.Write(page)
}

func (a *API) endpoints(w http.ResponseWriter, _ *http.Request) {
	writeJSON(w, http.StatusOK, map[string]any{
		"service": "ledger-api",
		"version": version,
		"region":  a.region,
		"endpoints": []string{
			"GET /healthz",
			"GET /readyz",
			"GET /api/v1/info",
			"POST /api/v1/accounts",
			"GET /api/v1/accounts/{id}",
			"POST /api/v1/transfers",
			"GET /api/v1/transfers/{idempotency_key}",
			"POST /api/v1/sessions",
			"GET /api/v1/sessions/{id}",
		},
	})
}

func (a *API) health(w http.ResponseWriter, _ *http.Request) {
	writeJSON(w, http.StatusOK, map[string]any{
		"status": "ok",
		"region": a.region,
	})
}

func (a *API) ready(w http.ResponseWriter, r *http.Request) {
	ctx, cancel := context.WithTimeout(r.Context(), 3*time.Second)
	defer cancel()

	dsqlErr, redisErr := a.store.Check(ctx)
	if dsqlErr != nil {
		a.logger.Warn("readiness en echec : DSQL indisponible", "error", dsqlErr)
		writeJSON(w, http.StatusServiceUnavailable, map[string]any{
			"status": "unavailable",
			"region": a.region,
			"dsql":   "error",
			"redis":  dependencyLabel(redisErr),
			"error":  dsqlErr.Error(),
		})
		return
	}

	status := "ready"
	if redisErr != nil {
		status = "degraded"
		a.logger.Warn("readiness degradee : Redis indisponible, repli DSQL", "error", redisErr)
	}

	writeJSON(w, http.StatusOK, map[string]any{
		"status": status,
		"region": a.region,
		"dsql":   "ok",
		"redis":  dependencyLabel(redisErr),
	})
}

func dependencyLabel(err error) string {
	if err != nil {
		return "degraded"
	}
	return "ok"
}

func (a *API) info(w http.ResponseWriter, _ *http.Request) {
	writeJSON(w, http.StatusOK, map[string]any{
		"service": "ledger-api",
		"version": version,
		"region":  a.region,
		"store":   a.store.storage,
		"cache":   a.store.cacheLabel,
	})
}

func (a *API) createAccount(w http.ResponseWriter, r *http.Request) {
	var req createAccountRequest
	if !decodeJSON(w, r, &req) {
		return
	}
	if strings.TrimSpace(req.Owner) == "" {
		writeError(w, http.StatusBadRequest, "invalid_request", "owner est requis")
		return
	}
	if req.InitialBalanceCents < 0 {
		writeError(w, http.StatusBadRequest, "invalid_request", "initial_balance_cents doit etre >= 0")
		return
	}

	account, err := a.store.CreateAccount(r.Context(), req.Owner, req.InitialBalanceCents)
	if err != nil {
		a.fail(w, err)
		return
	}
	writeJSON(w, http.StatusCreated, account)
}

func (a *API) getAccount(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	account, err := a.store.GetAccount(r.Context(), id)
	if err != nil {
		a.fail(w, err)
		return
	}
	writeJSON(w, http.StatusOK, account)
}

func (a *API) createTransfer(w http.ResponseWriter, r *http.Request) {
	var req createTransferRequest
	if !decodeJSON(w, r, &req) {
		return
	}

	idempotencyKey := strings.TrimSpace(r.Header.Get("Idempotency-Key"))
	if idempotencyKey == "" {
		idempotencyKey = strings.TrimSpace(req.IdempotencyKey)
	}
	if idempotencyKey == "" {
		writeError(w, http.StatusBadRequest, "invalid_request", "en-tete Idempotency-Key (ou champ idempotency_key) requis")
		return
	}

	transfer, replay, err := a.store.Transfer(
		r.Context(), req.FromAccount, req.ToAccount, req.AmountCents, idempotencyKey,
	)
	if err != nil {
		a.fail(w, err)
		return
	}

	status := http.StatusCreated
	if replay {
		status = http.StatusOK
	}
	writeJSON(w, status, map[string]any{
		"transfer":          transfer,
		"idempotent_replay": replay,
	})
}

func (a *API) getTransfer(w http.ResponseWriter, r *http.Request) {
	key := r.PathValue("id")
	transfer, err := a.store.GetTransfer(r.Context(), key)
	if err != nil {
		a.fail(w, err)
		return
	}
	writeJSON(w, http.StatusOK, transfer)
}

func (a *API) createSession(w http.ResponseWriter, r *http.Request) {
	var req createSessionRequest
	if !decodeJSON(w, r, &req) {
		return
	}
	if strings.TrimSpace(req.Subject) == "" {
		writeError(w, http.StatusBadRequest, "invalid_request", "subject est requis")
		return
	}

	session, err := a.store.CreateSession(r.Context(), req.Subject)
	if err != nil {
		a.fail(w, err)
		return
	}
	writeJSON(w, http.StatusCreated, map[string]any{
		"session": session,
		"cache":   "dsql+redis",
	})
}

func (a *API) getSession(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	session, source, err := a.store.GetSession(r.Context(), id)
	if err != nil {
		a.fail(w, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"session": session,
		"source":  source,
	})
}

// ---------------------------------------------------------------------------
// Erreurs et JSON
// ---------------------------------------------------------------------------

func (a *API) fail(w http.ResponseWriter, err error) {
	switch {
	case errors.Is(err, errNotFound), errors.Is(err, errAccountNotFound):
		writeError(w, http.StatusNotFound, "not_found", err.Error())
	case errors.Is(err, errInsufficientFunds):
		writeError(w, http.StatusConflict, "insufficient_funds", err.Error())
	case errors.Is(err, errIdempotencyConflict):
		writeError(w, http.StatusConflict, "idempotency_conflict", err.Error())
	default:
		a.logger.Error("erreur interne", "error", err)
		writeError(w, http.StatusInternalServerError, "internal_error", "erreur interne")
	}
}

func writeJSON(w http.ResponseWriter, status int, payload any) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.Header().Set("Cache-Control", "no-store")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(payload)
}

func writeError(w http.ResponseWriter, status int, code, message string) {
	writeJSON(w, status, map[string]any{
		"error": map[string]string{
			"code":    code,
			"message": message,
		},
	})
}

func decodeJSON(w http.ResponseWriter, r *http.Request, dst any) bool {
	r.Body = http.MaxBytesReader(w, r.Body, 1<<20)
	dec := json.NewDecoder(r.Body)
	dec.DisallowUnknownFields()

	if err := dec.Decode(dst); err != nil {
		message := "corps JSON invalide"
		if errors.Is(err, io.EOF) {
			message = "corps JSON requis"
		}
		writeError(w, http.StatusBadRequest, "invalid_json", message)
		return false
	}
	return true
}

// ---------------------------------------------------------------------------
// Middleware
// ---------------------------------------------------------------------------

type statusRecorder struct {
	http.ResponseWriter
	status int
	bytes  int
}

func (r *statusRecorder) WriteHeader(status int) {
	r.status = status
	r.ResponseWriter.WriteHeader(status)
}

func (r *statusRecorder) Write(p []byte) (int, error) {
	if r.status == 0 {
		r.status = http.StatusOK
	}
	n, err := r.ResponseWriter.Write(p)
	r.bytes += n
	return n, err
}

func requestLogger(logger *slog.Logger, region string, next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		start := time.Now()
		requestID := strings.TrimSpace(r.Header.Get("X-Request-Id"))
		if requestID == "" {
			requestID = newUUID()
		}

		w.Header().Set("X-Request-Id", requestID)
		w.Header().Set("X-Region", region)

		rec := &statusRecorder{ResponseWriter: w}
		next.ServeHTTP(rec, r)
		if rec.status == 0 {
			rec.status = http.StatusOK
		}

		logger.Info("requete",
			"method", r.Method,
			"path", r.URL.Path,
			"status", rec.status,
			"bytes", rec.bytes,
			"duration_ms", float64(time.Since(start).Microseconds())/1000.0,
			"request_id", requestID,
			"remote_addr", r.RemoteAddr,
			"user_agent", r.UserAgent(),
		)
	})
}

func withRecovery(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		defer func() {
			if rec := recover(); rec != nil {
				slog.Error("panic pendant la requete", "panic", rec, "path", r.URL.Path)
				writeError(w, http.StatusInternalServerError, "internal_error", "erreur interne")
			}
		}()
		next.ServeHTTP(w, r)
	})
}
