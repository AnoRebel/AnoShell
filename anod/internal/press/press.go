// Package press prints a wallpaper for the Broadsheet desktop theme
// (desktop-themes/broadsheet): the shell's desktop_press shader
// (modules/lock/dh/shaders/desktop_press.frag) ported to Go and run once per
// wallpaper, so the shell shows a plain image instead of keeping the
// wallpaper's texture, a still copy of it and a full-screen shader resident.
// Four inks (cyan, magenta, yellow, black) as halftone dots on their screen
// angles, soaked into grey-cream newsprint with fibres, the fold across the
// middle. The press's final state (press = 1); the shell fades it in.
package press

import (
	"context"
	"crypto/sha256"
	"errors"
	"fmt"
	"image"
	"image/color"
	"image/png"
	"math"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"runtime/debug"
	"slices"
	"sort"
	"strings"
	"sync"
	"time"
)

// Paper is Press.paper (lockscreens/newspaper/Press.qml), the shader's paperColor.
var Paper = color.RGBA{0xeb, 0xe6, 0xd9, 0xff}

// Cell is the halftone cell in logical px (the layer's max(5, 3 / pxScale), pxScale 1).
const Cell = 5.0

// Limits on a print's device size: 16384 px a side, ~70 MP in all (a 8K screen at scale 1 is 33 MP).
const (
	maxSide   = 16384
	maxPixels = 70_000_000
)

// version goes into the cache key: bump it when the look changes.
const version = "1"

func fract(x float64) float64 { return x - math.Floor(x) }

func clamp(x, lo, hi float64) float64 { return math.Min(math.Max(x, lo), hi) }

func mix(a, b, t float64) float64 { return a + (b-a)*t }

func smoothstep(e0, e1, x float64) float64 {
	t := clamp((x-e0)/(e1-e0), 0, 1)
	return t * t * (3 - 2*t)
}

func hash(x, y float64) float64 { return fract(math.Sin(x*127.1+y*311.7) * 43758.5453) }

func noise(x, y float64) float64 {
	ix, iy := math.Floor(x), math.Floor(y)
	fx, fy := x-ix, y-iy
	ux, uy := fx*fx*(3-2*fx), fy*fy*(3-2*fy)
	return mix(mix(hash(ix, iy), hash(ix+1, iy), ux), mix(hash(ix, iy+1), hash(ix+1, iy+1), ux), uy)
}

// angle is one ink's screen.
type angle struct{ cos, sin float64 }

func screenAt(a float64) angle { return angle{math.Cos(a), math.Sin(a)} }

// The classic screen angles: cyan 15, magenta 75, yellow 0, black 45.
var screens = [4]angle{screenAt(0.2618), screenAt(1.309), screenAt(0), screenAt(0.7854)}

// cover is the shader's screen(): the coverage of one ink at (px, py) for an
// amount 0..1; gain is its dot gain and wobble, inv the logical px per device
// px (fwidth is per device pixel; here worked out instead of differenced).
func (s angle) cover(px, py, amount, gain, inv float64) float64 {
	if amount < 0.015 {
		return 0
	}
	k := 2 * math.Pi / Cell
	qx := k * (s.cos*px + s.sin*py)
	qy := k * (-s.sin*px + s.cos*py)
	sx, cx := math.Sincos(qx)
	sy, cy := math.Sincos(qy)
	spot := 0.5 + 0.25*(cx+cy)
	t := 1 - clamp(amount*gain, 0, 1)
	dx := 0.25 * k * (sx*s.cos - sy*s.sin) * inv
	dy := 0.25 * k * (sx*s.sin + sy*s.cos) * inv
	w := math.Max((math.Abs(dx)+math.Abs(dy))*0.75, 0.001)
	return smoothstep(t-w, t+w, spot)
}

// sample is a linear texture lookup of src at uv (clamped to its edges).
func sample(src *image.RGBA, u, v float64) (r, g, b float64) {
	bw, bh := src.Rect.Dx(), src.Rect.Dy()
	x := clamp(u*float64(bw)-0.5, 0, float64(bw-1))
	y := clamp(v*float64(bh)-0.5, 0, float64(bh-1))
	x0, y0 := int(x), int(y)
	x1, y1 := min(x0+1, bw-1), min(y0+1, bh-1)
	fx, fy := x-float64(x0), y-float64(y0)
	at := func(xx, yy, c int) float64 {
		return float64(src.Pix[(yy)*src.Stride+(xx)*4+c]) / 255
	}
	ch := func(c int) float64 {
		return mix(mix(at(x0, y0, c), at(x1, y0, c), fx), mix(at(x0, y1, c), at(x1, y1, c), fx), fy)
	}
	return ch(0), ch(1), ch(2)
}

