package main

import (
	"net/http"
	"net/http/httputil"
	"net/url"
	"os"
	"slices"
	"strings"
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
// (contacts, search, resolve, create_dm); the rest (backfill…) stays private. The bridge still checks the caller's
// own Matrix token and that the chat is theirs.
func bridgePathAllowed(p string) bool {
	return p == "v3/whoami" || strings.HasPrefix(p, "v3/login/") || strings.HasPrefix(p, "v3/logout/") ||
		strings.HasPrefix(p, "v3/lj/") ||
		// mautrix-phonesms: the phone pushes its texts and polls for sends.
		strings.HasPrefix(p, "v3/phone/") ||
		// New chat: find people on the network and start a DM with them.
		p == "v3/contacts" || p == "v3/search_users" ||
		strings.HasPrefix(p, "v3/resolve_identifier/") || strings.HasPrefix(p, "v3/create_dm/")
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
