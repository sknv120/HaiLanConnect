#version 460 core
#include <flutter/runtime_effect.glsl>

precision highp float;

// Float slots 0..1: patch top-left origin in canvas dp
uniform vec2 uOrigin;

// Float slots 2..3: patch width & height in canvas dp
uniform vec2 uSize;

// Float slots 4..7: [growth (0..1), timeSec, opacity (0..1), mirrorCode (0=TL, 1=TR, 2=BL, 3=BR)]
uniform vec4 uParams;

// Float slots 8..11: cool ice-blue base tint [r, g, b, isDark (0 or 1)]
uniform vec4 uIceBlue;

// Float slots 12..15: frost crystal highlight tint [r, g, b, sparkleBoost]
uniform vec4 uIceWhite;

// Float slots 16..31: up to 4 active warm-finger melt spots [x_dp, y_dp, radius_dp, strength (0..1)]
uniform vec4 uTouch0;
uniform vec4 uTouch1;
uniform vec4 uTouch2;
uniform vec4 uTouch3;

// Sampler 0: procedurally baked RGB frost data texture
// R = soft rime + fine feathered frost plume density, G = growth order (0..1), B = crystal facet
uniform sampler2D uFrost;

out vec4 fragColor;

float hash21(vec2 p) {
  p = fract(p * vec2(127.1, 311.7));
  p += dot(p, p + 34.5);
  return fract(p.x * p.y);
}

float valueNoise(vec2 p) {
  vec2 i = floor(p);
  vec2 f = fract(p);
  vec2 u = f * f * (3.0 - 2.0 * f);
  float a = hash21(i);
  float b = hash21(i + vec2(1.0, 0.0));
  float c = hash21(i + vec2(0.0, 1.0));
  float d = hash21(i + vec2(1.0, 1.0));
  return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float frostGrain(vec2 p) {
  float n = 0.0;
  n += 0.52 * valueNoise(p * 7.5);
  n += 0.30 * valueNoise(p * 17.0 + vec2(5.2, 1.3));
  n += 0.18 * valueNoise(p * 37.0 + vec2(9.1, 4.7));
  return n;
}

float computeHeat(vec2 fragPos, vec4 touchSpot) {
  if (touchSpot.w <= 0.001 || touchSpot.z <= 1.0) return 0.0;
  float d = distance(fragPos, touchSpot.xy);
  float h = 1.0 - smoothstep(touchSpot.z * 0.25, touchSpot.z, d);
  return h * touchSpot.w;
}

void main() {
  vec2 fragPos = FlutterFragCoord().xy;
  vec2 safeSize = max(uSize, vec2(1.0));
  vec2 uv = clamp((fragPos - uOrigin) / safeSize, vec2(0.0), vec2(1.0));

  float code = uParams.w;
  if (code > 0.5 && code < 1.5) {
    uv.x = 1.0 - uv.x;
  } else if (code >= 1.5 && code < 2.5) {
    uv.y = 1.0 - uv.y;
  } else if (code >= 2.5) {
    uv = vec2(1.0) - uv;
  }

  float growth = clamp(uParams.x, 0.0, 1.0);
  float timeSec = uParams.y;
  float opacity = clamp(uParams.z, 0.0, 1.0);
  float isDark = uIceBlue.w;

  // Concave corner & bezel distance field so frost hugs the outer frame without crossing titles/icons
  float radial = length(uv * vec2(1.05, 1.12));
  float edgeHug = min(uv.x * 1.45, uv.y * 1.45);
  float grain = frostGrain(uv + vec2(code * 1.37, code * 0.61));
  float fineCrystal = valueNoise(uv * 54.0 + vec2(grain * 2.2));

  // Sample procedural feathered frost plumes from baked texture
  vec3 tex = texture(uFrost, uv).rgb;
  float plumeDensity = tex.r;
  float plumeOrder = tex.g;
  float plumeFacet = tex.b;

  // Organic creeping ice front perturbed by fractal frost grain
  float frontCoord = clamp(mix(radial, edgeHug, 0.38) - (grain - 0.5) * 0.34, 0.0, 1.2);
  float growLimit = 0.22 + growth * 0.68;
  float iceSheet = (1.0 - smoothstep(growLimit - 0.34, growLimit + 0.05, frontCoord));

  // Crisp frost-front rim band where tiny crystalline needles catch light
  float crystalRim = smoothstep(growLimit - 0.20, growLimit - 0.04, frontCoord)
      * (1.0 - smoothstep(growLimit - 0.04, growLimit + 0.08, frontCoord))
      * smoothstep(0.36, 0.80, grain);

  // Combine translucent frosted rime sheet + delicate feathered plumes + micro-ice grain
  float plumeMask = 1.0 - smoothstep(growth - 0.12, growth + 0.08, plumeOrder);
  float featherLayer = plumeDensity * plumeMask * (0.48 + 0.52 * grain);

  // Strict outer patch fade so no rectangular border is ever visible
  float patchFade = (1.0 - smoothstep(0.68, 0.99, uv.x)) * (1.0 - smoothstep(0.68, 0.99, uv.y));
  float rimeBody = iceSheet * (0.34 + 0.44 * grain + 0.22 * fineCrystal);
  float density = clamp((rimeBody * 0.78 + featherLayer * 0.52 + crystalRim * 0.46) * patchFade, 0.0, 1.0);

  // Warm-finger melting around up to 4 active touch spots
  float melt = 0.0;
  melt = max(melt, computeHeat(fragPos, uTouch0));
  melt = max(melt, computeHeat(fragPos, uTouch1));
  melt = max(melt, computeHeat(fragPos, uTouch2));
  melt = max(melt, computeHeat(fragPos, uTouch3));
  melt = clamp(melt, 0.0, 1.0);

  float meltRim = smoothstep(0.16, 0.52, melt) * (1.0 - smoothstep(0.52, 0.92, melt)) * density;
  float alpha = clamp(density * (1.0 - melt * 0.96) * opacity, 0.0, 0.88);

  // Delicate multi-phase ice crystal glints
  float sparkleMask = smoothstep(0.66, 0.92, fineCrystal) * max(plumeFacet, crystalRim);
  float glint = pow(max(0.0, sin(timeSec * 1.1 + grain * 24.0 + uv.x * 16.0)), 14.0);
  float sparkle = sparkleMask * glint * uIceWhite.w * (1.0 - melt);

  // Layered icy glass shading: deeper cool ice blue in thick frost core, crisp snow-white ridges
  float ridge = clamp(crystalRim * 0.75 + plumeFacet * 0.48 + fineCrystal * 0.24, 0.0, 1.0);
  vec3 color = mix(uIceBlue.rgb, uIceWhite.rgb, ridge);
  if (isDark < 0.5) {
    // Light mode: slightly cooler glacier tint so frost reads unmistakably against bright pages
    color = mix(uIceBlue.rgb * 0.88, uIceWhite.rgb, ridge * 0.62);
  }
  color += uIceWhite.rgb * (sparkle * 0.52 + meltRim * 0.28);
  color = clamp(color, vec3(0.0), vec3(1.0));

  float outAlpha = alpha * step(0.004, alpha);
  fragColor = vec4(color * outAlpha, outAlpha);
}
