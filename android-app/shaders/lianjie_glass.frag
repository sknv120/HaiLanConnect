#version 460 core
#include <flutter/runtime_effect.glsl>

precision highp float;

// Float slots 0..1: captured backdrop atlas pixel size [atlasW, atlasH]
uniform vec2 uAtlasSize;

// Float slots 2..5: pane rect in canvas local dp [left, top, width, height]
uniform vec4 uRect;

// Float slots 6..9: affine transform from widget-local dp -> atlas texel coords
// texel = uAtlasMap.xy + localDp * uAtlasMap.zw
uniform vec4 uAtlasMap;

// Float slots 10..13: strict texel-center clamp bounds within this pane's atlas slot
// [placeLeft + 0.5, placeTop + 0.5, placeRight - 0.5, placeBottom - 0.5]
uniform vec4 uClamp;

// Float slots 14..17: [cornerRadiusDp, bevelDp, refractionDp, dispersionDp]
// Positive refractionDp = inward circular glass bevel; negative = outward raised lens
uniform vec4 uOptics;

// Float slots 18..21: [saturation, brightness, endShade, unused]
uniform vec4 uLook;

// Float slots 22..25: straight-alpha glass tint [r, g, b, a]
uniform vec4 uTint;

// Sampler 0: captured offscreen backdrop atlas
uniform sampler2D uTexture;

out vec4 fragColor;

const vec3 kLuma = vec3(0.2126, 0.7152, 0.0722);

float sdRoundedBox(vec2 p, vec2 halfSize, float r) {
  vec2 q = abs(p) - halfSize + r;
  return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

vec2 sdRoundedBoxNormal(vec2 p, vec2 halfSize, float r) {
  vec2 q = abs(p) - halfSize + r;
  vec2 n = (q.x > 0.0 && q.y > 0.0)
      ? normalize(q)
      : (q.x > q.y ? vec2(1.0, 0.0) : vec2(0.0, 1.0));
  return n * vec2(p.x < 0.0 ? -1.0 : 1.0, p.y < 0.0 ? -1.0 : 1.0);
}

vec4 sampleAtlas(vec2 localDp) {
  vec2 texel = uAtlasMap.xy + localDp * uAtlasMap.zw;
  vec2 safeTexel = clamp(texel, uClamp.xy, min(uClamp.zw, uAtlasSize - 0.5));
  return texture(uTexture, safeTexel / max(uAtlasSize, vec2(1.0)));
}

void main() {
  vec2 localDp = FlutterFragCoord().xy - uRect.xy;
  vec2 halfSize = max(uRect.zw * 0.5, vec2(1.0));
  vec2 p = localDp - halfSize;

  float halfMinor = max(min(halfSize.x, halfSize.y), 1.0);
  float radius = clamp(uOptics.x, 0.0, halfMinor);
  float bevel = clamp(uOptics.y, 1.0, halfMinor * 0.75);
  float refraction = uOptics.z;
  float dispersion = uOptics.w;

  // Fast interior skip for flat resting panes (1 texture sample, minimal ALU).
  // Account for corner arc sagitta (1 - 1/sqrt(2)) so rounded corners never get clipped.
  bool isLens = refraction < 0.0;
  float cornerExtra = max(radius - bevel, 0.0) * 0.29289322;
  float innerMargin = bevel + cornerExtra + 0.5;
  bool fastInner = !isLens
      && dispersion <= 0.01
      && uLook.z <= 0.001
      && abs(p.x) < max(halfSize.x - innerMargin, 0.0)
      && abs(p.y) < max(halfSize.y - innerMargin, 0.0);

  vec2 shiftDp = vec2(0.0);
  float inset = bevel;
  vec2 normal = vec2(0.0, -1.0);

  if (!fastInner) {
    float dist = sdRoundedBox(p, halfSize, radius);
    inset = max(-dist, 0.0);
    normal = sdRoundedBoxNormal(p, halfSize, radius);

    if (isLens) {
      // Outward-bending raised droplet lens (peaks at bevel, eases smoothly into center)
      float lensBand = smoothstep(0.0, bevel, inset)
          * (1.0 - smoothstep(bevel, halfMinor, inset));
      shiftDp = normal * (-refraction) * lensBand;
    } else if (refraction > 0.0 && inset < bevel) {
      // Circular curved glass lip bending backdrop gracefully along the rim
      float rise = 1.0 - clamp(inset / bevel, 0.0, 1.0);
      float curve = 1.0 - sqrt(max(1.0 - rise * rise, 0.0));
      float depth = min(refraction, halfMinor * 0.72) * curve;
      shiftDp = -normal * depth;
    }
  }

  vec2 sampleDp = localDp + shiftDp;
  vec4 base = sampleAtlas(sampleDp);

  // Subtle chromatic dispersion strictly on magnifying droplet rim, clamped inside atlas slot
  if (!fastInner && dispersion > 0.01 && inset < 10.0) {
    float hold = 6.5;
    float partAmt = (0.6 + 0.4 * abs(normal.y) * max(1.0 - inset / hold, 0.0))
        * (1.0 - smoothstep(hold, 10.0, inset));
    vec2 partDp = vec2(-normal.y, normal.x) * (0.42 * dispersion * partAmt);
    vec4 rCol = sampleAtlas(sampleDp + partDp);
    vec4 bCol = sampleAtlas(sampleDp - partDp);
    base = vec4(rCol.r, base.g, bCol.b, max(base.a, max(rCol.a, bCol.a)));
  }

  // Unpremultiply safely, boost optical vibrancy & brightness
  float alpha = max(base.a, 1e-4);
  vec3 rgb = base.rgb / alpha;
  float luma = dot(rgb, kLuma);
  rgb = mix(vec3(luma), rgb, uLook.x) * uLook.y;
  if (!fastInner && uLook.z > 0.001) {
    rgb *= 1.0 - uLook.z * abs(normal.x) * exp(-inset / 3.0);
  }
  rgb = clamp(rgb, 0.0, 1.35);

  // Composite straight-alpha glass tint over refracted backdrop
  float cover = clamp(uTint.a, 0.0, 1.0);
  float outAlpha = base.a * (1.0 - cover) + cover;
  vec3 glass = rgb * base.a * (1.0 - cover) + uTint.rgb * cover;

  fragColor = vec4(clamp(glass, vec3(0.0), vec3(outAlpha)), outAlpha);
}
