// Luma's shaders, for SwiftUI's shader effects. Compiled into Support/default.metallib by
// scripts/make_shaders.sh (which needs Xcode's Metal Toolchain); the build copies that file, so
// building Luma doesn't.
#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

/// The lens a word is taken through (see Magnify, GlassDrop and LensWarp in
/// CandidateBarView.swift): a convex drop of glass over the word, round over a short word,
/// squaring off over a long one. Through its middle the word swells, by 1 / (1 − swell) at
/// strength 1; the swell eases off outwards and, past a point set by `rim`, turns to a gentle
/// bend the other way, the thick edge of the drop gathering in what lies just beyond. It is one
/// smooth curve, (1 − r²)² (1 − rim·r²), so no ring shows where one gives way to the other, and
/// it meets the word as it is at the drop's edge, with no seam. The mapping only grows outwards
/// (for swell·strength ≤ 0.36 and rim ≤ 4), so nothing folds over.
///
/// `bounds` is the view's (SwiftUI passes it for `.boundingRect`); `strength` runs 0 to 1, and
/// a little over as the drop springs.
[[ stitchable ]] float2 lensWarp(float2 position, float4 bounds, float strength, float swell, float rim, float roundness) {
    float2 size = bounds.zw;
    float2 center = bounds.xy + size * 0.5;
    float2 radius = max(size * 0.5, float2(1.0));
    float2 d = (position - center) / radius;
    // Distance from the middle in a superellipse, 1 on the lens's edge: as round as `roundness`
    // (2 an ellipse) over a short word, squaring off towards a rounded rectangle (4) over a long
    // one, whose ends would otherwise sit in the ellipse's corners and be pinched there.
    float aspect = size.x / max(size.y, 1.0);
    float n = mix(max(roundness, 1.5), 4.0, smoothstep(2.0, 5.0, aspect));
    float r = pow(pow(abs(d.x), n) + pow(abs(d.y), n), 1.0 / n);
    if (r >= 1.0 || strength <= 0.0) {
        return position;
    }
    float u = r * r;
    float body = 1.0 - u;
    float s = 1.0 - clamp(strength, 0.0, 1.5) * swell * body * body * (1.0 - rim * u);
    return center + (position - center) * s;
}

/// The ripple a taken word's drop of glass sends across the panel's words as it bursts (see
/// GlassRipple in CandidateBarView.swift). A single crest, `radius` from `origin` (in the view's
/// own space), runs outwards: just ahead of it the words are pushed out, just behind it drawn
/// in, by up to `amplitude` points over a band about `width` wide, the way a ring of water bends
/// what lies under it. Behind the crest (from `lag` on, over `soft` points) the words are carried
/// out with it, up to `carry` points, as they dissolve, so the panel's words are washed away in the
/// order the ripple reaches them; with `wipe` 0 they stay (the word the drop burst from, which
/// goes its own way).
[[ stitchable ]] half4 glassRipple(float2 position, SwiftUI::Layer layer, float2 origin, float radius,
                                  float amplitude, float width, float lag, float soft, float carry, float wipe) {
    float2 delta = position - origin;
    float dist = length(delta);
    float2 out = dist > 0.001 ? delta / dist : float2(0.0);
    float x = (dist - radius) / max(width, 1.0);
    // x·e^(−x²), scaled so its peaks are ±1 (at x = ±0.707): one crest, smooth on both sides.
    float wave = amplitude * 2.3316 * x * exp(-x * x);
    float keep = mix(1.0, smoothstep(radius - lag - soft, radius - lag, dist), wipe);
    half4 color = layer.sample(position - out * (wave + carry * (1.0 - keep)));
    return color * half(keep);
}
