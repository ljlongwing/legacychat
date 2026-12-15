package main

import (
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func TestBridgeRelay(t *testing.T) {
	hs := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Write([]byte(`{"user_id":"@u:example.org"}`))
	}))
	defer hs.Close()
	var got *http.Request
	bridge := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		got = r
		w.Header().Set("Access-Control-Allow-Origin", "*")
		w.Write([]byte(`{"ok":true}`))
	}))
	defer bridge.Close()
	t.Setenv("BRIDGES", "tg="+bridge.URL)
	a := &app{hs: hs.URL}
	mux := http.NewServeMux()
	if !a.bridgeRoutes(mux, &authCache{ok: map[[32]byte]cachedUser{}}) {
		t.Fatal("no bridges")
	}
	req := httptest.NewRequest("POST", "/_lj/bridge/tg/v3/login/start/qr?user_id=@evil:x&login_id=1", strings.NewReader("{}"))
	req.Header.Set("Authorization", "Bearer tok")
	rec := httptest.NewRecorder()
	cors(mux).ServeHTTP(rec, req)
	body, _ := io.ReadAll(rec.Body)
	if rec.Code != 200 || got == nil {
		t.Fatalf("status %d body %s", rec.Code, body)
	}
	if v := rec.Header().Values("Access-Control-Allow-Origin"); len(v) != 1 {
		t.Fatalf("CORS origin header %v, want exactly one", v)
	}
	if got.URL.Path != "/_matrix/provision/v3/login/start/qr" || got.URL.Query().Get("user_id") != "@u:example.org" || got.URL.Query().Get("login_id") != "1" || got.Header.Get("Authorization") != "Bearer tok" {
		t.Fatalf("forwarded wrong: %s %v %v", got.URL, got.URL.Query(), got.Header)
	}
}
