#version 460 core
#include <flutter/runtime_effect.glsl>

// ============================================================================
// Shuichi Liquid Glass Fragment Shader v4.5
//   - Single-pass pure ImageFilter.shader (zero ImageFilter.compose flash)
//   - 32-Tap Gaussian-Weighted Golden-Angle Vogel Spiral Blur (creamy frost,
//     zero ghosting up to 24px physical radius)
//   - Exact 3D Raised Crystal Bevel: convex circle-map refraction + luminous
//     inner caustic + crisp dark outer meniscus + opposing 45° Fresnel rim
//   - Clean corner-only micro-dispersion (0 on center text axes)
// ============================================================================

// [0..1] Auto-populated by Flutter Impeller ImageFilter.shader
uniform vec2 u_size;
// [2..3] Root window physical pixel size (FlutterView.physicalSize)
uniform vec2 u_screenSize;
// [4..7] Widget global bounding rect in physical px: (left, top, width, height)
uniform vec4 u_rect;
// [8..11] Corner radii in physical px: (topLeft, topRight, bottomRight, bottomLeft)
uniform vec4 u_radii;
// [12..15] Lens: (refractionHeight, refractionAmount[neg=convex], depthEffect, chromaticStrength)
uniform vec4 u_lens;
// [16..19] Optics: (blurRadius, saturation, brightness, highlightStyle[0=Specular,1=Ambient,2=Plain])
uniform vec4 u_optics;
// [20..23] Translucent surface tint color (r, g, b, a)
uniform vec4 u_tint;
// [24..27] Specular highlight: (angleRad, falloff, alpha, strokeWidthPx)
uniform vec4 u_highlight;
// [28..31] Specular highlight base color (r, g, b, a)
uniform vec4 u_highlightColor;
// [32..35] Interactive touch highlight: (localPosX, localPosY, pressProgress, radiusPx)
uniform vec4 u_press;

// [sampler 0] Auto-bound by Flutter Impeller ImageFilter.shader
uniform sampler2D u_texture_input;

out vec4 frag_color;

vec2 safeSign(vec2 v) {
    return vec2(v.x >= 0.0 ? 1.0 : -1.0, v.y >= 0.0 ? 1.0 : -1.0);
}

float radiusAt(vec2 centeredCoord, vec4 radii) {
    if (centeredCoord.x >= 0.0) {
        if (centeredCoord.y <= 0.0) return radii.y;
        else return radii.z;
    } else {
        if (centeredCoord.y <= 0.0) return radii.x;
        else return radii.w;
    }
}

float sdRoundedRect(vec2 coord, vec2 halfSize, float radius) {
    vec2 cornerCoord = abs(coord) - (halfSize - vec2(radius));
    float outside = length(max(cornerCoord, 0.0)) - radius;
    float inside = min(max(cornerCoord.x, cornerCoord.y), 0.0);
    return outside + inside;
}

vec2 gradSdRoundedRect(vec2 coord, vec2 halfSize, float radius) {
    vec2 cornerCoord = abs(coord) - (halfSize - vec2(radius));
    if (cornerCoord.x >= 0.0 || cornerCoord.y >= 0.0) {
        vec2 posCorner = max(cornerCoord, 0.0);
        float len = length(posCorner);
        if (len > 0.0001) {
            return safeSign(coord) * (posCorner / len);
        }
        return normalize(safeSign(coord));
    } else {
        float gradX = step(cornerCoord.y, cornerCoord.x);
        return safeSign(coord) * vec2(gradX, 1.0 - gradX);
    }
}

float circleMap(float x) {
    float c = clamp(x, 0.0, 0.999);
    return 1.0 - sqrt(1.0 - c * c);
}

vec4 sampleBackdrop(vec2 samplePx) {
    vec2 safeSize = max(u_size, vec2(1.0));
    vec2 uv = clamp(samplePx / safeSize, vec2(0.0005), vec2(0.9995));
    #ifdef IMPELLER_TARGET_OPENGLES
    uv.y = 1.0 - uv.y;
    #endif
    return texture(u_texture_input, uv);
}

