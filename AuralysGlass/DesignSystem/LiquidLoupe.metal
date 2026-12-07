#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

static inline float3 applySaturation(float3 rgb, float sat) {
    float luma = dot(rgb, float3(0.2126, 0.7152, 0.0722));
    return mix(float3(luma), rgb, sat);
}

static inline float3 unpremultiply(half4 c) {
    float a = float(c.a);
    if (a <= 0.001) {
        return float3(0.0);
    }
    return clamp(float3(c.rgb) / a, 0.0, 1.0);
}

// MARK: - Layer 3 Shader: Crystal-Clear Snell's Law Liquid Glass Loupe (Exact liquid-nav 1:1 Port)
// Runs on the pure-SwiftUI dock container (zero UIKit children -> zero platform-view artifacts).
// Properly preserves premultiplied alpha so the overflowing 114x80 capsule dome stays crystal-clear
// above & below the 62pt bar while refracting the bar rim, icons, and labels with RGB chromatic prism!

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

    // Quick bounding-box reject (canonical 114x80 capsule + 26pt drop shadow margin)
    float2 rel = position - loupeCenter;
    if (abs(rel.x) > 57.0 * sx + 28.0 || abs(rel.y) > 40.0 * sy + 34.0) {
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

    // Outside capsule: subtle premultiplied drop shadow (`0 14 34 black 0.42`, `0 2 10 black 0.24`)
    if (signedDist > 0.75) {
        float2 pFar = float2(rel.x / sx, (rel.y - 10.0) / sy);
        float qFar = max(abs(pFar.x) - innerHalfW, 0.0);
        float sdFar = length(float2(qFar, pFar.y)) - radius;

        float2 pNear = float2(rel.x / sx, (rel.y - 2.0) / sy);
        float qNear = max(abs(pNear.x) - innerHalfW, 0.0);
        float sdNear = length(float2(qNear, pNear.y)) - radius;

        float sFar = exp(-max(sdFar, 0.0) / 11.0) * 0.28;
        float sNear = exp(-max(sdNear, 0.0) / 4.0) * 0.16;
        float shadowA = clamp((sFar + sNear) * morph, 0.0, 0.44);

        // Composite black shadow BEHIND existing source pixels (destination-over)
        float srcA = float(src.a);
        float outA = srcA + shadowA * (1.0 - srcA);
        return half4(src.rgb, half(clamp(outA, 0.0, 1.0)));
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
    // dispR = (refraction + chromatic) * 0.5, dispG = refraction * 0.5, dispB = max(0, refraction - chromatic) * 0.5
    float dispR = (refraction + chromatic) * 0.5;
    float dispG = refraction * 0.5;
    float dispB = max(0.0, refraction - chromatic) * 0.5;

    float2 dir = float2(dx * sx, dy * sy);
    half4 sR = layer.sample(position + dir * dispR);
    half4 sG = layer.sample(position + dir * dispG);
    half4 sB = layer.sample(position + dir * dispB);

    // Preserve premultiplied RGB dispersion across edges (including bar rim & icon edges!)
    float3 premulRGB = float3(float(sR.r), float(sG.g), float(sB.b));
    float refA = clamp(max(float(sG.a), max(float(sR.a), float(sB.a))), 0.0, 1.0);

    // Apply CSS optical color grade (`saturate(150%) brightness(1.06) contrast(1.05)`) in straight-alpha space
    float3 straightRGB = (refA > 0.002) ? clamp(premulRGB / refA, 0.0, 1.0) : float3(0.0);
    if (refA > 0.002) {
        straightRGB = applySaturation(straightRGB, 1.50);
        straightRGB *= 1.06;
        straightRGB = (straightRGB - 0.5) * 1.05 + 0.5;
        straightRGB = clamp(straightRGB, 0.0, 1.0);
    }
    float3 lensPremul = straightRGB * refA;
    float lensA = refA;

    // Exact `.loupe-specular-rim` glows in normalized [0..1] loupe coordinates
    float nx = clamp((p.x + halfW) / (halfW * 2.0), 0.0, 1.0);
    float ny = clamp((p.y + halfH) / (halfH * 2.0), 0.0, 1.0);

    // Subtle glass dome interior sheen (top white radial 0.14 + bottom cool cyan 0.09)
    float2 topDelta = float2((nx - 0.5) / 0.45, (ny - 0.04) / 0.24);
    float topGlow = (1.0 - smoothstep(0.0, 0.60, length(topDelta))) * 0.14;

    float2 botDelta = float2((nx - 0.5) / 0.425, (ny - 0.96) / 0.21);
    float botGlow = (1.0 - smoothstep(0.0, 0.55, length(botDelta))) * 0.09;

    // Source-over composite top white glow
    lensPremul = float3(1.0) * topGlow + lensPremul * (1.0 - topGlow);
    lensA = topGlow + lensA * (1.0 - topGlow);

    // Source-over composite bottom cool cyan glow
    float3 cyanTint = float3(200.0 / 255.0, 235.0 / 255.0, 1.0);
    lensPremul = cyanTint * botGlow + lensPremul * (1.0 - botGlow);
    lensA = botGlow + lensA * (1.0 - botGlow);

    // Subtle inset edge depth (`inset 0 0 6px rgba(0,0,0,0.18)`)
    float insetDark = exp(-distFromEdge / 3.0) * 0.14;
    lensPremul *= (1.0 - insetDark);

    // Crisp 1px 145deg specular glass rim (`.loupe-specular-rim::after`):
    // Exact stops: 0%:0.78, 26%:0.42, 50%:0.32, 74%:0.44, 100%:0.74
    float edgeMask = 1.0 - smoothstep(-0.65, 0.65, signedDist);
    float rimMask = (1.0 - smoothstep(0.55, 1.20, distFromEdge)) * edgeMask;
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
            rimAlpha = min(0.95, rimAlpha * 1.12);
        }
        float ra = rimAlpha * rimMask;
        lensPremul = float3(1.0) * ra + lensPremul * (1.0 - ra);
        lensA = ra + lensA * (1.0 - ra);
    }

    // Smooth morph blend between un-lensed source and refracted liquid loupe
    float blend = clamp(edgeMask * morph, 0.0, 1.0);
    float3 outPremul = mix(float3(src.rgb), clamp(lensPremul, 0.0, 1.0), blend);
    float outAlpha = mix(float(src.a), clamp(lensA, 0.0, 1.0), blend);

    return half4(half3(outPremul), half(outAlpha));
}
