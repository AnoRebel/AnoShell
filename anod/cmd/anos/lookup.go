package main

import (
	"bytes"
	"errors"
	"fmt"
	"io"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strings"
	"unicode"
	"unicode/utf8"
)

// `anos lookup [FILE]`: an image or text (a pipe by default) into the shell's
// picture search card (services/ScreenSearch.qml). The card only shows it:
// searching, opening a link or asking the AI stays with the user.

const (
	lookupMaxImage = 20 << 20
	lookupMaxText  = 64 << 10
)

var ansiSeq = regexp.MustCompile(`\x1b(\[[0-?]*[ -/]*[@-~]|\][^\x07\x1b]*(\x07|\x1b\\)|[@-Z\\-_])`)

// lookupContent says what b is: an image (as it came) or text (cleaned: no
// terminal sequences, control or invisible formatting characters).
func lookupContent(b []byte) (data []byte, image bool, err error) {
	if len(b) > lookupMaxImage {
		return nil, false, fmt.Errorf("too big (%d MB at most)", lookupMaxImage>>20)
	}
	if strings.HasPrefix(http.DetectContentType(b), "image/") ||
		bytes.HasPrefix(b, []byte("II*\x00")) || bytes.HasPrefix(b, []byte("MM\x00*")) {
		return b, true, nil
	}
	if !utf8.Valid(b) || bytes.IndexByte(b, 0) >= 0 {
		return nil, false, errors.New("neither an image nor text")
	}
	if len(b) > lookupMaxText {
		return nil, false, fmt.Errorf("too much text (%d KB at most)", lookupMaxText>>10)
	}
	t := strings.Map(func(r rune) rune {
		if r == '\n' || r == '\t' {
			return r
		}
		if unicode.IsControl(r) || unicode.Is(unicode.Cf, r) && r != '\u200c' && r != '\u200d' {
			return -1
		}
		return r
	}, ansiSeq.ReplaceAllString(string(b), ""))
	if t = strings.TrimSpace(t); t == "" {
		return nil, false, errors.New("nothing to look up")
	}
	return []byte(t), false, nil
}

func cmdLookup(args []string) int {
	fail := func(err error) int { fmt.Fprintln(os.Stderr, "anos lookup:", err); return 1 }
	in := os.Stdin
	switch {
	case len(args) > 1 || len(args) == 1 && strings.HasPrefix(args[0], "-") && args[0] != "-":
		fmt.Fprintln(os.Stderr, "usage: anos lookup [FILE]   (or a pipe: grim - | anos lookup)")
		return 2
	case len(args) == 1 && args[0] != "-":
		f, err := os.Open(args[0])
		if err != nil {
			return fail(err)
		}
		defer f.Close()
		in = f
	default:
		if st, err := in.Stat(); err == nil && st.Mode()&os.ModeCharDevice != 0 {
			fmt.Fprintln(os.Stderr, "usage: anos lookup [FILE]   (or a pipe: grim - | anos lookup)")
			return 2
		}
	}
	b, err := io.ReadAll(io.LimitReader(in, lookupMaxImage+1))
	if err != nil {
		return fail(err)
	}
	data, image, err := lookupContent(b)
	if err != nil {
		return fail(err)
	}
	// Handed over in a private file: a command line can be read by other programs.
	run := os.Getenv("XDG_RUNTIME_DIR")
	if run == "" {
		return fail(errors.New("XDG_RUNTIME_DIR isn't set"))
	}
	dir := filepath.Join(run, "anoshell", "screenshots")
	if err := os.MkdirAll(dir, 0o700); err != nil {
		return fail(err)
	}
	pattern := "search-*.txt"
	if image {
		pattern = "search-*.img"
	}
	f, err := os.CreateTemp(dir, pattern) // 0600
	if err != nil {
		return fail(err)
	}
	_, err = f.Write(data)
	if cerr := f.Close(); err == nil {
		err = cerr
	}
	if err == nil {
		var out []byte
		out, err = exec.Command("qs", "-c", "ano", "ipc", "call", "screenSearch", "piped", f.Name()).Output()
		if s := strings.TrimSpace(string(out)); err != nil {
			err = errors.New("the shell isn't running, or its picture search is off")
		} else if s != "ok" {
			err = errors.New(s)
		}
	}
	if err != nil {
		os.Remove(f.Name())
		return fail(err)
	}
	return 0
}
