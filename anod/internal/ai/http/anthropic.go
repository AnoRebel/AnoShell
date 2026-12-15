package http

import "errors"

// anthropicMaxTokens: Anthropic requires max_tokens.
// ponytail: one value for every model; per-model limits if a model refuses it.
const anthropicMaxTokens = 8192

// anthropicAPI: POST {base}/v1/messages.
type anthropicAPI struct{}

func (anthropicAPI) request(model string, hist []msg, set Settings) (any, string) {
	var msgs []map[string]string
	for _, m := range merged(hist) {
		msgs = append(msgs, map[string]string{"role": m.role, "content": m.text})
	}
	body := map[string]any{"model": model, "messages": msgs, "stream": true, "max_tokens": anthropicMaxTokens}
	if set.SystemPrompt != "" {
		body["system"] = set.SystemPrompt
	}
	if set.Temperature != nil {
		body["temperature"] = min(*set.Temperature, 1) // Anthropic's range is 0–1
	}
	return body, "/v1/messages"
}

func (anthropicAPI) retryBody(int, error, any) any { return nil }

func (anthropicAPI) needsEnd() bool { return true } // message_stop

func (anthropicAPI) event(t *turn, event string, data []byte) (bool, error) {
	type usage struct {
		Input      *int `json:"input_tokens"`
		Output     *int `json:"output_tokens"`
		CacheRead  int  `json:"cache_read_input_tokens"`
		CacheWrite int  `json:"cache_creation_input_tokens"`
	}
	var v struct {
		Type    string `json:"type"`
		Message struct {
			Usage usage `json:"usage"`
		} `json:"message"`
		Delta struct {
			Type     string `json:"type"`
			Text     string `json:"text"`
			Thinking string `json:"thinking"`
		} `json:"delta"`
		Usage *usage `json:"usage"`
		Error *struct {
			Message string `json:"message"`
		} `json:"error"`
	}
	if err := decode(data, &v); err != nil {
		return false, err
	}
	if event == "" {
		event = v.Type
	}
	switch event {
	case "message_start":
		if u := v.Message.Usage; u.Input != nil {
			t.in, t.cached = intp(*u.Input+u.CacheRead+u.CacheWrite), intp(u.CacheRead)
		}
	case "content_block_delta":
		switch v.Delta.Type {
		case "text_delta":
			t.text(v.Delta.Text)
		case "thinking_delta":
			t.think(v.Delta.Thinking)
		}
	case "message_delta":
		if u := v.Usage; u != nil {
			if u.Output != nil {
				t.out = intp(*u.Output)
			}
			if u.Input != nil && *u.Input > 0 { // some servers report input only here
				t.in, t.cached = intp(*u.Input+u.CacheRead+u.CacheWrite), intp(u.CacheRead)
			}
		}
	case "message_stop":
		return true, nil
	case "error":
		msg := "the provider reported an error"
		if v.Error != nil && v.Error.Message != "" {
			msg = v.Error.Message
		}
		return false, errors.New(msg)
	}
	return false, nil
}
