package updates

import (
	"regexp"
	"strconv"
	"strings"
)

// Section is one version's part of CHANGELOG.md (Keep a Changelog: a
// `## [x.y.z] - YYYY-MM-DD` heading, newest first). Body is the markdown
// under the heading, trimmed.
type Section struct {
	Version string `json:"version"` // "0.3.3", or "Unreleased"
	Date    string `json:"date"`
	Body    string `json:"body"`
}

var headingRE = regexp.MustCompile(`^##\s+\[?([^\]\s]+)\]?(?:\s+-\s+(\S+))?`)

// Parse splits a changelog into its version sections, in file order.
func Parse(md string) []Section {
	var out []Section
	var body []string
	flush := func() {
		if len(out) > 0 {
			out[len(out)-1].Body = strings.TrimSpace(strings.Join(body, "\n"))
		}
		body = nil
	}
	for _, line := range strings.Split(md, "\n") {
		if strings.HasPrefix(line, "## ") {
			if m := headingRE.FindStringSubmatch(line); m != nil {
				flush()
				out = append(out, Section{Version: strings.TrimPrefix(m[1], "v"), Date: m[2]})
				continue
			}
		}
		if len(out) > 0 {
			body = append(body, line)
		}
	}
	flush()
	return out
}

// Between returns the sections newer than from, up to and including to,
// newest first; withUnreleased adds the Unreleased section when it has text
// (the dev channel). An empty to means no upper bound.
func Between(md, from, to string, withUnreleased bool) []Section {
	out := []Section{}
	for _, s := range Parse(md) {
		if strings.EqualFold(s.Version, "unreleased") {
			if withUnreleased && s.Body != "" {
				out = append(out, s)
			}
			continue
		}
		if Compare(s.Version, from) > 0 && (to == "" || Compare(s.Version, to) <= 0) {
			out = append(out, s)
		}
	}
	return out
}

// Compare orders dotted versions numerically ("0.10.0" > "0.9.1"); a build
// suffix ("+abc", "-rc1") is ignored. Missing parts count as 0.
func Compare(a, b string) int {
	pa, pb := parts(a), parts(b)
	for i := 0; i < max(len(pa), len(pb)); i++ {
		var x, y int
		if i < len(pa) {
			x = pa[i]
		}
		if i < len(pb) {
			y = pb[i]
		}
		if x != y {
			if x < y {
				return -1
			}
			return 1
		}
	}
	return 0
}

func parts(v string) []int {
	v = strings.TrimPrefix(v, "v")
	if i := strings.IndexAny(v, "+-"); i >= 0 {
		v = v[:i]
	}
	var out []int
	for _, p := range strings.Split(v, ".") {
		n, _ := strconv.Atoi(p)
		out = append(out, n)
	}
	return out
}

// NewUnreleased is the remote's Unreleased section without the lines the
// checkout's own Unreleased section already has (the dev channel); nil when
// nothing in it is new. Headings stay only above a new line.
func NewUnreleased(localMD, remoteMD string) *Section {
	unreleased := func(md string) *Section {
		for _, s := range Parse(md) {
			if strings.EqualFold(s.Version, "unreleased") {
				return &s
			}
		}
		return nil
	}
	remote := unreleased(remoteMD)
	if remote == nil {
		return nil
	}
	have := map[string]bool{}
	if local := unreleased(localMD); local != nil {
		for _, l := range strings.Split(local.Body, "\n") {
			have[strings.TrimSpace(l)] = true
		}
	}
	var out []string
	heading := ""
	for _, l := range strings.Split(remote.Body, "\n") {
		t := strings.TrimSpace(l)
		switch {
		case strings.HasPrefix(t, "#"):
			heading = l
		case t == "" || have[t]:
		default:
			if heading != "" {
				if len(out) > 0 {
					out = append(out, "")
				}
				out = append(out, heading)
				heading = ""
			}
			out = append(out, l)
		}
	}
	if len(out) == 0 {
		return nil
	}
	return &Section{Version: remote.Version, Body: strings.Join(out, "\n")}
}
