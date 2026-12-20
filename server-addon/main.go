// LegacyChat server add-on: optional extras a homeserver can offer LegacyChat
// users. LegacyChat asks GET /_lj/status what is available and hides the rest.
//
//	private search  /_lj/bindex/*     always (needs Postgres), see bindex.go
//	transcribe      /_lj/transcribe   if WHISPER_ADDR is set, see transcribe.go
//	GIF search      /_lj/gifs/*       if KLIPY_API_KEY is set, see gifs.go
//	networks        /_lj/bridge(s)/*  if BRIDGES is set, see bridges.go
//	sign-in browser /_lj/signin/*     if SIGNIN_VIEW and SIGNIN_CDP are set, see signin.go
//
// Every request carries the user's own Matrix access token, checked with the
// homeserver; any user of the homeserver may use the add-on. Put it behind
// the same reverse proxy as the homeserver, routing /_lj/ to this service.
//
// Environment:
//
//	HOMESERVER_URL  homeserver's client API as this service reaches it, e.g. http://synapse:8008
//	DATABASE_URL    postgres://user:pass@host/db?sslmode=disable
//	LISTEN          optional, default :8089
//	WHISPER_ADDR    optional, host:port of a Wyoming faster-whisper server
//	KLIPY_API_KEY   optional, KLIPY API key for GIF search
//	BRIDGES         optional, name=url of each mautrix bridge, comma-separated
package main

import (
	"context"
	"crypto/sha256"
	"errors"
	"net/http"
	"os"
	"os/signal"
	"strings"
	"sync"
	"syscall"
	"time"

	_ "github.com/lib/pq"
	"github.com/rs/zerolog"
	"go.mau.fi/util/dbutil"
	"maunium.net/go/mautrix"
	"maunium.net/go/mautrix/id"
)

// Info level: debug logs would include request details.
var log = zerolog.New(zerolog.ConsoleWriter{Out: os.Stderr, TimeFormat: time.DateTime, NoColor: true}).
	Level(zerolog.InfoLevel).With().Timestamp().Logger()

func env(k string) string {
	v := os.Getenv(k)
	if v == "" {
		log.Fatal().Str("var", k).Msg("missing environment variable")
	}
	return v
}

type app struct {
	db *dbutil.Database
	hs string
}

type authCache struct {
	sync.Mutex
	ok map[[32]byte]cachedUser
}

type cachedUser struct {
	user  id.UserID
	until time.Time
}

// userOf: the Matrix user whose access token the caller sent (checked with
// the homeserver, cached 10 minutes; only a hash of the token is kept).
func (a *app) userOf(r *http.Request, c *authCache) (id.UserID, bool) {
	tok := strings.TrimPrefix(r.Header.Get("Authorization"), "Bearer ")
	if tok == "" || tok == r.Header.Get("Authorization") {
		return "", false
	}
	h := sha256.Sum256([]byte(tok))
	c.Lock()
	hit, ok := c.ok[h]
	c.Unlock()
	if ok && time.Now().Before(hit.until) {
		return hit.user, true
	}
	cli, err := mautrix.NewClient(a.hs, "", tok)
	if err != nil {
		return "", false
	}
	who, err := cli.Whoami(r.Context())
	if err != nil || who.UserID == "" {
		return "", false
	}
	c.Lock()
	c.ok[h] = cachedUser{user: who.UserID, until: time.Now().Add(10 * time.Minute)}
	c.Unlock()
	return who.UserID, true
}

// cors lets LegacyChat's web version (another origin) call the add-on, as
// homeservers do: auth is the Authorization header, never cookies.
func cors(h http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Access-Control-Allow-Origin", "*")
		w.Header().Set("Access-Control-Allow-Headers", "Authorization, Content-Type")
		w.Header().Set("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
		if r.Method == http.MethodOptions {
			w.WriteHeader(http.StatusNoContent)
			return
		}
		h.ServeHTTP(w, r)
	})
}

func main() {
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	db, err := dbutil.NewWithDialect(env("DATABASE_URL"), "postgres")
	if err != nil {
		log.Fatal().Err(err).Msg("db")
	}
	if _, err = db.Exec(ctx, bindexSchema); err != nil {
		log.Fatal().Err(err).Msg("schema")
	}
	a := &app{db: db, hs: env("HOMESERVER_URL")}

	cache := &authCache{ok: map[[32]byte]cachedUser{}}
	mux := http.NewServeMux()
	a.bindexRoutes(mux, cache)
	hasBridges := a.bridgeRoutes(mux, cache)
	hasSignin := a.signinRoutes(mux, cache)
	mux.HandleFunc("GET /_lj/status", func(w http.ResponseWriter, r *http.Request) {
		if _, ok := a.userOf(r, cache); !ok {
			jsonErr(w, http.StatusUnauthorized, "unauthorized")
			return
		}
		features := []string{"bindex"}
		if os.Getenv("WHISPER_ADDR") != "" {
			features = append(features, "transcribe")
		}
		if os.Getenv("KLIPY_API_KEY") != "" {
			features = append(features, "gifs")
		}
		if hasBridges {
			features = append(features, "bridges")
		}
		if hasSignin {
			features = append(features, "signin")
		}
		if os.Getenv("OLLAMA_URL") != "" {
			features = append(features, "ai")
		}
		jsonOut(w, map[string]any{"features": features})
	})
	mux.HandleFunc("GET /_lj/gifs/{kind}", a.gifsHandler(cache))
	mux.HandleFunc("POST /_lj/transcribe", a.transcribeHandler(cache))
	mux.HandleFunc("POST /_lj/ai", a.aiHandler(cache))

	addr := os.Getenv("LISTEN")
	if addr == "" {
		addr = ":8089"
	}
	srv := &http.Server{Addr: addr, Handler: cors(mux), ReadHeaderTimeout: 10 * time.Second}
	go func() { <-ctx.Done(); srv.Close() }()
	log.Info().Str("addr", addr).Msg("LegacyChat add-on listening")
	if err := srv.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
		log.Fatal().Err(err).Msg("http")
	}
}
