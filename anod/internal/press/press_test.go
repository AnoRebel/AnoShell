package press

import (
	"bytes"
	"context"
	"image"
	"image/color"
	"os"
	"path/filepath"
	"syscall"
	"testing"
	"time"
)

func solid(w, h int, c color.RGBA) *image.RGBA {
	img := image.NewRGBA(image.Rect(0, 0, w, h))
	for i := 0; i < len(img.Pix); i += 4 {
		img.Pix[i], img.Pix[i+1], img.Pix[i+2], img.Pix[i+3] = c.R, c.G, c.B, 255
	}
	return img
}

func mean(img *image.RGBA) (r, g, b float64) {
	n := float64(len(img.Pix) / 4)
	for i := 0; i < len(img.Pix); i += 4 {
		r += float64(img.Pix[i])
		g += float64(img.Pix[i+1])
		b += float64(img.Pix[i+2])
	}
	return r / n / 255, g / n / 255, b / n / 255
}

func TestRender(t *testing.T) {
	// A small synthetic wallpaper: a gradient. The same input prints the same, byte for byte.
	src := image.NewRGBA(image.Rect(0, 0, 16, 10))
	for y := range 10 {
		for x := range 16 {
			src.SetRGBA(x, y, color.RGBA{uint8(x * 16), uint8(y * 25), 128, 255})
		}
	}
	a, b := Render(src, 64, 40, 1), Render(src, 64, 40, 1)
	if !bytes.Equal(a.Pix, b.Pix) {
		t.Fatal("not deterministic")
	}
	if a.Rect.Dx() != 64 || a.Rect.Dy() != 40 || a.Pix[3] != 255 {
		t.Fatalf("size %v alpha %d", a.Rect, a.Pix[3])
	}
	if s := Render(src, 128, 80, 2); s.Rect.Dx() != 128 {
		t.Fatalf("scale 2: %v", s.Rect)
	}

	// White: no ink, cream newsprint near Press.paper.
	r, g, bl := mean(Render(solid(8, 8, color.RGBA{255, 255, 255, 255}), 200, 120, 1))
	if r < 0.85 || r < bl || g < bl || r > 0.95 {
		t.Fatalf("white prints %.3f %.3f %.3f, want newsprint", r, g, bl)
	}
	// Black: mostly black ink.
	if r, _, _ := mean(Render(solid(8, 8, color.RGBA{0, 0, 0, 255}), 200, 120, 1)); r > 0.25 {
		t.Fatalf("black prints red %.3f", r)
	}
	// Cyan: cyan dots, so red is taken away and blue stays.
	cy := Render(solid(8, 8, color.RGBA{0, 255, 255, 255}), 200, 120, 1)
	if r, _, b := mean(cy); r > 0.4 || b < 0.6 {
		t.Fatalf("cyan prints %.3f .. %.3f", r, b)
	}
	// Dots, not a flat tint: the pixels of a mid grey vary.
	grey := Render(solid(8, 8, color.RGBA{128, 128, 128, 255}), 100, 100, 1)
	lo, hi := uint8(255), uint8(0)
	for i := 0; i < len(grey.Pix); i += 4 {
		lo, hi = min(lo, grey.Pix[i]), max(hi, grey.Pix[i])
	}
	if hi-lo < 120 {
		t.Fatalf("grey halftone spans %d..%d", lo, hi)
	}
}

func TestKey(t *testing.T) {
	dir := t.TempDir()
	p := filepath.Join(dir, "w.png")
	os.WriteFile(p, []byte("a"), 0o644)
	fi, _ := os.Stat(p)
	k := Key(p, fi, 1280, 800, 1)
	if k != Key(p, fi, 1280, 800, 1) {
		t.Fatal("key not stable")
	}
	for _, o := range []string{Key(p, fi, 1280, 801, 1), Key(p, fi, 1280, 800, 2), Key(p+"x", fi, 1280, 800, 1)} {
		if o == k {
			t.Fatal("key ignores size, scale or path")
		}
	}
	os.Chtimes(p, time.Now(), time.Now().Add(time.Hour))
	fi2, _ := os.Stat(p)
	if Key(p, fi2, 1280, 800, 1) == k {
		t.Fatal("key ignores mtime")
	}
}

