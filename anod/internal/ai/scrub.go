package ai

import "regexp"

// Credential shapes scrubbed from an agent's error text before it is
// shown or stored (the Manager also redacts AnoShell's own stored keys).
var secretRes = []struct {
	re   *regexp.Regexp
	with string
}{
	{regexp.MustCompile(`(?i)\bbearer\s+[A-Za-z0-9._~+/=-]+`), "Bearer [redacted]"},
	{regexp.MustCompile(`(?i)((?:api[-_ ]?key|access[-_]?token|refresh[-_]?token|token|secret|password|authorization|x-api-key|x-goog-api-key)["']?\s*[:=]\s*["']?)[^\s"',;}]+`), "${1}[redacted]"},
	{regexp.MustCompile(`([?&](?:key|token|api_key|access_token)=)[^&\s"']+`), "${1}[redacted]"},
	{regexp.MustCompile(`\b(?:sk|pk|rk|gsk|xai|sess)-[A-Za-z0-9_-]{8,}`), "[redacted]"},
	{regexp.MustCompile(`\bAIza[0-9A-Za-z_-]{20,}`), "[redacted]"},
	{regexp.MustCompile(`\beyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]+`), "[redacted]"}, // JWT
}

// Scrub removes credential shapes (bearer tokens, key=…, sk-…, JWTs) from
// text an agent printed.
func Scrub(s string) string {
	for _, r := range secretRes {
		s = r.re.ReplaceAllString(s, r.with)
	}
	return s
}
