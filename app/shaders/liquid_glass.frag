#version 460 core

#include <flutter/runtime_effect.glsl>

// Kính lỏng cho các thanh nổi. uSize và uTexture do ImageFilter.shader tự gắn;
// mọi số đo còn lại tính bằng điểm ảnh thật của màn hình.
uniform vec2 uSize;
uniform vec4 uRect;     // trái, trên, rộng, cao của tấm kính
uniform float uRadius;
uniform float uScale;   // điểm ảnh thật trên một điểm logic
uniform float uDim;     // độ sáng còn lại của hình phía sau
uniform sampler2D uTexture;

out vec4 fragColor;

const float kBand = 22.0;
const float kPull = 48.0;
const float kBlur = 9.0;
const int kTaps = 16;
const float kGolden = 2.39996323;

vec3 backdrop(vec2 pos) {
  vec2 uv = clamp(pos / max(uSize, vec2(1.0)), vec2(0.0005), vec2(0.9995));
#ifdef IMPELLER_TARGET_OPENGLES
  uv.y = 1.0 - uv.y;
#endif
  return texture(uTexture, uv).rgb;
}

void main() {
  vec2 pos = FlutterFragCoord().xy;
  vec2 halfSize = uRect.zw * 0.5;
  vec2 local = pos - uRect.xy - halfSize;
  float radius = min(uRadius, min(halfSize.x, halfSize.y));

  // Khoảng cách vào trong từ mép bo tròn và hướng vuông góc với mép.
  vec2 q = abs(local) - halfSize + vec2(radius);
  vec2 normal;
  float inside;
  if (q.x > 0.0 && q.y > 0.0) {
    float reach = length(q);
    normal = q / max(reach, 0.001);
    inside = radius - reach;
  } else if (q.x > q.y) {
    normal = vec2(1.0, 0.0);
    inside = radius - q.x;
  } else {
    normal = vec2(0.0, 1.0);
    inside = radius - q.y;
  }
  normal *= vec2(local.x < 0.0 ? -1.0 : 1.0, local.y < 0.0 ? -1.0 : 1.0);

  // Mép kính cong như thấu kính nên kéo hình ở giữa ra sát viền.
  float band = min(kBand * uScale, uRect.w * 0.36);
  float t = clamp(1.0 - inside / max(band, 0.001), 0.0, 1.0);
  // Ngoài tấm kính thì không bẻ cong, phòng khi vị trí lệch lúc đang chuyển cảnh.
  float bend = inside < -2.0 * uScale ? 0.0 : 1.0 - sqrt(max(0.0, 1.0 - t * t));
  vec2 center = pos - normal * bend * kPull * uScale;

  vec3 sum = backdrop(center);
  float weight = 1.0;
  for (int i = 1; i <= kTaps; i++) {
    float r = sqrt(float(i) / float(kTaps));
    float a = float(i) * kGolden;
    float w = 1.0 - 0.6 * r * r;
    sum += backdrop(center + vec2(cos(a), sin(a)) * r * kBlur * uScale) * w;
    weight += w;
  }
  vec3 color = sum / weight;

  float grey = dot(color, vec3(0.2126, 0.7152, 0.0722));
  color = mix(vec3(grey), color, 1.5) * uDim;
  fragColor = vec4(clamp(color, 0.0, 1.0), 1.0);
}
