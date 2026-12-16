package main

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"
)

// A wait longer than one slice: the first call gets 504, the repeat gets the
// bridge's answer, and the bridge saw only one request.
func TestDetachedWait(t *testing.T) {
	waitSlice = 50 * time.Millisecond
	calls := 0
	release := make(chan struct{})
	up := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		calls++
		<-release
		w.Header().Set("Content-Type", "application/json")
		w.Write([]byte(`{"step":"done"}`))
	}))
	defer up.Close()
	call := func() *httptest.ResponseRecorder {
		rec := httptest.NewRecorder()
		serveDetachedWait(rec, httptest.NewRequest("POST", "/x", strings.NewReader("{}")), "k", up.URL)
		return rec
	}
	if rec := call(); rec.Code != http.StatusGatewayTimeout {
		t.Fatalf("first: %d", rec.Code)
	}
	close(release)
	time.Sleep(20 * time.Millisecond)
	rec := call()
	if rec.Code != 200 || !strings.Contains(rec.Body.String(), "done") || calls != 1 {
		t.Fatalf("second: %d %q calls=%d", rec.Code, rec.Body.String(), calls)
	}
}
