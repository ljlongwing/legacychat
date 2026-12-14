package main

// Private ("blind") search index. LegacyChat devices read their own decrypted
// messages, split the text into words and word pieces, and turn each piece into
// a token with a keyed hash (HMAC) whose key only the user's devices have. The
// server stores tokens and message IDs only: it can match a search's tokens to
// messages but cannot tell which words they stand for. Every user's rows are
// separate, and the same word gives different tokens for different users.
//
// Endpoints (JSON, caller's own Matrix access token):
//   GET  /_lj/bindex/status    key fingerprint, entry count, per-room backfill progress
//   POST /_lj/bindex/reset     {key_fp}  start over (new key): drops this user's index
//   POST /_lj/bindex/add       {key_fp, items:[{room_id,event_id,ts,tokens:[b64url 8 bytes]}]}
//   POST /_lj/bindex/remove    {event_ids:[...]}
//   POST /_lj/bindex/progress  {room_id, token, done}  history backfill position (shared by devices)
//   POST /_lj/bindex/search    {key_fp, tokens:[...], room_id?, before_ts?, limit?}
//                              -> {results:[{room_id,event_id,ts}]}, newest first, all tokens matched

import (
	"context"
	"database/sql"
	"encoding/base64"
	"encoding/binary"
	"encoding/json"
	"errors"
	"net/http"

	"github.com/lib/pq"
	"maunium.net/go/mautrix/id"
)

const bindexSchema = `
CREATE TABLE IF NOT EXISTS bi_users (
	user_id TEXT PRIMARY KEY,
	key_fp  TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS bi_entries (
	id       BIGSERIAL PRIMARY KEY,
	user_id  TEXT NOT NULL,
	room_id  TEXT NOT NULL,
	event_id TEXT NOT NULL,
	ts       BIGINT NOT NULL,
	UNIQUE (user_id, event_id)
);
CREATE INDEX IF NOT EXISTS bi_entries_user_ts ON bi_entries (user_id, ts DESC);
CREATE TABLE IF NOT EXISTS bi_tokens (
	token    BIGINT NOT NULL,
	entry_id BIGINT NOT NULL REFERENCES bi_entries(id) ON DELETE CASCADE,
	PRIMARY KEY (token, entry_id)
);
CREATE INDEX IF NOT EXISTS bi_tokens_entry ON bi_tokens (entry_id);
CREATE TABLE IF NOT EXISTS bi_progress (
	user_id TEXT NOT NULL,
	room_id TEXT NOT NULL,
	token   TEXT NOT NULL DEFAULT '',
	done    BOOLEAN NOT NULL DEFAULT false,
	PRIMARY KEY (user_id, room_id)
);`

const (
	maxBody         = 8 << 20
	maxItems        = 500
	maxItemTokens   = 4000
	maxSearchTokens = 300
)

var errBadToken = errors.New("bad token")

// decodeTokens: each token is 8 bytes, base64url without padding.
func decodeTokens(in []string) ([]int64, error) {
	seen := map[int64]bool{}
	out := make([]int64, 0, len(in))
	for _, s := range in {
		b, err := base64.RawURLEncoding.DecodeString(s)
		if err != nil || len(b) != 8 {
			return nil, errBadToken
		}
		t := int64(binary.BigEndian.Uint64(b))
		if !seen[t] {
			seen[t] = true
			out = append(out, t)
		}
	}
	return out, nil
}

func jsonOut(w http.ResponseWriter, v any) {
	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(v)
}

func jsonErr(w http.ResponseWriter, code int, msg string) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(code)
	json.NewEncoder(w).Encode(map[string]string{"error": msg})
}

// bindexRoute wraps a handler with auth and (for POST) a size-limited JSON body.
func (a *app) bindexRoute(cache *authCache, body any, h func(ctx context.Context, w http.ResponseWriter, user id.UserID)) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		user, ok := a.userOf(r, cache)
		if !ok {
			jsonErr(w, http.StatusUnauthorized, "unauthorized")
			return
		}
		if body != nil {
			if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, maxBody)).Decode(body); err != nil {
				jsonErr(w, http.StatusBadRequest, "bad request")
				return
			}
		}
		h(r.Context(), w, user)
	}
}

