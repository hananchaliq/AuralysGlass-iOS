#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

static inline float3 applySaturation(float3 rgb, float sat) {
    float luma = dot(rgb, float3(0.2126, 0.7152, 0.0722));
    return mix(float3(luma), rgb, sat);
}

// Smooth 3-tap optical dispersion sample along the refraction tangent on curved bevels
// so thin 1px navbar rims refract into silky continuous prism bands instead of discrete aliased hairlines,
// while the flat center dome (`wallCurve == 0`) uses 1 crisp tap with zero blur.
static inline half4 sampleDispersed(SwiftUI::Layer layer, float2 pos, float2 dir, float disp, float wallCurve) {
    float2 p0 = pos + dir * disp;
    if (wallCurve <= 0.02 || disp <= 0.25) {
        return layer.sample(p0);
    }
    float spread = clamp(wallCurve * 1.15, 0.25, 1.35);
    half4 c0 = layer.sample(p0) * 0.50h;
    half4 c1 = layer.sample(pos + dir * (disp - spread)) * 0.25h;
    half4 c2 = layer.sample(pos + dir * (disp + spread)) * 0.25h;
    return c0 + c1 + c2;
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

    // Quick bounding-box reject (canonical 114x80 capsule + drop shadow margin)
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

    // Outside capsule: soft grounded drop shadow (`0 14 34 black 0.42`, `0 2 10 black 0.24`)
    if (signedDist > 0.75) {
        float2 pFar = float2(rel.x / sx, (rel.y - 10.0) / sy);
        float qFar = max(abs(pFar.x) - innerHalfW, 0.0);
        float sdFar = length(float2(qFar, pFar.y)) - radius;

        float2 pNear = float2(rel.x / sx, (rel.y - 2.0) / sy);
        float qNear = max(abs(pNear.x) - innerHalfW, 0.0);
        float sdNear = length(float2(qNear, pNear.y)) - radius;

        float sFar = exp(-max(sdFar, 0.0) / 11.0) * 0.26;
        float sNear = exp(-max(sdNear, 0.0) / 4.0) * 0.14;
        float shadowA = clamp((sFar + sNear) * morph, 0.0, 0.40);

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
    float wallCurve = 0.0;

    if (distFromEdge < bezelPx) {
        float t = 1.0 - (distFromEdge / bezelPx);
        wallCurve = pow(clamp(t, 0.0, 1.0), 1.35) * min(1.0, distFromEdge / 1.25);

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
    float dispR = (refraction + chromatic) * 0.5;
    float dispG = refraction * 0.5;
    float dispB = max(0.0, refraction - chromatic) * 0.5;

    float2 dir = float2(dx * sx, dy * sy);
    half4 sR = sampleDispersed(layer, position, dir, dispR, wallCurve);
    half4 sG = sampleDispersed(layer, position, dir, dispG, wallCurve);
    half4 sB = sampleDispersed(layer, position, dir, dispB, wallCurve);

    float3 premulRGB = float3(float(sR.r), float(sG.g), float(sB.b));
    float refA = clamp(max(float(sG.a), max(float(sR.a), float(sB.a))), 0.0, 1.0);

    // Exact CSS optical color grade (`saturate(150%) brightness(1.06) contrast(1.05)`)
    float3 straightRGB = (refA > 0.002) ? clamp(premulRGB / refA, 0.0, 1.0) : float3(0.0);
    if (refA > 0.002) {
        straightRGB = applySaturation(straightRGB, 1.50);
        straightRGB *= 1.06;
        straightRGB = (straightRGB - 0.5) * 1.05 + 0.5;
        straightRGB = clamp(straightRGB, 0.0, 1.0);
    }
    float3 lensPremul = straightRGB * refA;
    float lensA = refA;

    // Subtle crystal-glass volume sheen + `.loupe-specular-rim` glows matching Screenshot #2
    float nx = clamp((p.x + halfW) / (halfW * 2.0), 0.0, 1.0);
    float ny = clamp((p.y + halfH) / (halfH * 2.0), 0.0, 1.0);

    // Gentle transparent glass body highlight (`rgba(255,255,255,0.05)`) so the overflowing dome reads like real glass
    float bodyTintA = (overLight > 0.5) ? 0.12 : 0.05;
    lensPremul = float3(1.0) * bodyTintA + lensPremul * (1.0 - bodyTintA);
    lensA = bodyTintA + lensA * (1.0 - bodyTintA);

    // Top radial white specular glow
    float2 topDelta = float2((nx - 0.5) / 0.46, (ny - 0.04) / 0.25);
    float topGlow = (1.0 - smoothstep(0.0, 0.62, length(topDelta))) * 0.13;
    lensPremul = float3(1.0) * topGlow + lensPremul * (1.0 - topGlow);
    lensA = topGlow + lensA * (1.0 - topGlow);

    // Bottom cool cyan optical bounce
    float2 botDelta = float2((nx - 0.5) / 0.43, (ny - 0.96) / 0.22);
    float botGlow = (1.0 - smoothstep(0.0, 0.56, length(botDelta))) * 0.09;
    float3 cyanTint = float3(196.0 / 255.0, 232.0 / 255.0, 1.0);
    lensPremul = cyanTint * botGlow + lensPremul * (1.0 - botGlow);
    lensA = botGlow + lensA * (1.0 - botGlow);

    // Subtle curved bevel caustic reflection along the glass wall
    if (wallCurve > 0.01) {
        float bevelSheen = wallCurve * 0.08;
        lensPremul = float3(0.92, 0.97, 1.0) * bevelSheen + lensPremul * (1.0 - bevelSheen);
        lensA = bevelSheen + lensA * (1.0 - bevelSheen);
    }

    // Subtle inset edge depth (`inset 0 0 6px rgba(0,0,0,0.18)`)
    float insetDark = exp(-distFromEdge / 3.2) * 0.14;
    lensPremul *= (1.0 - insetDark);

    // Refined translucent 1px 145deg Apple specular rim (calm glass edge matching Screenshot #2!)
    float edgeMask = 1.0 - smoothstep(-0.65, 0.65, signedDist);
    float rimMask = (1.0 - smoothstep(0.45, 1.15, distFromEdge)) * edgeMask;
    if (rimMask > 0.001) {
        float diag = clamp(nx * 0.57 + ny * 0.82, 0.0, 1.0);
        float rimAlpha;
        if (diag < 0.26) {
            rimAlpha = mix(0.56, 0.28, diag / 0.26);
        } else if (diag < 0.50) {
            rimAlpha = mix(0.28, 0.18, (diag - 0.26) / 0.24);
        } else if (diag < 0.74) {
            rimAlpha = mix(0.18, 0.28, (diag - 0.50) / 0.24);
        } else {
            rimAlpha = mix(0.28, 0.52, (diag - 0.74) / 0.26);
        }
        if (overLight > 0.5) {
            rimAlpha = min(0.88, rimAlpha * 1.25);
        }
        float ra = rimAlpha * rimMask;
        lensPremul = float3(1.0) * ra + lensPremul * (1.0 - ra);
        lensA = ra + lensA * (1.0 - ra);
    }

    float blend = clamp(edgeMask * morph, 0.0, 1.0);
    float3 outPremul = mix(float3(src.rgb), clamp(lensPremul, 0.0, 1.0), blend);
    float outAlpha = mix(float(src.a), clamp(lensA, 0.0, 1.0), blend);

    return half4(half3(outPremul), half(outAlpha));
}
