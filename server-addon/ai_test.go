package main

import (
	"strings"
	"testing"
)

func TestAIPrompt(t *testing.T) {
	if p, ok := aiPrompt(aiRequest{Task: "summary", Text: "Ann: hi"}); !ok || !strings.HasSuffix(p, "Ann: hi") {
		t.Fatal("summary prompt")
	}
	if p, ok := aiPrompt(aiRequest{Task: "translate", Text: "hola", Lang: "en-US"}); !ok || !strings.Contains(p, "into en-US") {
		t.Fatal("translate prompt")
	}
	if _, ok := aiPrompt(aiRequest{Task: "rm -rf", Text: "x"}); ok {
		t.Fatal("unknown task accepted")
	}
}
