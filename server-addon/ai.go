package main

// POST /_lj/ai: "catch me up" summaries with suggested replies, and message
// translation, from an Ollama server (OLLAMA_URL, OLLAMA_MODEL). LegacyChat
// sends the decrypted text; the server operator's Ollama sees it, and
// LegacyChat says so. Nothing is stored.

import (
	"bytes"
	"context"
	"encoding/json"
	"net/http"
	"os"
	"strings"
	"time"
)

type aiRequest struct {
	Task string `json:"task"` // "summary" | "translate"
	Text string `json:"text"`
	Lang string `json:"lang"` // translate target, e.g. "English"
}

func aiPrompt(req aiRequest) (string, bool) {
	switch req.Task {
	case "summary":
		return "Below is a chat, oldest first, as 'Name: message' lines; 'Me' is the user. " +
			"Catch the user up: a short summary (at most 4 sentences, plain text) of what was said " +
			"and anything the user is asked to do. Then up to 3 short replies the user could send next, " +
			"in the chat's language and tone. Answer as JSON: " +
			`{"summary": "...", "replies": ["...", "..."]}` + "\n\nChat:\n" + req.Text, true
	case "translate":
		lang := req.Lang
		if lang == "" {
			lang = "English"
		}
		return "Translate this message into " + lang + ". Keep names, links and emoji. " +
			`Answer as JSON: {"text": "..."}` + "\n\nMessage:\n" + req.Text, true
	}
	return "", false
}

func (a *app) aiHandler(cache *authCache) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		if _, ok := a.userOf(r, cache); !ok {
			jsonErr(w, http.StatusUnauthorized, "unauthorized")
			return
		}
		base := os.Getenv("OLLAMA_URL")
		if base == "" {
			jsonErr(w, http.StatusNotFound, "not available")
			return
		}
		var req aiRequest
		if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, 256<<10)).Decode(&req); err != nil {
			jsonErr(w, http.StatusBadRequest, "bad request")
			return
		}
		prompt, ok := aiPrompt(req)
		if !ok || strings.TrimSpace(req.Text) == "" {
			jsonErr(w, http.StatusBadRequest, "bad request")
			return
		}
		model := os.Getenv("OLLAMA_MODEL")
		if model == "" {
			model = "qwen3.5:9b"
		}
		body, _ := json.Marshal(map[string]any{
			"model":    model,
			"messages": []map[string]string{{"role": "user", "content": prompt}},
			"format":   "json",
			"stream":   false,
			"think":    false,
			"options":  map[string]any{"temperature": 0.3},
		})
		ctx, cancel := context.WithTimeout(r.Context(), 2*time.Minute)
		defer cancel()
		oreq, _ := http.NewRequestWithContext(ctx, http.MethodPost,
			strings.TrimRight(base, "/")+"/api/chat", bytes.NewReader(body))
		oreq.Header.Set("Content-Type", "application/json")
		resp, err := http.DefaultClient.Do(oreq)
		if err != nil {
			log.Warn().Err(err).Msg("ai: ollama")
			jsonErr(w, http.StatusBadGateway, "the AI server is not reachable")
			return
		}
		defer resp.Body.Close()
		var out struct {
			Message struct {
				Content string `json:"content"`
			} `json:"message"`
		}
		if resp.StatusCode != http.StatusOK || json.NewDecoder(resp.Body).Decode(&out) != nil ||
			!json.Valid([]byte(out.Message.Content)) {
			log.Warn().Int("status", resp.StatusCode).Msg("ai: bad answer")
			jsonErr(w, http.StatusBadGateway, "the AI server gave no answer")
			return
		}
		w.Header().Set("Content-Type", "application/json")
		w.Write([]byte(out.Message.Content))
	}
}
