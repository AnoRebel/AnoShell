package desktoptheme

// Desktop theme tones: how a theme wears the palette's accents (theme.json `tone`).
// Ported from dhrruvsharma's accentOf / accent2Of (services/DesktopTheme.qml,
// https://github.com/dhrruvsharma, GPL-3.0). The shell has the same port in JS
// (services/desktopThemes/tone.js); both are checked against
// scripts/dev/fixtures/desktop-themes/tone-vectors.json, made with Qt's own
// colour conversions, which these follow step for step (16-bit channels,
// hue in hundredths of a degree).

import (
	"fmt"
	"math"
	"strconv"
	"strings"
)

const u16 = 65535

// qround is qRound: half away from zero.
func qround(v float64) float64 { return math.Floor(v + 0.5) }

func parseHex(s string) ([3]float64, bool) {
	s = strings.TrimPrefix(s, "#")
	if len(s) != 6 {
		return [3]float64{}, false
	}
	n, err := strconv.ParseUint(s, 16, 32)
	if err != nil {
		return [3]float64{}, false
	}
	return [3]float64{float64(n>>16&255) / 255, float64(n>>8&255) / 255, float64(n&255) / 255}, true
}

// hsl is QColor::toHsl: hue 0..1 (-1 for a grey), saturation and lightness 0..1.
func hsl(hex string) (h, s, l float64) {
	c, ok := parseHex(hex)
	if !ok {
		return -1, 0, 0
	}
	r, g, b := c[0], c[1], c[2]
	maxc, minc := math.Max(r, math.Max(g, b)), math.Min(r, math.Min(g, b))
	delta, delta2 := maxc-minc, maxc+minc
	l = 0.5 * delta2
	if math.Abs(delta) <= 1e-12 {
		return -1, 0, qround(l*u16) / u16
	}
	if l < 0.5 {
		s = delta / delta2
	} else {
		s = delta / (2 - delta2)
	}
	switch maxc {
	case r:
		h = (g - b) / delta
	case g:
		h = 2 + (b-r)/delta
	default:
		h = 4 + (r-g)/delta
	}
	h *= 60
	if h < 0 {
		h += 360
	}
	return qround(h*100) / 36000, qround(s*u16) / u16, qround(l*u16) / u16
}

// fromHsl is Qt.hsla(h, s, l, 1) as "#rrggbb" (QColor::fromHslF, then QColor::toRgb).
func fromHsl(h, s, l float64) string {
	hue, sat, light := qround(h*36000), qround(s*u16)/u16, qround(l*u16)/u16
	var rgb [3]float64
	if sat == 0 {
		rgb = [3]float64{light, light, light}
	} else {
		hh := hue / 36000
		if hue == 36000 {
			hh = 0
		}
		t2 := light + sat - light*sat
		if light < 0.5 {
			t2 = light * (1 + sat)
		}
		t1 := 2*light - t2
		for i, t := range [3]float64{hh + 1.0/3, hh, hh - 1.0/3} {
			if t < 0 {
				t++
			} else if t > 1 {
				t--
			}
			switch {
			case t*6 < 1:
				rgb[i] = t1 + (t2-t1)*t*6
			case t*2 < 1:
				rgb[i] = t2
			case t*3 < 2:
				rgb[i] = t1 + (t2-t1)*(2.0/3-t)*6
			default:
				rgb[i] = t1
			}
		}
	}
	out := "#"
	for _, v := range rgb {
		out += fmt.Sprintf("%02x", int(math.Round(qround(v*u16)/u16*255)))
	}
	return out
}

func normHex(s string) string {
	c, ok := parseHex(s)
	if !ok {
		return "#000000"
	}
	return fmt.Sprintf("#%02x%02x%02x", int(math.Round(c[0]*255)), int(math.Round(c[1]*255)), int(math.Round(c[2]*255)))
}

// hue of c (0..1), or fallback when it's a grey.
func hue(c string, fallback float64) float64 {
	h, s, _ := hsl(c)
	if h < 0 || s < 0.06 {
		return fallback
	}
	return h
}

func hueGap(a, b float64) float64 {
	d := math.Abs(a - b)
	return math.Min(d, 1-d)
}

// Tone gives a theme's two accents ("#rrggbb") from the palette (colors.json
// roles primary, tertiary, background):
//
//	"":   primary and tertiary as they are
//	neon: full saturation, lit like a tube, and always a duotone: if the two
//	      hues are too close, the second swings round the wheel
//	print: a newspaper's spot colour (the primary's hue, red for a grey) and the
//	      ink it's printed with: newsprint on a dark scheme, ink on a light one
func Tone(tone string, pal map[string]string) (accent, accent2 string) {
	_, _, bl := hsl(pal["background"])
	dark := bl < 0.5
	switch tone {
	case "neon":
		l := 0.42
		if dark {
			l = 0.62
		}
		a, b := hue(pal["primary"], 0.86), hue(pal["tertiary"], 0.52)
		if hueGap(a, b) < 0.2 {
			b = math.Mod(a+0.42, 1)
		}
		return fromHsl(a, 1, l), fromHsl(b, 1, l)
	case "print":
		l, ink := 0.42, "#1c1b19"
		if dark {
			l, ink = 0.62, "#ece6d6"
		}
		return fromHsl(hue(pal["primary"], 0), 0.66, l), ink
	default:
		return normHex(pal["primary"]), normHex(pal["tertiary"])
	}
}
