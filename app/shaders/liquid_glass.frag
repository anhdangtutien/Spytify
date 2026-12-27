#version 460 core

#include <flutter/runtime_effect.glsl>

// Flutter ImageFilter.shader binds uSize (vec2) and uTexture (sampler2D) automatically.
uniform vec2 uSize;
uniform float uRadius;
uniform float uVelocity;
uniform vec4 uTint;
uniform sampler2D uTexture;

out vec4 fragColor;

float sdRoundedBox(vec2 p, vec2 b, float r) {
  vec2 q = abs(p) - b + vec2(r);
  return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
}

void main() {
  vec2 pos = FlutterFragCoord().xy;
  vec2 safeSize = max(uSize, vec2(1.0));
  vec2 uv = pos / safeSize;

  vec2 halfSize = safeSize * 0.5;
  vec2 local = pos - halfSize;
  float r = min(uRadius, min(halfSize.x, halfSize.y));
  float d = sdRoundedBox(local, halfSize, r);

  // Inside the rounded glass pill: compute convex dome normal for optical refraction.
  vec2 normCoord = local / max(halfSize, vec2(1.0));
  float edgeBand = smoothstep(-min(18.0, r), 0.0, d);
  float dome = sqrt(max(0.0, 1.0 - clamp(dot(normCoord, normCoord) * 0.65, 0.0, 1.0)));

  // Directional refraction + subtle chromatic dispersion (R/G/B offset) along edges.
  vec2 dir = length(normCoord) > 0.001 ? normalize(normCoord) : vec2(0.0);
  float warp = (0.016 * edgeBand + 0.008 * (1.0 - dome)) * (1.0 + abs(uVelocity) * 0.25);
  vec2 offset = dir * warp;
  vec2 chroma = dir * (0.0045 * edgeBand);

  vec2 uvR = clamp(uv - offset - chroma, vec2(0.001), vec2(0.999));
  vec2 uvG = clamp(uv - offset,          vec2(0.001), vec2(0.999));
  vec2 uvB = clamp(uv - offset + chroma, vec2(0.001), vec2(0.999));

  vec3 refracted = vec3(
    texture(uTexture, uvR).r,
    texture(uTexture, uvG).g,
    texture(uTexture, uvB).b
  );

  // Subtle glass tint + top-left to bottom-right specular rim that tilts with slide velocity.
  vec2 lightDir = normalize(vec2(-0.65 - uVelocity * 0.35, -0.75));
  float spec = pow(max(dot(dir, lightDir), 0.0), 2.5) * edgeBand;
  float rim = smoothstep(-2.5, 0.0, d) * (0.35 + 0.45 * spec);

  vec3 color = mix(refracted, uTint.rgb, uTint.a);
  color += vec3(1.0) * (rim * 0.42 + spec * 0.16);

  fragColor = vec4(clamp(color, 0.0, 1.0), 1.0);
}
