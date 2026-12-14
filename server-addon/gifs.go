package main

// GET /_lj/gifs/{trending|search}: LegacyChat's GIF search via KLIPY, with
// the API key kept here (KLIPY_API_KEY) instead of in any app build.

import (
	"io"
	"net/http"
	"net/url"
	"os"
	"time"
)

var gifClient = &http.Client{Timeout: 15 * time.Second}

func (a *app) gifsHandler(cache *authCache) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		if _, ok := a.userOf(r, cache); !ok {
			http.Error(w, `{"error":"unauthorized"}`, http.StatusUnauthorized)
			return
		}
		key := os.Getenv("KLIPY_API_KEY")
		kind := r.PathValue("kind")
		if key == "" || (kind != "trending" && kind != "search") {
			http.Error(w, `{"error":"not available"}`, http.StatusNotFound)
			return
		}
		// Only the parameters the app uses, nothing else passes through.
		q := url.Values{}
		for _, p := range []string{"q", "per_page", "page"} {
			if v := r.URL.Query().Get(p); v != "" {
				q.Set(p, v)
			}
		}
		up := "https://api.klipy.com/api/v1/" + url.PathEscape(key) + "/gifs/" + kind + "?" + q.Encode()
		resp, err := gifClient.Get(up)
		if err != nil {
			log.Warn().Err(err).Msg("gifs: klipy")
			http.Error(w, `{"error":"klipy unreachable"}`, http.StatusBadGateway)
			return
		}
		defer resp.Body.Close()
		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(resp.StatusCode)
		io.Copy(w, io.LimitReader(resp.Body, 10<<20))
	}
}