// keyMatches: the client's key fingerprint must match the index's, so a device
// with a different key never mixes tokens into it.
func (a *app) keyMatches(ctx context.Context, w http.ResponseWriter, user id.UserID, fp string) bool {
	var stored string
	err := a.db.QueryRow(ctx, `SELECT key_fp FROM bi_users WHERE user_id=$1`, user).Scan(&stored)
	if errors.Is(err, sql.ErrNoRows) || (err == nil && stored != fp) {
		jsonErr(w, http.StatusConflict, "key mismatch: reset first")
		return false
	}
	if err != nil {
		jsonErr(w, http.StatusInternalServerError, "db")
		return false
	}
	return true
}

func (a *app) bindexRoutes(mux *http.ServeMux, cache *authCache) {
	mux.HandleFunc("GET /_lj/bindex/status", a.bindexRoute(cache, nil, func(ctx context.Context, w http.ResponseWriter, user id.UserID) {
		var fp string
		var entries int64
		a.db.QueryRow(ctx, `SELECT key_fp FROM bi_users WHERE user_id=$1`, user).Scan(&fp)
		a.db.QueryRow(ctx, `SELECT count(*) FROM bi_entries WHERE user_id=$1`, user).Scan(&entries)
		progress := map[string]any{}
		rows, err := a.db.Query(ctx, `SELECT room_id, token, done FROM bi_progress WHERE user_id=$1`, user)
		if err == nil {
			defer rows.Close()
			for rows.Next() {
				var room, tok string
				var done bool
				if rows.Scan(&room, &tok, &done) == nil {
					progress[room] = map[string]any{"token": tok, "done": done}
				}
			}
		}
		jsonOut(w, map[string]any{"key_fp": fp, "entries": entries, "progress": progress})
	}))

	mux.HandleFunc("POST /_lj/bindex/reset", func(w http.ResponseWriter, r *http.Request) {
		var reset struct {
			KeyFP string `json:"key_fp"`
		}
		a.bindexRoute(cache, &reset, func(ctx context.Context, w http.ResponseWriter, user id.UserID) {
			if reset.KeyFP == "" {
				jsonErr(w, http.StatusBadRequest, "key_fp required")
				return
			}
			err := a.db.DoTxn(ctx, nil, func(ctx context.Context) error {
				if _, err := a.db.Exec(ctx, `DELETE FROM bi_entries WHERE user_id=$1`, user); err != nil {
					return err
				}
				if _, err := a.db.Exec(ctx, `DELETE FROM bi_progress WHERE user_id=$1`, user); err != nil {
					return err
				}
				_, err := a.db.Exec(ctx, `INSERT INTO bi_users (user_id, key_fp) VALUES ($1,$2)
					ON CONFLICT (user_id) DO UPDATE SET key_fp=excluded.key_fp`, user, reset.KeyFP)
				return err
			})
			if err != nil {
				log.Warn().Err(err).Msg("bindex reset")
				jsonErr(w, http.StatusInternalServerError, "db")
				return
			}
			jsonOut(w, map[string]any{})
		})(w, r)
	})

	mux.HandleFunc("POST /_lj/bindex/add", func(w http.ResponseWriter, r *http.Request) {
		var req struct {
			KeyFP string `json:"key_fp"`
			Items []struct {
				RoomID  string   `json:"room_id"`
				EventID string   `json:"event_id"`
				TS      int64    `json:"ts"`
				Tokens  []string `json:"tokens"`
			} `json:"items"`
		}
		a.bindexRoute(cache, &req, func(ctx context.Context, w http.ResponseWriter, user id.UserID) {
			if len(req.Items) > maxItems {
				jsonErr(w, http.StatusBadRequest, "too many items")
				return
			}
			if !a.keyMatches(ctx, w, user, req.KeyFP) {
				return
			}
			err := a.db.DoTxn(ctx, nil, func(ctx context.Context) error {
				for _, it := range req.Items {
					if it.RoomID == "" || it.EventID == "" || len(it.Tokens) > maxItemTokens {
						return errBadToken
					}
					toks, err := decodeTokens(it.Tokens)
					if err != nil {
						return err
					}
					var entry int64
					if err = a.db.QueryRow(ctx, `INSERT INTO bi_entries (user_id, room_id, event_id, ts) VALUES ($1,$2,$3,$4)
						ON CONFLICT (user_id, event_id) DO UPDATE SET room_id=excluded.room_id, ts=excluded.ts
						RETURNING id`, user, it.RoomID, it.EventID, it.TS).Scan(&entry); err != nil {
						return err
					}
					// An edit replaces the message's tokens.
					if _, err = a.db.Exec(ctx, `DELETE FROM bi_tokens WHERE entry_id=$1`, entry); err != nil {
						return err
					}
					if _, err = a.db.Exec(ctx, `INSERT INTO bi_tokens (token, entry_id)
						SELECT unnest($1::bigint[]), $2 ON CONFLICT DO NOTHING`, pq.Array(toks), entry); err != nil {
						return err
					}
				}
				return nil
			})
			if errors.Is(err, errBadToken) {
				jsonErr(w, http.StatusBadRequest, "bad item")
				return
			}
			if err != nil {
				log.Warn().Err(err).Msg("bindex add")
				jsonErr(w, http.StatusInternalServerError, "db")
				return
			}
			jsonOut(w, map[string]any{"added": len(req.Items)})
		})(w, r)
	})

	mux.HandleFunc("POST /_lj/bindex/remove", func(w http.ResponseWriter, r *http.Request) {
		var req struct {
			EventIDs []string `json:"event_ids"`
		}
		a.bindexRoute(cache, &req, func(ctx context.Context, w http.ResponseWriter, user id.UserID) {
			if len(req.EventIDs) > maxItems {
				jsonErr(w, http.StatusBadRequest, "too many")
				return
			}
			if _, err := a.db.Exec(ctx, `DELETE FROM bi_entries WHERE user_id=$1 AND event_id = ANY($2)`,
				user, pq.Array(req.EventIDs)); err != nil {
				jsonErr(w, http.StatusInternalServerError, "db")
				return
			}
			jsonOut(w, map[string]any{})
		})(w, r)
	})

	mux.HandleFunc("POST /_lj/bindex/progress", func(w http.ResponseWriter, r *http.Request) {
		var req struct {
			RoomID string `json:"room_id"`
			Token  string `json:"token"`
			Done   bool   `json:"done"`
		}
		a.bindexRoute(cache, &req, func(ctx context.Context, w http.ResponseWriter, user id.UserID) {
			if req.RoomID == "" {
				jsonErr(w, http.StatusBadRequest, "room_id required")
				return
			}
			if _, err := a.db.Exec(ctx, `INSERT INTO bi_progress (user_id, room_id, token, done) VALUES ($1,$2,$3,$4)
				ON CONFLICT (user_id, room_id) DO UPDATE SET token=excluded.token, done=excluded.done`,
				user, req.RoomID, req.Token, req.Done); err != nil {
				jsonErr(w, http.StatusInternalServerError, "db")
				return
			}
			jsonOut(w, map[string]any{})
		})(w, r)
	})

	mux.HandleFunc("POST /_lj/bindex/search", func(w http.ResponseWriter, r *http.Request) {
		var req struct {
			KeyFP    string   `json:"key_fp"`
			Tokens   []string `json:"tokens"`
			RoomID   string   `json:"room_id"`
			BeforeTS int64    `json:"before_ts"`
			Limit    int      `json:"limit"`
		}
		a.bindexRoute(cache, &req, func(ctx context.Context, w http.ResponseWriter, user id.UserID) {
			toks, err := decodeTokens(req.Tokens)
			if err != nil || len(toks) == 0 || len(toks) > maxSearchTokens {
				jsonErr(w, http.StatusBadRequest, "bad tokens")
				return
			}
			if !a.keyMatches(ctx, w, user, req.KeyFP) {
				return
			}
			if req.Limit <= 0 || req.Limit > 200 {
				req.Limit = 50
			}
			before := req.BeforeTS
			if before <= 0 {
				before = 1 << 62
			}
			rows, err := a.db.Query(ctx, `
				SELECT e.room_id, e.event_id, e.ts FROM bi_entries e
				JOIN (SELECT entry_id FROM bi_tokens WHERE token = ANY($2)
				      GROUP BY entry_id HAVING count(*) = $3) m ON m.entry_id = e.id
				WHERE e.user_id = $1 AND e.ts < $4 AND ($5 = '' OR e.room_id = $5)
				ORDER BY e.ts DESC LIMIT $6`,
				user, pq.Array(toks), len(toks), before, req.RoomID, req.Limit)
			if err != nil {
				log.Warn().Err(err).Msg("bindex search")
				jsonErr(w, http.StatusInternalServerError, "db")
				return
			}
			defer rows.Close()
			type res struct {
				RoomID  string `json:"room_id"`
				EventID string `json:"event_id"`
				TS      int64  `json:"ts"`
			}
			out := []res{}
			for rows.Next() {
				var x res
				if rows.Scan(&x.RoomID, &x.EventID, &x.TS) == nil {
					out = append(out, x)
				}
			}
			jsonOut(w, map[string]any{"results": out})
		})(w, r)
	})
}
