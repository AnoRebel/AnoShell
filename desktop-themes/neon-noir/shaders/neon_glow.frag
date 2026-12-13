#version 440
// Neon Noir: neon tubes' glow, in place of MultiEffect shadows (one pass, no blur chain).
// `source` is the tubes as drawn (their layer, padded by `radius`), blurred over a disc of
// `radius` px and laid under them: each tube glows its own colour, or with `tint` 1 all in
// `color`. Static: drawn again only when the tubes change.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 color;      // the glow's colour with `tint` (alpha: its strength)
    float radius;    // px
    float gain;      // how far the glow reaches before it fades
    float tint;      // 0: each tube's own colour, 1: all in `color`
    vec2 texel;      // 1 / size
} ubuf;

layout(binding = 1) uniform sampler2D source;

void main() {
    vec4 src = texture(source, qt_TexCoord0);
    vec4 a = vec4(0.0);
    float wsum = 0.0;
    for (int r = 1; r <= 4; r++) {
        float rr = float(r) / 4.0;
        float w = exp(-rr * rr * 2.5);
        for (int i = 0; i < 12; i++) {
            float ang = 6.2831853 * (float(i) + 0.5 * float(r)) / 12.0;
            vec2 o = vec2(cos(ang), sin(ang)) * rr * ubuf.radius * ubuf.texel;
            a += texture(source, qt_TexCoord0 + o) * w;
            wsum += w;
        }
    }
    vec4 g = clamp(a / wsum * ubuf.gain, 0.0, 1.0);
    vec4 glow = mix(g, vec4(ubuf.color.rgb, 1.0) * g.a, ubuf.tint) * ubuf.color.a;
    fragColor = (src + glow * (1.0 - src.a)) * ubuf.qt_Opacity;
}
