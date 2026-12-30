package main

import "testing"

func TestBridges(t *testing.T) {
	b := parseBridges("whatsapp=http://whatsapp:29318, telegram=http://telegram:29317,bad,x=")
	if len(b) != 2 || b["telegram"].Host != "telegram:29317" {
		t.Fatalf("parse: %v", b)
	}
	for p, want := range map[string]bool{"v3/whoami": true, "v3/login/start/qr": true, "v3/logout/all": true, "v3/create_dm/x": true, "v3/contacts": true, "v3/capabilities": true, "v3/create_group/group": true, "v3/backfill/x": false, "debug": false, "v3/lj/chat_action": true, "v3/lj/blocked": true, "v3/phone/outbox": true} {
		if bridgePathAllowed(p) != want {
			t.Errorf("%s: want %v", p, want)
		}
	}
}
