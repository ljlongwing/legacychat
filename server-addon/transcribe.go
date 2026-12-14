package main

// POST /_lj/transcribe: LegacyChat sends a voice message's audio (already
// decrypted), gets back {"text": ...}. ffmpeg makes 16 kHz mono PCM, a
// Wyoming faster-whisper server (WHISPER_ADDR) transcribes it. Note: the
// server operator can hear these voice messages; LegacyChat says so.

import (
	"bufio"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net"
	"net/http"
	"os"
	"os/exec"
	"time"
)

func (a *app) transcribeHandler(cache *authCache) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		if _, ok := a.userOf(r, cache); !ok {
			http.Error(w, `{"error":"unauthorized"}`, http.StatusUnauthorized)
			return
		}
		if os.Getenv("WHISPER_ADDR") == "" {
			http.Error(w, `{"error":"not available"}`, http.StatusNotFound)
			return
		}
		ctx, cancel := context.WithTimeout(r.Context(), 3*time.Minute)
		defer cancel()
		pcm, err := toPCM(ctx, http.MaxBytesReader(w, r.Body, 25<<20))
		if err != nil {
			log.Warn().Err(err).Msg("transcribe: decode")
			http.Error(w, `{"error":"could not decode audio"}`, http.StatusBadRequest)
			return
		}
		text, err := wyomingTranscribe(ctx, os.Getenv("WHISPER_ADDR"), pcm)
		if err != nil {
			log.Warn().Err(err).Msg("transcribe: whisper")
			http.Error(w, `{"error":"transcription failed"}`, http.StatusBadGateway)
			return
		}
		w.Header().Set("Content-Type", "application/json")
		json.NewEncoder(w).Encode(map[string]string{"text": text})
	}
}

// toPCM: via a temp file, because m4a/mp4 can't be demuxed from a pipe.
func toPCM(ctx context.Context, body io.Reader) ([]byte, error) {
	f, err := os.CreateTemp("", "voice-*")
	if err != nil {
		return nil, err
	}
	defer os.Remove(f.Name())
	_, err = io.Copy(f, body)
	f.Close()
	if err != nil {
		return nil, err
	}
	// -t 600: a voice note, not an audiobook.
	out, err := exec.CommandContext(ctx, "ffmpeg", "-hide_banner", "-loglevel", "error",
		"-i", f.Name(), "-t", "600", "-f", "s16le", "-ac", "1", "-ar", "16000", "pipe:1").Output()
	if err == nil && len(out) == 0 {
		err = fmt.Errorf("no audio")
	}
	return out, err
}

type wyEvent struct {
	Type          string         `json:"type"`
	Data          map[string]any `json:"data,omitempty"`
	DataLength    int            `json:"data_length,omitempty"`
	PayloadLength int            `json:"payload_length,omitempty"`
}

func wyomingTranscribe(ctx context.Context, addr string, pcm []byte) (string, error) {
	conn, err := (&net.Dialer{}).DialContext(ctx, "tcp", addr)
	if err != nil {
		return "", err
	}
	defer conn.Close()
	if dl, ok := ctx.Deadline(); ok {
		conn.SetDeadline(dl)
	}
	bw := bufio.NewWriter(conn)
	send := func(typ string, data map[string]any, payload []byte) error {
		line, _ := json.Marshal(wyEvent{Type: typ, Data: data, PayloadLength: len(payload)})
		bw.Write(append(line, '\n'))
		_, err := bw.Write(payload)
		return err
	}
	format := map[string]any{"rate": 16000, "width": 2, "channels": 1}
	send("transcribe", map[string]any{"language": "en"}, nil)
	send("audio-start", format, nil)
	for i := 0; i < len(pcm); i += 32000 {
		send("audio-chunk", format, pcm[i:min(i+32000, len(pcm))])
	}
	send("audio-stop", map[string]any{}, nil)
	if err := bw.Flush(); err != nil {
		return "", err
	}
	br := bufio.NewReader(conn)
	for {
		line, err := br.ReadBytes('\n')
		if err != nil {
			return "", err
		}
		var ev wyEvent
		if err := json.Unmarshal(line, &ev); err != nil {
			return "", err
		}
		if ev.DataLength > 0 { // newer servers send data after the header line
			buf := make([]byte, ev.DataLength)
			if _, err := io.ReadFull(br, buf); err != nil {
				return "", err
			}
			json.Unmarshal(buf, &ev.Data)
		}
		if ev.PayloadLength > 0 {
			io.CopyN(io.Discard, br, int64(ev.PayloadLength))
		}
		if ev.Type == "transcript" {
			text, _ := ev.Data["text"].(string)
			return text, nil
		}
	}
}
