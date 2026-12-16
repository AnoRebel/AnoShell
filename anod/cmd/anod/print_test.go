package main

import (
	"context"
	"encoding/json"
	"image"
	"image/png"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"

	"ano/anod/internal/ipc"
)

// theme.print over the socket: a print in the cache at the screen's size,
// the same path when asked again, and bad requests refused.
func TestThemePrint(t *testing.T) {
	if _, err := exec.LookPath("ffmpeg"); err != nil {
		t.Skip("no ffmpeg")
	}
	dir := t.TempDir()
	t.Setenv("XDG_CACHE_HOME", filepath.Join(dir, "cache"))
	wall := filepath.Join(dir, "wall.png")
	img := image.NewRGBA(image.Rect(0, 0, 64, 36))
	for i := range img.Pix {
		img.Pix[i] = uint8(i)
	}
	f, _ := os.Create(wall)
	png.Encode(f, img)
	f.Close()

	sock := filepath.Join(t.TempDir(), "s")
	srv := ipc.NewServer(sock)
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	registerPrint(ctx, srv)
	if err := srv.Listen(); err != nil {
		t.Fatal(err)
	}
	go srv.Serve(ctx)

	req := map[string]any{"theme": "broadsheet", "wallpaper": wall, "width": 80, "height": 50}
	raw, err := ipc.Call(sock, "theme.print", req)
	if err != nil {
		t.Fatal(err)
	}
	var path string
	json.Unmarshal(raw, &path)
	if !strings.HasPrefix(path, filepath.Join(dir, "cache", "anoshell", "prints")+"/") {
		t.Fatalf("print at %q", path)
	}
	pf, err := os.Open(path)
	if err != nil {
		t.Fatal(err)
	}
	got, err := png.Decode(pf)
	pf.Close()
	if err != nil || got.Bounds().Dx() != 80 || got.Bounds().Dy() != 50 {
		t.Fatalf("print %v %v", got.Bounds(), err)
	}
	if _, _, _, a := got.At(10, 10).RGBA(); a != 0xffff {
		t.Fatal("print not opaque")
	}
	raw, _ = ipc.Call(sock, "theme.print", req)
	var again string
	json.Unmarshal(raw, &again)
	if again != path {
		t.Fatalf("not cached: %q then %q", path, again)
	}
	req["scale"] = 2
	raw, _ = ipc.Call(sock, "theme.print", req)
	var hi string
	json.Unmarshal(raw, &hi)
	if hi == path || hi == "" {
		t.Fatalf("scale 2 print %q", hi)
	}
	for _, bad := range []map[string]any{
		{"theme": "hud", "wallpaper": wall, "width": 80, "height": 50},
		{"theme": "broadsheet", "width": 80, "height": 50},
		{"theme": "broadsheet", "wallpaper": wall, "width": 0, "height": 50},
		{"theme": "broadsheet", "wallpaper": filepath.Join(dir, "gone.png"), "width": 80, "height": 50},
		{"theme": "broadsheet", "wallpaper": filepath.Join(dir, "clip.mp4"), "width": 80, "height": 50},
	} {
		if _, err := ipc.Call(sock, "theme.print", bad); err == nil {
			t.Fatalf("%v: no error", bad)
		}
	}
}
