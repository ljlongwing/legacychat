package main

import (
	"bytes"
	"context"
	"io"
	"net/http"
	"net/http/httputil"
	"net/url"
	"os"
	"slices"
	"strings"
	"sync"
	"time"
)

// Connect a network: LegacyChat's "Networks" screen drives the mautrix
// bridges' provisioning API (login flows, QR/code/cookie steps, logout).
//
//	GET  /_lj/bridges                  the bridges this server offers
//	ANY  /_lj/bridge/{name}/{path...}  → that bridge's /_matrix/provision/{path}
//
// BRIDGES lists them as name=url pairs, e.g.
// "whatsapp=http://whatsapp:29318,telegram=http://telegram:29317".
// The caller's own Matrix token is passed through: each bridge checks it
// (provisioning.allow_matrix_auth: true) and its own login permissions.
func parseBridges(s string) map[string]*url.URL {
	out := map[string]*url.URL{}
	for _, pair := range strings.Split(s, ",") {
		name, raw, ok := strings.Cut(strings.TrimSpace(pair), "=")
		if u, err := url.Parse(raw); ok && err == nil && u.Host != "" {
			out[name] = u
		}
	}
	return out
}

// Only the login-related calls, the LJ gmessages fork's v3/lj/ chat actions
// (mute, mark unread, resend, blocked list) and the new-chat lookups
// (contacts, search, resolve, create_dm, create_group); the rest (backfill…) stays private. The bridge still checks the caller's
// own Matrix token and that the chat is theirs.
func bridgePathAllowed(p string) bool {
	return p == "v3/whoami" || strings.HasPrefix(p, "v3/login/") || strings.HasPrefix(p, "v3/logout/") ||
		strings.HasPrefix(p, "v3/lj/") ||
		// mautrix-phonesms: the phone pushes its texts and polls for sends.
		strings.HasPrefix(p, "v3/phone/") ||
		// New chat: find people on the network and start a DM with them.
		p == "v3/contacts" || p == "v3/search_users" ||
		strings.HasPrefix(p, "v3/resolve_identifier/") || strings.HasPrefix(p, "v3/create_dm/") ||
		// New group chat: which kinds of group the network has, and making one.
		p == "v3/capabilities" || strings.HasPrefix(p, "v3/create_group/")
}

func (a *app) bridgeRoutes(mux *http.ServeMux, c *authCache) bool {
	bridges := parseBridges(os.Getenv("BRIDGES"))
	if len(bridges) == 0 {
		return false
	}
	names := make([]string, 0, len(bridges))
	for n := range bridges {
		names = append(names, n)
	}
	slices.Sort(names)
	mux.HandleFunc("GET /_lj/bridges", func(w http.ResponseWriter, r *http.Request) {
		if _, ok := a.userOf(r, c); !ok {
			jsonErr(w, http.StatusUnauthorized, "unauthorized")
			return
		}
		jsonOut(w, map[string]any{"bridges": names})
	})
	mux.HandleFunc("/_lj/bridge/{name}/{path...}", func(w http.ResponseWriter, r *http.Request) {
		user, ok := a.userOf(r, c)
		if !ok {
			jsonErr(w, http.StatusUnauthorized, "unauthorized")
			return
		}
		target, ok := bridges[r.PathValue("name")]
		path := r.PathValue("path")
		if !ok || !bridgePathAllowed(path) || strings.Contains(path, "..") {
			jsonErr(w, http.StatusNotFound, "not found")
			return
		}
		q := r.URL.Query()
		q.Set("user_id", string(user))
		if strings.HasSuffix(path, "/display_and_wait") {
			u := *target
			u.Path = "/_matrix/provision/" + path
			u.RawQuery = q.Encode()
			serveDetachedWait(w, r, string(user)+"|"+r.PathValue("name")+"|"+path+"?"+r.URL.RawQuery, u.String())
			return
		}
		proxy := &httputil.ReverseProxy{Rewrite: func(pr *httputil.ProxyRequest) {
			u := *target // not JoinPath: it drops the leading "/" when target has no path
			u.Path = "/_matrix/provision/" + path
			u.RawQuery = q.Encode()
			pr.Out.URL = &u
			pr.Out.Host = target.Host
		}, ModifyResponse: func(resp *http.Response) error {
			// The bridge sends its own CORS headers; two copies make browsers refuse.
			for k := range resp.Header {
				if strings.HasPrefix(k, "Access-Control-") {
					resp.Header.Del(k)
				}
			}
			return nil
		}}
		proxy.ServeHTTP(w, r)
	})
	return true
}

// Login steps that wait for the person (enter a code in WhatsApp, scan a QR)
// can take minutes, but Cloudflare cuts requests at 100 s, and a cut request
// cancels the bridge's login. So the add-on makes the wait itself, detached
// from the caller: after waitSlice it answers 504 (the app asks again), and
// the repeat attaches to the same wait.
var (
	waitSlice = 80 * time.Second
	waits     sync.Map // key → *detachedWait
)

type detachedWait struct {
	done   chan struct{}
	status int
	ctype  string
	body   []byte
}

func serveDetachedWait(w http.ResponseWriter, r *http.Request, key, upstream string) {
	body, _ := io.ReadAll(io.LimitReader(r.Body, 1<<20))
	fresh := &detachedWait{done: make(chan struct{})}
	v, loaded := waits.LoadOrStore(key, fresh)
	dw := v.(*detachedWait)
	if !loaded {
		auth, ctype := r.Header.Get("Authorization"), r.Header.Get("Content-Type")
		go func() {
			defer close(dw.done)
			// Forgotten if nobody asks again (app closed).
			defer time.AfterFunc(5*time.Minute, func() { waits.CompareAndDelete(key, dw) })
			ctx, cancel := context.WithTimeout(context.Background(), 15*time.Minute)
			defer cancel()
			req, err := http.NewRequestWithContext(ctx, r.Method, upstream, bytes.NewReader(body))
			if err != nil {
				dw.status, dw.body = http.StatusBadGateway, []byte(`{"errcode":"M_UNKNOWN","error":"bad request"}`)
				return
			}
			req.Header.Set("Authorization", auth)
			if ctype != "" {
				req.Header.Set("Content-Type", ctype)
			}
			resp, err := http.DefaultClient.Do(req)
			if err != nil {
				dw.status, dw.body = http.StatusBadGateway, []byte(`{"errcode":"M_UNKNOWN","error":"bridge unreachable"}`)
				return
			}
			defer resp.Body.Close()
			dw.body, _ = io.ReadAll(io.LimitReader(resp.Body, 4<<20))
			dw.status, dw.ctype = resp.StatusCode, resp.Header.Get("Content-Type")
		}()
	}
	select {
	case <-dw.done:
		waits.CompareAndDelete(key, dw)
		if dw.ctype != "" {
			w.Header().Set("Content-Type", dw.ctype)
		}
		w.WriteHeader(dw.status)
		w.Write(dw.body)
	case <-time.After(waitSlice):
		jsonErr(w, http.StatusGatewayTimeout, "still waiting")
	case <-r.Context().Done():
	}
}