// 32-tap Gaussian-weighted Golden-Angle Vogel Spiral blur:
// Creamy smooth frosted glass with zero rotational ring ghosting!
vec4 sampleVogelBlur(vec2 centerPx, float radius) {
    if (radius <= 0.35) {
        return sampleBackdrop(centerPx);
    }
    float rMax = min(radius, 24.0);
    vec4 acc = sampleBackdrop(centerPx) * 1.0;
    float totalW = 1.0;

    const float goldenAngle = 2.39996323;
    for (int i = 0; i < 32; i++) {
        float fi = float(i);
        float frac = (fi + 0.5) / 32.0;
        float rNorm = sqrt(frac);
        float theta = fi * goldenAngle;
        vec2 off = vec2(cos(theta), sin(theta)) * (rNorm * rMax);
        float w = exp(-2.10 * frac);
        acc += sampleBackdrop(centerPx + off) * w;
        totalW += w;
    }
    return acc / totalW;
}

vec4 sampleDispersed(vec2 refractedPx, vec2 dispersedOffset, float blurRadius) {
    vec4 color = vec4(0.0);

    vec4 red = sampleBackdrop(refractedPx + dispersedOffset);
    color.r += red.r / 3.5;
    color.a += red.a / 7.0;

    vec4 orange = sampleBackdrop(refractedPx + dispersedOffset * (2.0 / 3.0));
    color.r += orange.r / 3.5;
    color.g += orange.g / 7.0;
    color.a += orange.a / 7.0;

    vec4 yellow = sampleBackdrop(refractedPx + dispersedOffset * (1.0 / 3.0));
    color.r += yellow.r / 3.5;
    color.g += yellow.g / 3.5;
    color.a += yellow.a / 7.0;

    vec4 green = blurRadius > 0.35
        ? sampleVogelBlur(refractedPx, blurRadius * 0.55)
        : sampleBackdrop(refractedPx);
    color.g += green.g / 3.5;
    color.a += green.a / 7.0;

    vec4 cyan = sampleBackdrop(refractedPx - dispersedOffset * (1.0 / 3.0));
    color.g += cyan.g / 3.5;
    color.b += cyan.b / 3.0;
    color.a += cyan.a / 7.0;

    vec4 blue = sampleBackdrop(refractedPx - dispersedOffset * (2.0 / 3.0));
    color.b += blue.b / 3.0;
    color.a += blue.a / 7.0;

    vec4 purple = sampleBackdrop(refractedPx - dispersedOffset);
    color.r += purple.r / 7.0;
    color.b += purple.b / 3.0;
    color.a += purple.a / 7.0;

    return color;
}

