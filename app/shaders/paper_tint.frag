#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform vec3 uPaperColor;
uniform vec3 uInkColor;
uniform float uDarkMode;
uniform sampler2D uTexture;

out vec4 fragColor;

void main() {
    vec2 uv = FlutterFragCoord().xy / uSize;
    vec4 src = texture(uTexture, uv);
    vec3 rgb = src.rgb;

    float maxC = max(rgb.r, max(rgb.g, rgb.b));
    float minC = min(rgb.r, min(rgb.g, rgb.b));
    float chroma = maxC - minC;
    float lum = dot(rgb, vec3(0.2126, 0.7152, 0.0722));

    // Neutral mask: 1.0 for white paper, black text & grayscale equations;
    // 0.0 for colored charts, heatmaps, photos & Prussian semantic ink/highlights.
    float neutralMask = 1.0 - smoothstep(0.04, 0.16, chroma);

    // Map grayscale [0..1] smoothly from ink color -> paper color.
    vec3 tintedNeutral = mix(uInkColor, uPaperColor, smoothstep(0.04, 0.96, lum));

    // Preserve true hues on colored figures while harmonizing brightness with the sheet.
    vec3 protectedColor;
    if (uDarkMode > 0.5) {
        // Prussian Blossom soft-knee highlight compression (prevents dazzling patches on dark paper).
        float knee = 0.68;
        float ceiling = 0.88;
        float compLum = lum;
        if (lum > knee) {
            float t = (lum - knee) / max(1.0 - knee, 0.001);
            compLum = knee + (ceiling - knee) * (1.0 - exp(-2.2 * t));
        }
        float scale = (lum > 0.001) ? (compLum / lum) : 1.0;
        protectedColor = clamp(rgb * scale, 0.0, 1.0);
        // Gentle cyanotype shadow harmony for low-chroma colored fringes
        protectedColor = mix(protectedColor, uPaperColor, 0.06 * (1.0 - chroma));
    } else {
        // Warm archival paper glaze over light-mode figures without distorting hue.
        vec3 warmGlaze = rgb * mix(vec3(1.0), uPaperColor / vec3(0.97), 0.50);
        protectedColor = clamp(warmGlaze, 0.0, 1.0);
    }

    vec3 outRgb = mix(protectedColor, tintedNeutral, neutralMask);
    fragColor = vec4(outRgb, src.a);
}
