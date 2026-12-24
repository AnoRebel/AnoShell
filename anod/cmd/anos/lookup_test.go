package main

import (
	"bytes"
	"testing"
)

func TestLookupContent(t *testing.T) {
	png := []byte("\x89PNG\r\n\x1a\n rest \x00")
	if d, img, err := lookupContent(png); err != nil || !img || !bytes.Equal(d, png) {
		t.Errorf("png: %q %v %v", d, img, err)
	}
	for in, want := range map[string]string{
		"  hello\n":                          "hello",
		"\x1b[31mred\x1b[0m\ttab":            "red\ttab",
		"\x1b]8;;http://evil\x1b\\link":      "link",
		"a\u202eb\x07c\r\n<b>d</b>":          "abc\n<b>d</b>",
		"$(touch x) `y` ; https://a.example": "$(touch x) `y` ; https://a.example",
	} {
		if d, img, err := lookupContent([]byte(in)); err != nil || img || string(d) != want {
			t.Errorf("%q: got %q, image %v, %v", in, d, img, err)
		}
	}
	for name, in := range map[string][]byte{
		"empty": nil, "blank": []byte(" \n\x1b[0m"), "binary": {0x7f, 'E', 'L', 'F', 0, 1}, "not utf-8": {0xff, 0xfe, 'a'},
		"long text": bytes.Repeat([]byte("a"), lookupMaxText+1), "big image": append(png, make([]byte, lookupMaxImage)...),
	} {
		if _, _, err := lookupContent(in); err == nil {
			t.Errorf("%s: accepted", name)
		}
	}
}
