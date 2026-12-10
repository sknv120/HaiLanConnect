#version 460 core
#include <flutter/runtime_effect.glsl>

precision highp float;

// Engine-populated by ui.ImageFilter.shader (float slots 0, 1 and sampler 0)
uniform vec2 uSize;
uniform sampler2D uTexture;

// Float slots 2..5: [dpr, cornerRadiusDp, bevelDp, refractionDp]
// Positive refractionDp = inward circular glass bevel; negative = raised magnifying lens
uniform vec4 uGeom;

// Float slots 6..9: [widgetWidthDp, widgetHeightDp, saturation, brightness]
uniform vec4 uWidget;

// Float slots 10..13: straight-alpha glass tint [r, g, b, a]
uniform vec4 uTint;

// Float slots 14..15: [dispersionDp, unused]
uniform vec2 uExtra;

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

vec2 toUv(vec2 px) {
  return clamp(px / max(uSize, vec2(1.0)), vec2(0.001), vec2(0.999));
}

void main() {
  vec2 fragPx = FlutterFragCoord().xy;
  float dpr = max(uGeom.x, 1.0);

  // Align SDF to actual widget dimensions centered in the (possibly blur-padded) filter texture
  vec2 halfDp = max(uWidget.xy * 0.5, vec2(1.0));
  vec2 centeredDp = (fragPx - uSize * 0.5) / dpr;

  float halfMinor = max(min(halfDp.x, halfDp.y), 1.0);
  float radius = clamp(uGeom.y, 0.0, halfMinor);
  float bevel = clamp(uGeom.z, 1.0, halfMinor * 0.65);

  float dist = sdRoundedBox(centeredDp, halfDp, radius);
  float inset = max(-dist, 0.0);
  vec2 normal = sdRoundedBoxNormal(centeredDp, halfDp, radius);

  // Optical refraction displacement along curved glass rim
  float rise = 1.0 - clamp(inset / bevel, 0.0, 1.0);
  vec2 shiftDp = vec2(0.0);
  if (uGeom.w < 0.0) {
    // Outward-bending raised glass lens (dock droplet / held switch thumb)
    float lensBand = smoothstep(0.0, bevel, inset) * (1.0 - smoothstep(bevel, halfMinor, inset));
    shiftDp = normal * (-uGeom.w) * lensBand;
  } else if (uGeom.w > 0.0) {
    // Circular glass bevel bending backdrop gracefully along the curved rim
    float curve = 1.0 - sqrt(max(1.0 - rise * rise, 0.0));
    float depth = min(uGeom.w, halfMinor * 0.55) * curve;
    shiftDp = -normal * depth;
  }

  vec2 samplePx = fragPx + shiftDp * dpr;
  vec4 base = texture(uTexture, toUv(samplePx));

  // Subtle chromatic dispersion along rim edges
  float disp = uExtra.x;
  if (disp > 0.01 && inset < bevel * 1.15) {
    float dispFalloff = 1.0 - smoothstep(bevel * 0.30, bevel * 1.15, inset);
    vec2 partPx = normal.yx * disp * 0.45 * dispFalloff * dpr;
    vec4 rCol = texture(uTexture, toUv(samplePx + partPx));
    vec4 bCol = texture(uTexture, toUv(samplePx - partPx));
    base = vec4(rCol.r, base.g, bCol.b, max(base.a, max(rCol.a, bCol.a)));
  }

  // Unpremultiply safely, boost vibrancy & brightness
  float alpha = max(base.a, 1e-4);
  vec3 rgb = base.rgb / alpha;
  float luma = dot(rgb, kLuma);
  rgb = mix(vec3(luma), rgb, uWidget.z) * uWidget.w;
  rgb = clamp(rgb, 0.0, 1.25);

  // Composite translucent glass tint over vibrant refracted backdrop
  float cover = clamp(uTint.a, 0.0, 1.0);
  float outAlpha = base.a * (1.0 - cover) + cover;
  vec3 glass = rgb * base.a * (1.0 - cover) + uTint.rgb * cover;

  fragColor = vec4(clamp(glass, vec3(0.0), vec3(outAlpha)), outAlpha);
}
