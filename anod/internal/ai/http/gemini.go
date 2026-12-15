package http

import (
	"errors"
	"maps"
	"net/url"
	"strings"
)

// geminiAPI: POST {base}/v1beta/models/{model}:streamGenerateContent?alt=sse
// (key in the x-goog-api-key header, never in the URL).
type geminiAPI struct{}

func (geminiAPI) request(model string, hist []msg, set Settings) (any, string) {
	var contents []map[string]any
	for _, m := range merged(hist) {
		role := m.role
		if role == "assistant" {
			role = "model"
		}
		contents = append(contents, map[string]any{"role": role, "parts": []map[string]string{{"text": m.text}}})
	}
	gen := map[string]any{"thinkingConfig": map[string]bool{"includeThoughts": true}}
	if set.Temperature != nil {
		gen["temperature"] = *set.Temperature
	}
	body := map[string]any{"contents": contents, "generationConfig": gen}
	if set.SystemPrompt != "" {
		body["systemInstruction"] = map[string]any{"parts": []map[string]string{{"text": set.SystemPrompt}}}
	}
	return body, "/v1beta/models/" + url.PathEscape(model) + ":streamGenerateContent?alt=sse"
}

func (geminiAPI) needsEnd() bool { return false } // the body just ends

// retryBody: models without thinking refuse thinkingConfig; retry once without it.
func (geminiAPI) retryBody(status int, err error, body any) any {
	b, _ := body.(map[string]any)
	gen, _ := b["generationConfig"].(map[string]any)
	if status != 400 || gen["thinkingConfig"] == nil || !strings.Contains(strings.ToLower(err.Error()), "think") {
		return nil
	}
	nb, ng := maps.Clone(b), maps.Clone(gen)
	delete(ng, "thinkingConfig")
	nb["generationConfig"] = ng
	return nb
}

func (geminiAPI) event(t *turn, _ string, data []byte) (bool, error) {
	var v struct {
		Candidates []struct {
			Content struct {
				Parts []struct {
					Text    string `json:"text"`
					Thought bool   `json:"thought"`
				} `json:"parts"`
			} `json:"content"`
		} `json:"candidates"`
		Usage *struct {
			Prompt     *int `json:"promptTokenCount"`
			Candidates int  `json:"candidatesTokenCount"`
			Thoughts   int  `json:"thoughtsTokenCount"`
			Cached     *int `json:"cachedContentTokenCount"`
		} `json:"usageMetadata"`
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
	for _, c := range v.Candidates {
		for _, p := range c.Content.Parts {
			if p.Thought {
				t.think(p.Text)
			} else {
				t.text(p.Text)
			}
		}
	}
	if u := v.Usage; u != nil && u.Prompt != nil {
		t.in, t.out, t.cached = u.Prompt, intp(u.Candidates+u.Thoughts), u.Cached
	}
	return false, nil
}
