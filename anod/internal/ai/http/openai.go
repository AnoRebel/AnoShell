package http

import (
	"errors"
	"maps"
	"strings"
)

// merged joins consecutive turns of the same role (a reply that failed
// leaves two user turns in a row; Anthropic and Gemini want them alternating).
func merged(hist []msg) []msg {
	var out []msg
	for _, m := range hist {
		if n := len(out); n > 0 && out[n-1].role == m.role {
			out[n-1].text += "\n\n" + m.text
			continue
		}
		out = append(out, m)
	}
	return out
}

// openaiAPI: POST {base}/chat/completions (OpenAI and every compatible server).
type openaiAPI struct{}

func (openaiAPI) request(model string, hist []msg, set Settings) (any, string) {
	var msgs []map[string]string
	if set.SystemPrompt != "" {
		msgs = append(msgs, map[string]string{"role": "system", "content": set.SystemPrompt})
	}
	for _, m := range merged(hist) {
		msgs = append(msgs, map[string]string{"role": m.role, "content": m.text})
	}
	body := map[string]any{"model": model, "messages": msgs, "stream": true,
		"stream_options": map[string]bool{"include_usage": true}}
	if set.Temperature != nil {
		body["temperature"] = *set.Temperature
	}
	return body, "/chat/completions"
}

func (openaiAPI) needsEnd() bool { return true } // data: [DONE]

// retryBody: some compatible servers refuse stream_options; retry once
// without it when the error names it.
func (openaiAPI) retryBody(status int, err error, body any) any {
	b, _ := body.(map[string]any)
	if (status != 400 && status != 422) || b["stream_options"] == nil || !strings.Contains(err.Error(), "stream_options") {
		return nil
	}
	nb := maps.Clone(b)
	delete(nb, "stream_options")
	return nb
}

func (openaiAPI) event(t *turn, _ string, data []byte) (bool, error) {
	if strings.TrimSpace(string(data)) == "[DONE]" {
		return true, nil
	}
	var v struct {
		Choices []struct {
			Delta struct {
				Content          string `json:"content"`
				ReasoningContent string `json:"reasoning_content"` // DeepSeek, LM Studio
				Reasoning        string `json:"reasoning"`         // OpenRouter, Ollama, Groq
			} `json:"delta"`
		} `json:"choices"`
		Usage *struct {
			PromptTokens     int      `json:"prompt_tokens"`
			CompletionTokens int      `json:"completion_tokens"`
			Cost             *float64 `json:"cost"` // OpenRouter
			Details          *struct {
				Cached int `json:"cached_tokens"`
			} `json:"prompt_tokens_details"`
		} `json:"usage"`
		Error *struct {
			Message string `json:"message"`
		} `json:"error"`
	}
	if err := decode(data, &v); err != nil {
		return false, err
	}
	if v.Error != nil {
		return false, errors.New(v.Error.Message)
	}
	for _, c := range v.Choices {
		t.think(c.Delta.ReasoningContent + c.Delta.Reasoning)
		t.text(c.Delta.Content)
	}
	if u := v.Usage; u != nil {
		t.in, t.out, t.cost = intp(u.PromptTokens), intp(u.CompletionTokens), u.Cost
		if u.Details != nil {
			t.cached = intp(u.Details.Cached)
		}
	}
	return false, nil
}
