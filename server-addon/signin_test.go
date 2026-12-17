package main

import (
	"encoding/json"
	"maps"
	"testing"
)

func TestSigninPick(t *testing.T) {
	var p signinParams
	_ = json.Unmarshal([]byte(`{"fields":[
		{"id":"li_at","required":true,"sources":[{"type":"cookie","name":"li_at","cookie_domain":".linkedin.com"}]},
		{"id":"tok","required":true,"pattern":"^xox","sources":[{"type":"special","name":"x"}]},
		{"id":"ls","sources":[{"type":"local_storage","name":"k"}]},
		{"id":"ck","required":true,"pattern":"JSESSIONID=","sources":[{"type":"request_header","name":"Cookie","request_url_regex":"https://www.linkedin.com"}]}]}`), &p)
	cookies := []signinCookieVal{{"li_at", "AQ1", "www.linkedin.com"}, {"li_at", "AQ2", ".linkedin.com"}}
	none := func(string) string { return "" }
	hdr := func(name, re string) []string {
		if name != "Cookie" || re != "https://www.linkedin.com" {
			return nil
		}
		return []string{"lang=en", "JSESSIONID=\"ajax:1\"; li_at=x"} // newest first; first lacks the pattern
	}
	if p.pick(cookies, map[string]string{"tok": "bad"}, hdr, none) != nil {
		t.Fatal("pattern mismatch must not count")
	}
	got := p.pick(cookies, map[string]string{"tok": "xoxc-1"}, hdr, func(string) string { return "v" })
	want := map[string]string{"li_at": "AQ2", "tok": "xoxc-1", "ls": "v", "ck": `JSESSIONID="ajax:1"; li_at=x`}
	if !maps.Equal(got, want) {
		t.Fatalf("got %v", got)
	}
}