void main() {
    vec2 coord = FlutterFragCoord().xy;
    vec2 widgetSize = max(u_rect.zw, vec2(1.0));
    vec2 halfSize = widgetSize * 0.5;

    bool isFullSurface =
        (u_size.x > widgetSize.x + 12.0) ||
        (u_size.y > widgetSize.y + 12.0);

    vec2 localCoord = isFullSurface
        ? (coord - u_rect.xy)
        : (coord - (u_size - widgetSize) * 0.5);
    vec2 centeredCoord = localCoord - halfSize;

    float minHalf = max(min(halfSize.x, halfSize.y), 1.0);
    vec4 clampedRadii = min(u_radii, vec4(minHalf));
    float radius = radiusAt(centeredCoord, clampedRadii);
    float sd = sdRoundedRect(centeredCoord, halfSize, radius);

    float refractionHeight = min(u_lens.x, minHalf * 0.78);
    float refractionAmount = u_lens.y;
    float depthEffect = u_lens.z;
    float chromaticStrength = u_lens.w;
    float blurRadius = u_optics.x;

    float gradRadius = min(radius * 1.5, minHalf);
    vec2 sdfGrad = gradSdRoundedRect(centeredCoord, halfSize, gradRadius);

    vec4 baseColor;
    if (refractionHeight > 0.5 && abs(refractionAmount) > 0.1 && -sd < refractionHeight) {
        float clampedSd = min(sd, 0.0);
        float rimT = clamp(1.0 - (-clampedSd) / refractionHeight, 0.0, 1.0);
        float d = circleMap(rimT) * refractionAmount;

        vec2 grad = sdfGrad;
        if (depthEffect > 0.01) {
            vec2 radial = length(centeredCoord) > 0.001
                ? normalize(centeredCoord)
                : vec2(0.0);
            vec2 combined = sdfGrad + (depthEffect * 0.45) * radial;
            if (length(combined) > 0.001) {
                grad = normalize(combined);
            }
        }

        vec2 refractedCoord = coord + d * grad;

        if (chromaticStrength > 0.01) {
            float denom = max(halfSize.x * halfSize.y, 1.0);
            float cornerFactor = (centeredCoord.x * centeredCoord.y) / denom;
            float dispIntensity = chromaticStrength * cornerFactor * (0.25 + 0.75 * rimT * rimT);
            vec2 dispersedOffset = clamp(d * grad * dispIntensity, vec2(-4.2), vec2(4.2));
            if (dot(dispersedOffset, dispersedOffset) > 0.08) {
                baseColor = sampleDispersed(refractedCoord, dispersedOffset, blurRadius);
            } else {
                baseColor = sampleVogelBlur(refractedCoord, blurRadius);
            }
        } else {
            baseColor = sampleVogelBlur(refractedCoord, blurRadius);
        }
    } else {
        baseColor = sampleVogelBlur(coord, blurRadius);
    }

    // 1. Vibrancy (Rec.709 saturation boost) + gentle brightness lift
    vec3 rgb = baseColor.rgb;
    float sat = u_optics.y;
    float brightness = u_optics.z;
    float luma = dot(rgb, vec3(0.213, 0.715, 0.072));
    rgb = mix(vec3(luma), rgb, sat) + vec3(brightness);

    // 2. Translucent tinted glass body (applied BEFORE rim optics so bevel wraps cleanly over tint!)
    rgb = mix(rgb, u_tint.rgb, u_tint.a);

    // 3. Sculpted 3D liquid-glass rim volume (luminous inner caustic + subtle dark outer meniscus)
    if (refractionHeight > 0.5 && -sd < refractionHeight) {
        float rimT = clamp(1.0 - (-sd) / refractionHeight, 0.0, 1.0);
        float caustic = pow(rimT, 2.2) * 0.11;
        float meniscus = smoothstep(0.76, 1.0, rimT) * 0.055;
        rgb = rgb + vec3(caustic) - vec3(meniscus);
    }

    // 4. Interactive pointer bloom (Kyant0 InteractiveHighlight)
    float pressProgress = u_press.z;
    if (pressProgress > 0.001) {
        float glowRadius = max(u_press.w, 1.0);
        float dist = distance(localCoord, u_press.xy);
        float glow = smoothstep(glowRadius, glowRadius * 0.35, dist);
        rgb += vec3(0.03 * pressProgress + 0.12 * pressProgress * glow);
    }

    // 5. Cut-Crystal Rim Highlight (Outer hairline contrast + Opposing 45° Fresnel Specular)
    float hlAlpha = u_highlight.z;
    float hlWidth = u_highlight.w;
    if (hlAlpha > 0.001 && hlWidth > 0.1) {
        float rimDist = -sd;

        // Crisp subtle outer contour edge giving 3D raised glass thickness
        float outerEdge = (1.0 - smoothstep(0.0, hlWidth * 0.85, rimDist)) * step(-1.5, rimDist);
        rgb = mix(rgb, vec3(0.10, 0.20, 0.36), outerEdge * 0.15 * hlAlpha);

        // Luminous inner specular bevel band
        float specMask = (1.0 - smoothstep(hlWidth * 0.52, hlWidth * 1.95, rimDist)) *
                         smoothstep(-0.5, hlWidth * 0.45, rimDist);

        if (specMask > 0.001) {
            float angle = u_highlight.x;
            float falloff = max(u_highlight.y, 0.2);
            vec2 lightDir = vec2(cos(angle), sin(angle));
            float dirDot = dot(sdfGrad, lightDir);
            float style = u_optics.w;

            if (style > 1.5) {
                rgb = mix(rgb, u_highlightColor.rgb, clamp(hlAlpha * specMask * 0.78, 0.0, 0.94));
            } else if (style > 0.5) {
                float intensity = pow(max(abs(dirDot), 0.0001), falloff);
                float t = step(0.0, dirDot);
                vec3 ambColor = mix(vec3(0.10, 0.18, 0.32), vec3(1.0), t);
                float strength = mix(0.24, 0.88, t);
                rgb = mix(rgb, ambColor, clamp(intensity * hlAlpha * specMask * strength, 0.0, 0.95));
            } else {
                float intensity = pow(max(abs(dirDot), 0.0001), falloff);
                float bevel = (0.28 + 0.72 * intensity) * hlAlpha * specMask;
                rgb = mix(rgb, u_highlightColor.rgb, clamp(bevel * 0.94, 0.0, 0.98));
            }
        }
    }

    frag_color = vec4(clamp(rgb, 0.0, 1.0), 1.0);
}
