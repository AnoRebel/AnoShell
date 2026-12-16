// fake-ai: an OpenAI-compatible chat server for the AI sidebar rig (scripts/dev/test-ai.sh).
// No keys, no network beyond 127.0.0.1. GET /v1/models lists fake-1 and fake-2;
// POST /v1/chat/completions streams SSE, picked
// by the last paragraph of the last user message:
//
//	"slow"  60 words, 150 ms apart (time to press Stop mid-stream)
//	"boom"  three words, then an error chunk, then the stream ends
//	"think" reasoning_content first, then the answer
//	"long"  3000 words, 1 ms apart, paragraphs and a code block every 200 (word3000 last)
//	"disk space"  a short markdown answer, 90 ms a word (docs pictures and clips)
//	else    "<model> heard <n> messages: <last>" in a few chunks
//
// Every reply but "boom" ends with a usage chunk (no cost) and [DONE].
// Each request is logged as one JSON line {model, messages, last} to the log file.
//
// Run: fake-ai <port file> <log file>
package main

import (
	"encoding/json"
	"fmt"
	"net"
	"net/http"
	"os"
	"strings"
	"sync"
	"time"
)

type msg struct {
	Role    string `json:"role"`
	Content string `json:"content"`
}

func main() {
	if len(os.Args) != 3 {
		fmt.Fprintln(os.Stderr, "usage: fake-ai <port file> <log file>")
		os.Exit(2)
	}
	logf, err := os.OpenFile(os.Args[2], os.O_CREATE|os.O_APPEND|os.O_WRONLY, 0o600)
	if err != nil {
		panic(err)
	}
	var mu sync.Mutex
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		panic(err)
	}
	http.HandleFunc("/v1/models", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		fmt.Fprint(w, `{"object":"list","data":[{"id":"fake-1","object":"model"},{"id":"fake-2","object":"model"}]}`)
	})
	http.HandleFunc("/v1/chat/completions", func(w http.ResponseWriter, r *http.Request) {
		var req struct {
			Model    string `json:"model"`
			Messages []msg  `json:"messages"`
		}
		if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
			http.Error(w, `{"error":{"message":"bad json"}}`, 400)
			return
		}
		var last string
		n := 0
		for _, m := range req.Messages {
			if m.Role == "system" {
				continue
			}
			n++
			if m.Role == "user" {
				last = m.Content
			}
		}
		line, _ := json.Marshal(map[string]any{"model": req.Model, "messages": n, "last": last})
		mu.Lock()
		logf.Write(append(line, '\n'))
		mu.Unlock()

		fl, _ := w.(http.Flusher)
		w.Header().Set("Content-Type", "text/event-stream")
		send := func(v any) bool {
			b, _ := json.Marshal(v)
			if _, err := fmt.Fprintf(w, "data: %s\n\n", b); err != nil {
				return false
			}
			fl.Flush()
			return r.Context().Err() == nil
		}
		delta := func(field, s string) bool {
			return send(map[string]any{"choices": []any{map[string]any{"index": 0, "delta": map[string]string{field: s}}}})
		}
		pause := func(d time.Duration) bool {
			select {
			case <-time.After(d):
				return true
			case <-r.Context().Done():
				return false
			}
		}
		// The cue is the newest paragraph: after a failed or cut turn anod sends the
		// user's turns merged with a blank line.
		cue := last
		if i := strings.LastIndex(cue, "\n\n"); i >= 0 {
			cue = cue[i+2:]
		}
		var words []string
		step := 60 * time.Millisecond
		switch {
		case strings.Contains(cue, "slow"):
			for i := 1; i <= 60; i++ {
				words = append(words, fmt.Sprintf("w%d ", i))
			}
			step = 150 * time.Millisecond
		case strings.Contains(cue, "long"):
			for i := 1; i <= 3000; i++ {
				w := fmt.Sprintf("word%d ", i)
				switch {
				case i%200 == 0:
					w += "\n\n```sh\necho block " + fmt.Sprint(i) + "\n```\n\n"
				case i%40 == 0:
					w += "\n\n"
				}
				words = append(words, w)
			}
			step = time.Millisecond
		case strings.Contains(cue, "disk space"): // docs pictures: a plain answer, streamed
			for _, w := range strings.SplitAfter("Use **du** for folders and **df** for whole disks:\n\n```sh\ndu -sh ~/* | sort -h | tail\ndf -h /\n```\n\nThe last lines of the first list are the biggest folders in your home. "+
				"For a closer look, **ncdu** lets you walk the tree and delete from it.", " ") {
				words = append(words, w)
			}
			step = 90 * time.Millisecond
		case strings.Contains(cue, "boom"):
			for _, s := range []string{"Partial ", "answer ", "here "} {
				if !delta("content", s) || !pause(step) {
					return
				}
			}
			send(map[string]any{"error": map[string]any{"message": "fake overload, try later"}})
			return
		case strings.Contains(cue, "think"):
			for _, s := range []string{"Let me ", "think ", "about it."} {
				if !delta("reasoning_content", s) || !pause(step) {
					return
				}
			}
			words = []string{"Thought ", "it ", "through."}
		default:
			for _, s := range strings.Fields(fmt.Sprintf("%s heard %d messages: %s", req.Model, n, last)) {
				words = append(words, s+" ")
			}
		}
		for _, s := range words {
			if !delta("content", s) || !pause(step) {
				return
			}
		}
		send(map[string]any{"choices": []any{}, "usage": map[string]any{"prompt_tokens": 10 * n, "completion_tokens": len(words),
			"prompt_tokens_details": map[string]int{"cached_tokens": 2}}})
		fmt.Fprint(w, "data: [DONE]\n\n")
		fl.Flush()
	})
	if err := os.WriteFile(os.Args[1], []byte(fmt.Sprint(ln.Addr().(*net.TCPAddr).Port)), 0o600); err != nil {
		panic(err)
	}
	http.Serve(ln, nil)
}