// Render prints src (the wallpaper already cropped to the screen's shape, at
// any size: the shell used half the screen's) at w×h device px; scale is
// device px per logical px (the dots, noise and fold are laid out in logical
// px, as on screen).
func Render(src *image.RGBA, w, h int, scale float64) *image.RGBA {
	out := image.NewRGBA(image.Rect(0, 0, w, h))
	inv := 1 / scale
	resY := float64(h) * inv
	pr, pg, pb := float64(Paper.R)/255, float64(Paper.G)/255, float64(Paper.B)/255
	inks := [4][3]float64{{0.1, 0.66, 0.9}, {0.93, 0.18, 0.55}, {1, 0.92, 0.18}, {0.12, 0.11, 0.1}}
	strength := [4]float64{0.92, 0.9, 0.9, 0.94}
	row := func(j int) {
		py := (float64(j) + 0.5) * inv
		v := (float64(j) + 0.5) / float64(h)
		dy := (py - resY*0.5) / resY
		fold := 1 - (math.Exp(-math.Abs(dy)*180)*0.1 - math.Exp(-math.Abs(dy-0.006)*260)*0.04)
		for i := range w {
			px := (float64(i) + 0.5) * inv
			// Newsprint: grey-cream, uneven, with short fibres.
			tone := 0.97 + 0.03*noise(px/60, py/60) + 0.02*(noise(px/7, py/7)-0.5)
			fibre := smoothstep(0.04, 0, math.Abs(noise(px/90, py/3)-0.5)) * noise(px/20, py/20)
			tone *= 1 - fibre*0.05
			col := [3]float64{pr * tone, pg * tone, pb * tone}
			// The inks, one after another.
			r, g, b := sample(src, (float64(i)+0.5)/float64(w), v)
			kk := 1 - math.Max(r, math.Max(g, b))
			d := math.Max(1-kk, 0.0001)
			amount := [4]float64{(1 - r - kk) / d, (1 - g - kk) / d, (1 - b - kk) / d, kk}
			gain := 1.04 + 0.08*(noise(px*0.21, py*0.21)-0.5)
			for n, s := range screens {
				c := s.cover(px, py, amount[n], gain, inv) * strength[n]
				for ch := range 3 {
					col[ch] *= mix(1, inks[n][ch], c)
				}
			}
			o := j*out.Stride + i*4
			for ch := range 3 {
				out.Pix[o+ch] = uint8(math.Round(clamp(col[ch]*fold, 0, 1) * 255))
			}
			out.Pix[o+3] = 255
		}
	}
	rows := make(chan int, h)
	for j := range h {
		rows <- j
	}
	close(rows)
	var wg sync.WaitGroup
	for range max(1, runtime.NumCPU()/2) {
		wg.Go(func() {
			for j := range rows {
				row(j)
			}
		})
	}
	wg.Wait()
	return out
}

// Printer renders prints into Dir, one PNG per (wallpaper, its mtime and
// size, screen size, scale, look), and keeps the Keep most recently used.
type Printer struct {
	Dir  string
	Keep int
	// Decode reads path cropped to w×h's shape at w×h (ffmpeg when nil).
	Decode func(ctx context.Context, path string, w, h int) (*image.RGBA, error)

	// ponytail: one print at a time; a second screen of the same size then finds it cached. A request
	// superseded by a newer wallpaper still renders (the shell drops its answer); cancel in-flight
	// renders if rapid wallpaper switching makes that queue up.
	mu sync.Mutex
}

var videoExt = []string{".mp4", ".mkv", ".webm", ".mov", ".avi", ".m4v", ".ogv"}

// Key names the print of path at w×h logical px and scale.
func Key(path string, fi os.FileInfo, w, h int, scale float64) string {
	s := fmt.Sprintf("v%s|%s|%d|%d|%dx%d@%g|%02x%02x%02x|%g", version, path, fi.ModTime().UnixNano(), fi.Size(), w, h, scale, Paper.R, Paper.G, Paper.B, Cell)
	return fmt.Sprintf("%x", sha256.Sum256([]byte(s)))[:24]
}

