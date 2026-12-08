// The Metal shader source is kept as a string and compiled at runtime with
// `MTLDevice.makeLibrary(source:)`. That keeps the package buildable with plain
// `swift build` (SwiftPM does not compile .metal files outside Xcode) and makes
// it trivial to drop into any app target.
//
// Colour flow: source texels are treated as gamma-encoded (sRGB-ish) values,
// decoded with `inputGamma`, all CRT effects happen in linear light, and the
// result is re-encoded with `outputGamma` into a non-sRGB render target.

enum CRTShaderSource {
    static let code = """
#include <metal_stdlib>
using namespace metal;

// Must match `CRTUniforms` in CRTUniforms.swift field for field (all floats).
struct CRTUniforms {
    float sourceWidth;
    float sourceHeight;
    float viewportX;
    float viewportY;
    float viewportWidth;
    float viewportHeight;
    float lineCount;
    float scanlineStrength;
    float beamWidthDark;
    float beamWidthBright;
    float maskType;
    float maskStrength;
    float maskSubpixel;
    float bloomStrength;
    float curvature;
    float cornerRadius;
    float vignette;
    float overscan;
    float horizontalSoftness;
    float saturation;
    float brightness;
    float inputGamma;
    float outputGamma;
};

struct VOut {
    float4 position [[position]];
    float2 uv;
};

// One oversized triangle that covers the whole viewport. uv (0,0) is top-left.
vertex VOut crt_fullscreen_vertex(uint vid [[vertex_id]]) {
    float2 pos = float2((vid << 1) & 2, vid & 2);
    VOut o;
    o.position = float4(pos * 2.0 - 1.0, 0.0, 1.0);
    o.uv = float2(pos.x, 1.0 - pos.y);
    return o;
}

// MARK: - Passthrough

fragment float4 crt_passthrough(VOut in [[stage_in]],
                                texture2d<float> src [[texture(0)]]) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    return float4(src.sample(s, in.uv).rgb, 1.0);
}

// MARK: - Bloom

fragment float4 crt_bloom_extract(VOut in [[stage_in]],
                                  texture2d<float> src [[texture(0)]],
                                  constant CRTUniforms& u [[buffer(0)]]) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float3 c = pow(max(src.sample(s, in.uv).rgb, float3(0.0)), float3(u.inputGamma));
    return float4(c, 1.0);
}

// 9-tap separable gaussian. `dir` is the uv step between taps.
fragment float4 crt_blur(VOut in [[stage_in]],
                         texture2d<float> src [[texture(0)]],
                         constant float2& dir [[buffer(0)]]) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    const float w[5] = { 0.227027, 0.1945946, 0.1216216, 0.054054, 0.016216 };
    float3 c = src.sample(s, in.uv).rgb * w[0];
    for (int i = 1; i < 5; i++) {
        float2 o = dir * float(i);
        c += src.sample(s, in.uv + o).rgb * w[i];
        c += src.sample(s, in.uv - o).rgb * w[i];
    }
    return float4(c, 1.0);
}

// MARK: - Helpers

// Barrel distortion: pushes sample coordinates outwards towards the edges,
// which bows the picture like a curved tube.
static float2 crt_warp(float2 uv, float curvature) {
    float2 c = uv * 2.0 - 1.0;
    float2 k = float2(0.12, 0.18) * curvature;
    c *= 1.0 + (c.yx * c.yx) * k;
    return c * 0.5 + 0.5;
}

// 1 inside the (rounded) picture rectangle, 0 outside, antialiased edge.
static float crt_edge(float2 uv, constant CRTUniforms& u) {
    float aspect = u.viewportWidth / max(u.viewportHeight, 1.0);
    float2 halfSize = float2(0.5 * aspect, 0.5);
    float2 q = abs(uv - 0.5) * float2(aspect, 1.0);
    float r = clamp(u.cornerRadius, 0.0, 1.0) * 0.5 * 0.5;
    // Rounded-box signed distance: negative inside, so a zero radius still
    // gives a fully lit interior (not 0.5 from smoothstep at d == 0).
    float2 e = q - (halfSize - r);
    float d = length(max(e, float2(0.0))) + min(max(e.x, e.y), 0.0) - r;
    float px = 1.0 / max(u.viewportHeight, 1.0);
    return 1.0 - smoothstep(-px, px, d);
}

// Linear-light fetch with optional horizontal softening (beam spot size).
static float3 crt_fetch(texture2d<float> src, sampler s, float2 uv, constant CRTUniforms& u) {
    float dx = u.horizontalSoftness / max(u.sourceWidth, 1.0);
    float3 c = pow(max(src.sample(s, uv).rgb, float3(0.0)), float3(u.inputGamma)) * 0.5;
    c += pow(max(src.sample(s, uv + float2(dx, 0.0)).rgb, float3(0.0)), float3(u.inputGamma)) * 0.25;
    c += pow(max(src.sample(s, uv - float2(dx, 0.0)).rgb, float3(0.0)), float3(u.inputGamma)) * 0.25;
    return c;
}

// Phosphor mask in output pixel space. Returns a per-channel multiplier.
static float3 crt_mask(float2 px, constant CRTUniforms& u) {
    int type = int(u.maskType + 0.5);
    float strength = clamp(u.maskStrength, 0.0, 1.0);
    if (type == 0 || strength <= 0.0) {
        return float3(1.0);
    }
    float sub = max(u.maskSubpixel, 1.0);   // width of one phosphor stripe/dot
    float pitch = sub * 3.0;                  // one RGB triad
    float dim = 1.0 - strength;
    float column = floor(px.x / sub);
    float gap = 1.0;

    if (type == 2) {
        // Shadow mask: dot triads, every other row shifted by half a triad.
        float row = floor(px.y / (sub * 2.0));
        column = floor(px.x / sub + fmod(row, 2.0) * 1.5);
        if (fract(px.y / (sub * 2.0)) > 0.75) { gap = dim; }
    } else if (type == 3) {
        // Slot mask: aperture stripes broken into staggered slots.
        float triad = floor(px.x / pitch);
        float slotHeight = pitch * 1.5;
        float y = px.y + fmod(triad, 2.0) * slotHeight * 0.5;
        if (fract(y / slotHeight) > 0.8) { gap = dim; }
    }

    int idx = int(fmod(column, 3.0));
    float3 sel = float3(idx == 0 ? 1.0 : 0.0, idx == 1 ? 1.0 : 0.0, idx == 2 ? 1.0 : 0.0);
    float3 m = mix(float3(dim), float3(1.0), sel) * gap;
    // Keep average brightness roughly constant.
    float average = (1.0 + 2.0 * dim) / 3.0;
    return m / max(average, 0.05);
}

// MARK: - Composite

fragment float4 crt_composite(VOut in [[stage_in]],
                              texture2d<float> src [[texture(0)]],
                              texture2d<float> bloom [[texture(1)]],
                              constant CRTUniforms& u [[buffer(0)]]) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);

    float2 uv = crt_warp(in.uv, u.curvature);
    uv = (uv - 0.5) * (1.0 - u.overscan) + 0.5;

    float edge = crt_edge(uv, u);
    if (edge <= 0.0) {
        return float4(0.0, 0.0, 0.0, 1.0);
    }

    float3 flat = crt_fetch(src, s, uv, u);
    float3 col = flat;

    if (u.scanlineStrength > 0.0 && u.lineCount > 0.0) {
        float lines = u.lineCount;
        float ly = uv.y * lines;
        float base = floor(ly - 0.5) + 0.5;
        float3 acc = float3(0.0);
        for (int i = 0; i < 2; i++) {
            float center = base + float(i);
            float d = abs(ly - center);
            float3 c = crt_fetch(src, s, float2(uv.x, center / lines), u);
            // Brighter lines get a wider beam, darker ones a thinner one.
            float3 w = mix(float3(u.beamWidthDark), float3(u.beamWidthBright), sqrt(clamp(c, float3(0.0), float3(1.0))));
            w = max(w, float3(0.05));
            float3 dw = d / w;
            acc += c * exp(-0.5 * dw * dw);
        }
        col = mix(flat, acc, float3(clamp(u.scanlineStrength, 0.0, 1.0)));
    }

    col *= crt_mask(in.position.xy - float2(u.viewportX, u.viewportY), u);

    if (u.bloomStrength > 0.0) {
        col += bloom.sample(s, uv).rgb * u.bloomStrength;
    }

    float lum = dot(col, float3(0.2126, 0.7152, 0.0722));
    col = mix(float3(lum), col, float3(u.saturation));

    if (u.vignette > 0.0) {
        float2 v = clamp(uv * (1.0 - uv), float2(0.0), float2(1.0));
        col *= pow(clamp(16.0 * v.x * v.y, 0.0, 1.0), u.vignette * 0.5);
    }

    col *= u.brightness;
    col = pow(clamp(col, float3(0.0), float3(1.0)), float3(1.0 / max(u.outputGamma, 0.1)));
    return float4(col * edge, 1.0);
}
"""
}
