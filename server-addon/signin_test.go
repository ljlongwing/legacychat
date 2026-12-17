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
		{"id":"ls","sources":[{"type":"local_storage","name":"k"}]}]}`), &p)
	cookies := []signinCookieVal{{"li_at", "AQ1", "www.linkedin.com"}, {"li_at", "AQ2", ".linkedin.com"}}
	none := func(string) string { return "" }
	if p.pick(cookies, map[string]string{"tok": "bad"}, none) != nil {
		t.Fatal("pattern mismatch must not count")
	}
	got := p.pick(cookies, map[string]string{"tok": "xoxc-1"}, func(string) string { return "v" })
	want := map[string]string{"li_at": "AQ2", "tok": "xoxc-1", "ls": "v"}
	if !maps.Equal(got, want) {
		t.Fatalf("got %v", got)
	}
}