// Print returns the print of path for a screen of w×h logical px at scale,
// rendering it if it isn't cached.
func (p *Printer) Print(ctx context.Context, path string, w, h int, scale float64) (string, error) {
	if !filepath.IsAbs(path) {
		return "", fmt.Errorf("not an absolute path: %q", path)
	}
	if slices.Contains(videoExt, strings.ToLower(filepath.Ext(path))) {
		return "", errors.New("a video has no print")
	}
	if w < 1 || h < 1 || !(scale >= 0.25 && scale <= 4) {
		return "", fmt.Errorf("bad size %dx%d@%g", w, h, scale)
	}
	// The print is wd×hd device px, 4 bytes each: capped so a bad request can't take anod's memory.
	wd, hd := int(math.Round(float64(w)*scale)), int(math.Round(float64(h)*scale))
	if wd < 1 || hd < 1 || wd > maxSide || hd > maxSide || wd*hd > maxPixels {
		return "", fmt.Errorf("print too large: %dx%d device px", wd, hd)
	}
	fi, err := os.Stat(path)
	if err != nil {
		return "", err
	}
	if !fi.Mode().IsRegular() {
		return "", fmt.Errorf("not a regular file: %s", path) // a FIFO would stall every print
	}
	out := filepath.Join(p.Dir, Key(path, fi, w, h, scale)+".png")
	p.mu.Lock()
	defer p.mu.Unlock()
	if _, err := os.Stat(out); err == nil {
		now := time.Now()
		os.Chtimes(out, now, now) // recently used: pruned last
		return out, nil
	}
	decode := p.Decode
	if decode == nil {
		decode = ffmpegDecode
	}
	// The wallpaper at half the screen's size, as the shader had it: a cell is 5 px or more.
	src, err := decode(ctx, path, (w+1)/2, (h+1)/2)
	if err != nil {
		return "", err
	}
	img := Render(src, wd, hd, scale)
	if err := os.MkdirAll(p.Dir, 0o700); err != nil {
		return "", err
	}
	tmp, err := os.CreateTemp(p.Dir, ".print-*")
	if err != nil {
		return "", err
	}
	enc := png.Encoder{CompressionLevel: png.BestSpeed}
	if err = enc.Encode(tmp, img); err == nil {
		err = tmp.Close()
	} else {
		tmp.Close()
	}
	if err == nil {
		err = os.Rename(tmp.Name(), out)
	}
	if err != nil {
		os.Remove(tmp.Name())
		return "", err
	}
	p.prune()
	img, src = nil, nil
	debug.FreeOSMemory() // a 4K print is ~60 MB of buffers; hand them back now rather than at the next GC
	return out, nil
}

// prune keeps the Keep newest prints.
func (p *Printer) prune() {
	keep := p.Keep
	if keep <= 0 {
		keep = 6
	}
	ents, _ := filepath.Glob(filepath.Join(p.Dir, "*.png"))
	type f struct {
		path string
		t    time.Time
	}
	var fs []f
	for _, e := range ents {
		if fi, err := os.Stat(e); err == nil {
			fs = append(fs, f{e, fi.ModTime()})
		}
	}
	sort.Slice(fs, func(i, j int) bool { return fs[i].t.After(fs[j].t) })
	for _, x := range fs[min(keep, len(fs)):] {
		os.Remove(x.path)
	}
	// Temp files a crash or kill left behind mid-write.
	tmps, _ := filepath.Glob(filepath.Join(p.Dir, ".print-*"))
	for _, t := range tmps {
		if fi, err := os.Stat(t); err == nil && time.Since(fi.ModTime()) > 10*time.Minute {
			os.Remove(t)
		}
	}
}

// ffmpegDecode reads any image ffmpeg can (PNG, JPEG, WebP, AVIF, GIF's first
// frame…) cropped to w×h's shape, centred, and scaled to w×h.
func ffmpegDecode(ctx context.Context, path string, w, h int) (*image.RGBA, error) {
	cctx, cancel := context.WithTimeout(ctx, 60*time.Second)
	defer cancel()
	vf := fmt.Sprintf("scale=%d:%d:force_original_aspect_ratio=increase:flags=bicubic,crop=%d:%d", w, h, w, h)
	raw, err := exec.CommandContext(cctx, "nice", "-n", "10", "ffmpeg", "-loglevel", "error", "-i", path,
		"-frames:v", "1", "-vf", vf, "-f", "rawvideo", "-pix_fmt", "rgb24", "-").Output()
	if err != nil {
		return nil, fmt.Errorf("ffmpeg: %v", err)
	}
	if len(raw) < w*h*3 {
		return nil, fmt.Errorf("ffmpeg: %d bytes for %dx%d", len(raw), w, h)
	}
	img := image.NewRGBA(image.Rect(0, 0, w, h))
	for i := range w * h {
		copy(img.Pix[i*4:i*4+3], raw[i*3:i*3+3])
		img.Pix[i*4+3] = 255
	}
	return img, nil
}
