package main

import (
	"encoding/json"
	"os"

	"ano/anod/internal/ipc"
	"ano/anod/internal/quote"
)

// registerQuote serves the Quote piece:
//
//	quote.next {force?} → {text, fetchedAt, cached, offline}
//
// ANOSHELL_QUOTE_URL points it at a fake server (the rig tests); it is not a setting.
func registerQuote(srv *ipc.Server) {
	q := quote.New(xdgCache())
	if u := os.Getenv("ANOSHELL_QUOTE_URL"); u != "" {
		q.URL = u
	}
	srv.HandleSlow("quote.next", func(p json.RawMessage) (any, error) {
		var req struct {
			Force bool `json:"force"`
		}
		json.Unmarshal(p, &req)
		return q.Next(req.Force), nil
	})
}
