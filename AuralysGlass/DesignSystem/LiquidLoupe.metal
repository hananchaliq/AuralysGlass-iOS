#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// MARK: - SDF Helpers

static inline float sdRoundedRect(float2 p, float2 halfSize, float radius) {
    float r = min(radius, min(halfSize.x, halfSize.y));
    float2 q = abs(p) - (halfSize - float2(r));
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

static inline float3 applySaturation(float3 rgb, float sat) {
    float luma = dot(rgb, float3(0.2126, 0.7152, 0.0722));
    return mix(float3(luma), rgb, sat);
}

// 17-tap dual-ring Gaussian backdrop blur matching CSS `blur(barBlur)` smoothly at 120fps
static inline float3 sampleFrostedBackdrop(SwiftUI::Layer layer, float2 pos, float blurRadius) {
    float3 center = float3(layer.sample(pos).rgb);
    if (blurRadius <= 0.35) {
        return center;
    }

    float3 acc = center * 0.16;
    float weightSum = 0.16;

    // Inner ring (8 taps at 0.48 * radius)
    const float innerR = blurRadius * 0.48;
    const float outerR = blurRadius * 1.00;
    const float innerW = 0.065;
    const float outerW = 0.040;

    for (int i = 0; i < 8; i++) {
        float a1 = float(i) * 0.7853981634; // i * pi/4
        float2 d1 = float2(cos(a1), sin(a1));
        half4 s1 = layer.sample(pos + d1 * innerR);
        acc += (s1.a > 0.02h ? float3(s1.rgb) : center) * innerW;
        weightSum += innerW;

        float a2 = a1 + 0.3926990817; // staggered 22.5 deg
        float2 d2 = float2(cos(a2), sin(a2));
        half4 s2 = layer.sample(pos + d2 * outerR);
        acc += (s2.a > 0.02h ? float3(s2.rgb) : center) * outerW;
        weightSum += outerW;
    }

    return acc / weightSum;
}

// Evaluates Layer 1 frosted glass pill (used identically for Navbar Capsule and Mini-Player Pill)
static inline float3 shadeFrostedGlassPill(
    SwiftUI::Layer layer,
    float2 pos,
    float2 center,
    float2 halfSize,
    float cornerRadius,
    float barBlur,
    float tintOpacity,
    float saturation,
    float overLight,
    float3 baseRGB
) {
    float2 rel = pos - center;
    float sd = sdRoundedRect(rel, halfSize, cornerRadius);

    // Quick reject outside drop-shadow radius (46pt)
    if (sd > 46.0) {
        return baseRGB;
    }

    // Outside pill: realistic multi-layer drop shadow (`0 18 46 black 0.50`, `0 4 14 black 0.30`)
    if (sd > 0.65) {
        float sdFar = sdRoundedRect(rel - float2(0.0, 14.0), halfSize, cornerRadius);
        float sdNear = sdRoundedRect(rel - float2(0.0, 4.0), halfSize, cornerRadius);
        float shadowFar = exp(-max(sdFar, 0.0) / 16.0) * (overLight > 0.5 ? 0.16 : 0.42);
        float shadowNear = exp(-max(sdNear, 0.0) / 5.5) * (overLight > 0.5 ? 0.10 : 0.26);
        float totalShadow = clamp(shadowFar + shadowNear, 0.0, 0.62);
        return baseRGB * (1.0 - totalShadow);
    }

    // Inside pill: frosted backdrop blur + exact saturation + tintOpacity + depth + 152deg crisp 1px rim
    float mask = 1.0 - smoothstep(-0.75, 0.65, sd);
    float3 blurred = sampleFrostedBackdrop(layer, pos, barBlur);
    blurred = clamp(applySaturation(blurred, saturation), 0.0, 1.0);

    float3 tintColor = (overLight > 0.5)
        ? float3(246.0 / 255.0, 248.0 / 255.0, 252.0 / 255.0)
        : float3(22.0 / 255.0, 22.0 / 255.0, 28.0 / 255.0);
    float3 glass = mix(blurred, tintColor, clamp(tintOpacity, 0.0, 0.95));

    // Normalized vertical coordinate [0..1] for `.ios-bar-glass::before` top-to-bottom depth
    float ny = clamp((rel.y + halfSize.y) / max(halfSize.y * 2.0, 1.0), 0.0, 1.0);
    if (overLight < 0.5) {
        float topHighlight = smoothstep(0.35, 0.0, ny) * 0.08;
        float lowerShade = smoothstep(0.35, 0.78, ny) * smoothstep(1.0, 0.78, ny) * 0.08;
        float bottomBounce = smoothstep(0.78, 1.0, ny) * 0.04;
        glass += float3(topHighlight + bottomBounce);
        glass *= (1.0 - lowerShade);

        // Subtle inset dark edge depth (`inset 0 0 12px rgba(0,0,0,0.28)`)
        float distIn = max(0.0, -sd);
        float insetShade = exp(-distIn / 6.0) * 0.18;
        glass *= (1.0 - insetShade);
    } else {
        float topHighlight = smoothstep(0.35, 0.0, ny) * 0.22;
        glass = mix(glass, float3(1.0), topHighlight);
    }

    // Crisp 1px 152deg diagonal Apple specular rim (`.ios-bar-glass::after`)
    float distIn = max(0.0, -sd);
    float rimMask = (1.0 - smoothstep(0.75, 1.45, distIn)) * mask;
    if (rimMask > 0.001) {
        float nx = clamp((rel.x + halfSize.x) / max(halfSize.x * 2.0, 1.0), 0.0, 1.0);
        // 152deg linear gradient projection (top-left -> bottom-right diagonal)
        float diag = clamp(nx * 0.47 + ny * 0.88, 0.0, 1.0);

        float rimAlpha;
        if (overLight < 0.5) {
            // Exact stops: 0%:0.56, 26%:0.28, 50%:0.22, 74%:0.28, 100%:0.52
            if (diag < 0.26) {
                rimAlpha = mix(0.56, 0.28, diag / 0.26);
            } else if (diag < 0.50) {
                rimAlpha = mix(0.28, 0.22, (diag - 0.26) / 0.24);
            } else if (diag < 0.74) {
                rimAlpha = mix(0.22, 0.28, (diag - 0.50) / 0.24);
            } else {
                rimAlpha = mix(0.28, 0.52, (diag - 0.74) / 0.26);
            }
            glass = mix(glass, float3(1.0), rimAlpha * rimMask);
        } else {
            rimAlpha = mix(0.92, 0.35, sin(diag * 3.14159265));
            glass = mix(glass, float3(1.0), rimAlpha * rimMask);
        }
    }

    return mix(baseRGB, clamp(glass, 0.0, 1.0), mask);
}

// MARK: - Layer 1 Shader: Frosted Liquid Glass Navbar + Mini-Player Backdrop

[[ stitchable ]] half4 auroraGlassDockBackdrop(
    float2 position,
    SwiftUI::Layer layer,
    float4 navRect,      // (cx, cy, halfW, halfH)
    float4 miniRect,     // (cx, cy, halfW, halfH) — halfW == 0 when hidden
    float barBlur,
    float tintOpacity,
    float saturation,
    float overLight
) {
    // Fast global early-out for the entire upper 75% of the screen -> 0 extra taps!
    float topBound = (miniRect.z > 1.0)
        ? min(navRect.y - navRect.w, miniRect.y - miniRect.w) - 48.0
        : (navRect.y - navRect.w) - 48.0;

    half4 src = layer.sample(position);
    if (position.y < topBound) {
        return src;
    }

    float3 color = float3(src.rgb);

    if (miniRect.z > 1.0) {
        color = shadeFrostedGlassPill(
            layer,
            position,
            miniRect.xy,
            miniRect.zw,
            28.0,
            barBlur,
            tintOpacity,
            saturation,
            overLight,
            color
        );
    }

    if (navRect.z > 1.0) {
        color = shadeFrostedGlassPill(
            layer,
            position,
            navRect.xy,
            navRect.zw,
            navRect.w, // Perfect capsule pill
            barBlur,
            tintOpacity,
            saturation,
            overLight,
            color
        );
    }

    return half4(half3(clamp(color, 0.0, 1.0)), src.a);
}

// MARK: - Layer 3 Shader: Crystal-Clear Snell's Law Liquid Glass Loupe (Exact liquid-nav 1:1 Port)

[[ stitchable ]] half4 auroraLiquidLoupe(
    float2 position,
    SwiftUI::Layer layer,
    float2 loupeCenter,
    float2 loupeScale,
    float bezelPercent,
    float refraction,
    float chromatic,
    float morph,
    float overLight
) {
    half4 src = layer.sample(position);
    if (morph <= 0.002) {
        return src;
    }

    float sx = max(loupeScale.x, 0.05);
    float sy = max(loupeScale.y, 0.05);

    // Quick bounding-box reject (canonical 114x80 capsule + 36pt drop shadow margin)
    float2 rel = position - loupeCenter;
    if (abs(rel.x) > 57.0 * sx + 38.0 || abs(rel.y) > 40.0 * sy + 46.0) {
        return src;
    }

    // Transform into exact canonical 114x80 capsule space matching generateLiquidLoupeMap()
    float2 p = float2(rel.x / sx, rel.y / sy);
    const float halfW = 57.0;
    const float halfH = 40.0;
    const float radius = 40.0;
    const float innerHalfW = 17.0; // halfW - radius

    float qx = max(abs(p.x) - innerHalfW, 0.0);
    float distFromSpine = length(float2(qx, p.y));
    float signedDist = distFromSpine - radius; // <= 0 inside capsule

    float3 baseRGB = float3(src.rgb);

    // Outside capsule: soft iOS drop shadow (`0 14 34 black 0.42`, `0 2 10 black 0.24`)
    if (signedDist > 0.75) {
        float2 pFar = float2(rel.x / sx, (rel.y - 12.0) / sy);
        float qFar = max(abs(pFar.x) - innerHalfW, 0.0);
        float sdFar = length(float2(qFar, pFar.y)) - radius;

        float2 pNear = float2(rel.x / sx, (rel.y - 2.0) / sy);
        float qNear = max(abs(pNear.x) - innerHalfW, 0.0);
        float sdNear = length(float2(qNear, pNear.y)) - radius;

        float sFar = exp(-max(sdFar, 0.0) / 14.0) * 0.36;
        float sNear = exp(-max(sdNear, 0.0) / 4.5) * 0.20;
        float shadow = clamp((sFar + sNear) * morph, 0.0, 0.55);
        return half4(half3(baseRGB * (1.0 - shadow)), src.a);
    }

    // Exact Snell's Law bezel refraction from liquid-nav/src/App.tsx lines 80-112:
    // - Flat center dome (distFromEdge >= bezelPx): ZERO distortion, ZERO RGB fringe (razor-sharp icons & text!)
    // - Curved outer bezel (distFromEdge < bezelPx): wallCurve = pow(t, 1.35) * min(1, distFromEdge / 1.25)
    float distFromEdge = max(0.0, -signedDist);
    float bezelPx = max(6.0, radius * (bezelPercent / 100.0));

    float dx = 0.0;
    float dy = 0.0;

    if (distFromEdge < bezelPx) {
        float t = 1.0 - (distFromEdge / bezelPx);
        float wallCurve = pow(clamp(t, 0.0, 1.0), 1.35) * min(1.0, distFromEdge / 1.25);

        if (distFromSpine > 0.0001) {
            float signX = (p.x > 0.0) ? 1.0 : ((p.x < 0.0) ? -1.0 : 0.0);
            float outX = (signX * qx) / distFromSpine;
            float outY = p.y / distFromSpine;
            // Convex outward-bending magnification (-outX, -outY)
            dx = -outX * wallCurve;
            dy = -outY * wallCurve;
        }
    }

    // Exact W3C feDisplacementMap RGB Chromatic Dispersion:
    // XC - 0.5 = 0.5 * dx -> dispR = (refraction + chromatic) * 0.5, dispG = refraction * 0.5, dispB = max(0, refraction - chromatic) * 0.5
    float dispR = (refraction + chromatic) * 0.5;
    float dispG = refraction * 0.5;
    float dispB = max(0.0, refraction - chromatic) * 0.5;

    float2 dir = float2(dx * sx, dy * sy);
    float r = float(layer.sample(position + dir * dispR).r);
    float g = float(layer.sample(position + dir * dispG).g);
    float b = float(layer.sample(position + dir * dispB).b);
    float3 rgb = float3(r, g, b);

    // Exact CSS `.ios-liquid-loupe` optical color grade:
    // `saturate(150%) brightness(1.06) contrast(1.05)`
    rgb = applySaturation(rgb, 1.50);
    rgb *= 1.06;
    rgb = (rgb - 0.5) * 1.05 + 0.5;
    rgb = clamp(rgb, 0.0, 1.0);

    // Exact `.loupe-specular-rim` glows in normalized [0..1] loupe coordinates
    float nx = clamp((p.x + halfW) / (halfW * 2.0), 0.0, 1.0);
    float ny = clamp((p.y + halfH) / (halfH * 2.0), 0.0, 1.0);

    // Top radial white specular glow: radial-gradient(90% 48% at 50% 4%, rgba(255,255,255,0.16) 0%, transparent 60%)
    float2 topDelta = float2((nx - 0.5) / 0.45, (ny - 0.04) / 0.24);
    float topGlow = (1.0 - smoothstep(0.0, 0.60, length(topDelta))) * 0.16;
    rgb = mix(rgb, float3(1.0), topGlow);

    // Bottom cool cyan glow: radial-gradient(85% 42% at 50% 96%, rgba(200,235,255,0.10) 0%, transparent 55%)
    float2 botDelta = float2((nx - 0.5) / 0.425, (ny - 0.96) / 0.21);
    float botGlow = (1.0 - smoothstep(0.0, 0.55, length(botDelta))) * 0.10;
    rgb = mix(rgb, float3(200.0 / 255.0, 235.0 / 255.0, 1.0), botGlow);

    // Subtle inset edge shadow (`inset 0 0 6px rgba(0,0,0,0.18)`)
    float insetDark = exp(-distFromEdge / 3.2) * 0.14;
    rgb *= (1.0 - insetDark);

    // Crisp 1px 145deg specular glass rim (`.loupe-specular-rim::after`):
    // Exact stops: 0%:0.78, 26%:0.42, 50%:0.32, 74%:0.44, 100%:0.74
    float edgeMask = 1.0 - smoothstep(-0.75, 0.75, signedDist);
    float rimMask = (1.0 - smoothstep(0.75, 1.45, distFromEdge)) * edgeMask;
    if (rimMask > 0.001) {
        float diag = clamp(nx * 0.57 + ny * 0.82, 0.0, 1.0);
        float rimAlpha;
        if (diag < 0.26) {
            rimAlpha = mix(0.78, 0.42, diag / 0.26);
        } else if (diag < 0.50) {
            rimAlpha = mix(0.42, 0.32, (diag - 0.26) / 0.24);
        } else if (diag < 0.74) {
            rimAlpha = mix(0.32, 0.44, (diag - 0.50) / 0.24);
        } else {
            rimAlpha = mix(0.44, 0.74, (diag - 0.74) / 0.26);
        }
        if (overLight > 0.5) {
            rimAlpha = min(0.95, rimAlpha * 1.15);
        }
        rgb = mix(rgb, float3(1.0), rimAlpha * rimMask);
    }

    float finalAlpha = clamp(edgeMask * morph, 0.0, 1.0);
    float3 outRGB = mix(baseRGB, clamp(rgb, 0.0, 1.0), finalAlpha);
    return half4(half3(outRGB), src.a);
}
