#version 460 core
#include <flutter/runtime_effect.glsl>

precision highp float;

// Float slots 0..1: patch top-left origin in canvas dp
uniform vec2 uOrigin;

// Float slots 2..3: patch width & height in canvas dp
uniform vec2 uSize;

// Float slots 4..7: [growth (0..1), timeSec, opacity (0..1), mirrorCode (0=TL, 1=TR, 2=BL, 3=BR)]
uniform vec4 uParams;

// Float slots 8..11: cold-blue crystal base & shadow tint [r, g, b, isDark (0 or 1)]
uniform vec4 uIceBlue;

// Float slots 12..15: crisp frost highlight color [r, g, b, sparkleBoost]
uniform vec4 uIceWhite;

// Float slots 16..31: up to 4 active warm-finger melt spots [x_dp, y_dp, radius_dp, strength (0..1)]
uniform vec4 uTouch0;
uniform vec4 uTouch1;
uniform vec4 uTouch2;
uniform vec4 uTouch3;

// Sampler 0: procedurally baked RGB frost data texture
// R = dendritic branch & ice veil density, G = root-to-tip growth order (0..1), B = crystal facet highlight
uniform sampler2D uFrost;

out vec4 fragColor;

float computeHeat(vec2 fragPos, vec4 touchSpot) {
  if (touchSpot.w <= 0.001 || touchSpot.z <= 1.0) return 0.0;
  float d = distance(fragPos, touchSpot.xy);
  float inner = touchSpot.z * 0.28;
  float h = 1.0 - smoothstep(inner, touchSpot.z, d);
  return h * touchSpot.w;
}

void main() {
  vec2 fragPos = FlutterFragCoord().xy;
  vec2 safeSize = max(uSize, vec2(1.0));
  vec2 uv = clamp((fragPos - uOrigin) / safeSize, vec2(0.0), vec2(1.0));

  float code = uParams.w;
  if (code > 0.5 && code < 1.5) {
    // Top-right: mirror X
    uv.x = 1.0 - uv.x;
  } else if (code >= 1.5 && code < 2.5) {
    // Bottom-left: mirror Y
    uv.y = 1.0 - uv.y;
  } else if (code >= 2.5) {
    // Bottom-right: mirror X & Y
    uv = vec2(1.0) - uv;
  }

  vec3 data = texture(uFrost, uv).rgb;
  float rawDensity = data.r;
  float order = data.g;
  float facet = data.b;

  float growth = clamp(uParams.x, 0.0, 1.0);
  float timeSec = uParams.y;
  float opacity = clamp(uParams.z, 0.0, 1.0);
  float isDark = uIceBlue.w;

  // Root-to-tip crystalline advance: corner base forms first, fern branches creep outward
  float growthMask = 1.0 - smoothstep(growth - 0.08, growth + 0.06, order);

  // Soft outer fade so patch boundaries never show a hard rectangular edge
  float edgeFadeX = 1.0 - smoothstep(0.76, 1.0, uv.x);
  float edgeFadeY = 1.0 - smoothstep(0.76, 1.0, uv.y);
  float cornerReach = 1.0 - smoothstep(0.72, 1.06, length(uv * vec2(0.96, 1.04)));
  float edgeMask = edgeFadeX * edgeFadeY * clamp(cornerReach + 0.28, 0.0, 1.0);

  // Thin crystalline ice glaze hugging the corner/edges under the frost ferns
  float cornerGlaze = (1.0 - smoothstep(0.0, 0.62, length(uv))) * growth * (isDark > 0.5 ? 0.34 : 0.42);
  float density = max(rawDensity * growthMask, cornerGlaze * edgeMask);

  // Warm-finger melting around up to 4 active touch spots
  float melt = 0.0;
  melt = max(melt, computeHeat(fragPos, uTouch0));
  melt = max(melt, computeHeat(fragPos, uTouch1));
  melt = max(melt, computeHeat(fragPos, uTouch2));
  melt = max(melt, computeHeat(fragPos, uTouch3));
  melt = clamp(melt, 0.0, 1.0);

  // Subtle icy wet rim right around melting zone boundary
  float meltRim = smoothstep(0.18, 0.55, melt) * (1.0 - smoothstep(0.55, 0.92, melt)) * density;

  float effectiveDensity = density * edgeMask * (1.0 - melt * 0.96);
  float alpha = clamp(effectiveDensity * opacity, 0.0, 0.94);
  if (alpha <= 0.004) {
    fragColor = vec4(0.0);
    return;
  }

  // Multi-phase delicate crystal facet glints
  float phaseA = sin(timeSec * 1.15 + order * 37.0 + uv.x * 19.0);
  float phaseB = sin(timeSec * 0.78 - order * 29.0 + uv.y * 23.0);
  float sparkle = facet * (pow(max(0.0, phaseA), 14.0) * 0.75 + pow(max(0.0, phaseB), 16.0) * 0.55)
      * uIceWhite.w * (1.0 - melt);

  // In light mode, keep frost edges distinctly cool ice-blue so white branches pop clearly
  float rimFactor = smoothstep(0.10, 0.44, rawDensity) * (1.0 - smoothstep(0.44, 0.85, rawDensity));
  vec3 baseColor = mix(uIceBlue.rgb, uIceWhite.rgb, clamp(facet * 0.82 + rawDensity * 0.25, 0.0, 1.0));
  if (isDark < 0.5) {
    baseColor = mix(baseColor, uIceBlue.rgb * 0.86, rimFactor * 0.48);
  } else {
    baseColor = mix(baseColor, uIceWhite.rgb, rimFactor * 0.20);
  }
  baseColor += uIceWhite.rgb * (sparkle * 0.42 + meltRim * 0.26);
  baseColor = clamp(baseColor, vec3(0.0), vec3(1.0));

  fragColor = vec4(baseColor * alpha, alpha);
}