func TestPrintCacheAndPrune(t *testing.T) {
	dir := t.TempDir()
	decodes := 0
	pr := &Printer{Dir: filepath.Join(dir, "prints"), Keep: 2, Decode: func(_ context.Context, _ string, w, h int) (*image.RGBA, error) {
		decodes++
		return solid(w, h, color.RGBA{200, 100, 50, 255}), nil
	}}
	ctx := context.Background()
	walls := make([]string, 3)
	for i := range walls {
		walls[i] = filepath.Join(dir, string(rune('a'+i))+".jpg")
		os.WriteFile(walls[i], []byte{byte(i)}, 0o644)
	}
	first, err := pr.Print(ctx, walls[0], 40, 30, 1)
	if err != nil {
		t.Fatal(err)
	}
	if again, _ := pr.Print(ctx, walls[0], 40, 30, 1); again != first || decodes != 1 {
		t.Fatalf("not cached: %s vs %s, %d decodes", again, first, decodes)
	}
	if f, _ := os.Open(first); f != nil {
		cfg, _, err := image.DecodeConfig(f)
		f.Close()
		if err != nil || cfg.Width != 40 || cfg.Height != 30 {
			t.Fatalf("print %v %v", cfg, err)
		}
	}
	// Older prints go once more than Keep exist; the one just used stays.
	time.Sleep(10 * time.Millisecond)
	pr.Print(ctx, walls[1], 40, 30, 1)
	time.Sleep(10 * time.Millisecond)
	pr.Print(ctx, walls[0], 40, 30, 1) // used again: newest
	time.Sleep(10 * time.Millisecond)
	pr.Print(ctx, walls[2], 40, 30, 1)
	left, _ := filepath.Glob(filepath.Join(pr.Dir, "*.png"))
	if len(left) != 2 {
		t.Fatalf("%d prints kept, want 2", len(left))
	}
	if _, err := os.Stat(first); err != nil {
		t.Fatal("the recently used print was pruned")
	}
	// Refused: videos, relative paths, silly sizes.
	for _, c := range []struct {
		p    string
		w, h int
		s    float64
	}{{filepath.Join(dir, "v.mp4"), 40, 30, 1}, {"w.png", 40, 30, 1}, {walls[0], 0, 30, 1}, {walls[0], 40, 30, 9},
		// Too many device px: each side within 16384 logical px, but not once scaled, or not in all.
		{walls[0], 16384, 16384, 4}, {walls[0], 5000, 10, 4}, {walls[0], 9000, 9000, 1}} {
		if _, err := pr.Print(ctx, c.p, c.w, c.h, c.s); err == nil {
			t.Fatalf("%+v: no error", c)
		}
	}
	if decodes != 3 {
		t.Fatalf("%d decodes: a refused request decoded", decodes)
	}
	// A FIFO is refused before ffmpeg would wait on it.
	fifo := filepath.Join(dir, "pipe.png")
	if err := syscall.Mkfifo(fifo, 0o600); err == nil {
		if _, err := pr.Print(ctx, fifo, 40, 30, 1); err == nil {
			t.Fatal("a FIFO was printed")
		}
	}
	// Stale temp files from a killed write go; a fresh one (a print being written) stays.
	stale, fresh := filepath.Join(pr.Dir, ".print-old"), filepath.Join(pr.Dir, ".print-new")
	os.WriteFile(stale, nil, 0o600)
	os.WriteFile(fresh, nil, 0o600)
	os.Chtimes(stale, time.Now(), time.Now().Add(-time.Hour))
	pr.prune()
	if _, err := os.Stat(stale); err == nil {
		t.Fatal("stale temp file kept")
	}
	if _, err := os.Stat(fresh); err != nil {
		t.Fatal("fresh temp file removed")
	}
}
