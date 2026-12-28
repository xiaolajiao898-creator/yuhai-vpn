#version 460 core
// 海图星球：真实海岸线、等深线、经纬网、航迹、目的地光圈。
// uTex 是海岸线距离图（tool/design/mkearth.py 生成）：R = 离岸距离（0.5 是海岸，正负各 1.6 度），
// G = 离岸深度（0–12 度，上颜色用），B = 离最近一条等深线多远（0.5 在线上，正负各 0.6 度，画线用）。
#include <flutter/runtime_effect.glsl>
precision highp float;

uniform vec2 uC;      // 圆心（像素）
uniform float uR;     // 半径（像素）
uniform float uT;     // 时间（秒）
uniform float uOn;    // 已连接 0–1
uniform float uGo;    // 连接中 0–1
uniform float uDark;  // 深色 0–1
uniform float uTrail; // 航迹长度（弧度）
uniform float uPin;   // 目的地光圈 0–1
uniform float uScale; // 每个逻辑像素对应的物理像素
uniform vec3 uMove;   // 这一帧里星球转了多少（画面坐标，转轴 × 弧度）
uniform vec3 uX;      // 画面 x 轴对应的地理方向
uniform vec3 uY;
uniform vec3 uZ;
uniform vec3 uB;      // 目的地
uniform vec3 uFoot;   // 脚下（画面坐标）
uniform vec3 uBack;   // 她身后的方向（画面坐标）
uniform sampler2D uTex;

out vec4 fragColor;

const float PI = 3.14159265;

float ln(float d, float c, float w) {
  return 1.0 - smoothstep(w * 0.35, w * 1.35, abs(d - c));
}

// 第 at 度的那条等深线。near 只在离线不远时才准，所以用 off 先认出是哪一条。
float contour(float off, float near, float at, float shift, float w) {
  return ln(near, shift, w) * step(abs(off - at), 0.42);
}

// 地面上一个点的颜色。g 是地理方向，aa 是一个像素对应的度数，day 是受光。
vec3 ground(vec3 g, float aa, float day) {
  float lat = asin(clamp(g.z, -1.0, 1.0));
  float lon = atan(g.y, g.x);
  vec4 t = texture(uTex, vec2(lon / (2.0 * PI) + 0.5, 0.5 - lat / PI));
  float coast = (t.r - 0.5) * 3.2;
  float off = t.g * 12.0;
  float near = (t.b - 0.5) * 1.2;
  float land = clamp(coast / aa + 0.5, 0.0, 1.0);
  // 海
  vec3 deep = mix(vec3(0.050, 0.250, 0.420), vec3(0.020, 0.085, 0.150), uDark);
  vec3 mid = mix(vec3(0.130, 0.480, 0.670), vec3(0.040, 0.190, 0.290), uDark);
  vec3 shal = mix(vec3(0.45, 0.77, 0.86), vec3(0.10, 0.36, 0.47), uDark);
  vec3 sea = mix(deep, mid, day);
  sea = mix(sea, shal, exp(-off / 1.25) * 0.62 + exp(-off / 4.2) * 0.18);

  // 等深线
  vec3 lc = mix(vec3(0.62, 0.82, 0.90), vec3(0.24, 0.52, 0.62), uDark);
  float w = aa * 0.85 * max(uScale * 0.5, 0.9);
  float flow = uOn * 0.5 + uGo * 0.35;
  // 快到地平线时线条会挤成一团细纹，提前淡掉。
  float edge = smoothstep(0.17, 0.30, 57.29578 / (uR * aa));
  float c = contour(off, near, 1.15, 0.12 * sin(uT * 1.3) * flow, w) * 0.62
      + contour(off, near, 2.55, 0.16 * sin(uT * 1.3 - 0.7) * flow, w) * 0.44
      + contour(off, near, 4.35, 0.20 * sin(uT * 1.3 - 1.4) * flow, w) * 0.28
      + contour(off, near, 6.7, 0.0, w) * 0.14;
  sea = mix(sea, lc, c * (1.0 - land) * edge);

  // 经纬网
  float la = abs(fract(lat * 57.29578 / 15.0 + 0.5) - 0.5) * 15.0;
  float lo = abs(fract(lon * 57.29578 / 15.0 + 0.5) - 0.5) * 15.0 * max(cos(lat), 0.01);
  float gr = max(1.0 - smoothstep(0.0, aa * 0.9, la),
      (1.0 - smoothstep(0.0, aa * 0.9, lo)) * step(abs(lat), 1.31)) * edge;
  sea = mix(sea, lc, gr * 0.13);

  // 陆地
  vec3 ld = mix(mix(vec3(0.80, 0.86, 0.82), vec3(0.975, 0.985, 0.965), day),
      mix(vec3(0.070, 0.150, 0.190), vec3(0.140, 0.255, 0.300), day), uDark);
  ld = mix(ld, ld * 0.90, gr * 0.5);
  ld *= 1.0 - (1.0 - smoothstep(0.0, 0.55, coast)) * 0.10;
  return mix(sea, ld, land);
}

vec4 planet(vec2 frag) {
  vec2 p = vec2(frag.x - uC.x, uC.y - frag.y) / uR;
  float r = length(p);
  float px = 1.0 / uR;
  float inside = 1.0 - smoothstep(1.0 - px, 1.0 + px * 0.6, r);

  // 大气
  vec3 haloLight = mix(vec3(0.62, 0.84, 0.93), vec3(0.74, 0.94, 0.60), uOn * 0.75);
  vec3 haloDark = mix(vec3(0.16, 0.42, 0.58), vec3(0.42, 0.72, 0.30), uOn * 0.8);
  float hw = uR / uScale;
  float halo = exp(-(r - 1.0) * hw / 13.0) * 0.55 + exp(-(r - 1.0) * hw / 45.0) * 0.30;
  vec4 outc = vec4(mix(haloLight, haloDark, uDark), 1.0) * clamp(halo, 0.0, 1.0) * mix(0.95, 0.75, uDark);

  if (r < 1.0 + px * 2.0) {
    float z = sqrt(max(1.0 - r * r, 0.0));
    vec3 n = vec3(p, z);
    vec3 g = uX * n.x + uY * n.y + uZ * n.z;
    float deg = 57.29578 * px;
    float aa = deg / max(z, 0.16);
    float li = dot(n, normalize(vec3(-0.42, 0.72, 0.62))) * 0.5 + 0.5;
    float day = smoothstep(0.18, 0.96, li);

    // 转得快的时候顺着方向糊一点，像相机拍到的那样；停下来是清楚的。
    vec3 col = vec3(0.0);
    if (dot(uMove, uMove) > 0.000004) {
      for (int i = 0; i < 5; i++) {
        vec3 m = normalize(n + cross(uMove, n) * (float(i) * 0.25 - 0.5));
        col += ground(uX * m.x + uY * m.y + uZ * m.z, aa, day) * 0.2;
      }
    } else {
      col = ground(g, aa, day);
    }

    // 航迹：她身后一条渐淡的青柠线，永远穿过脚下
    vec3 lime = vec3(0.725, 0.925, 0.290);
    if (uTrail > 0.001) {
      vec3 vN = normalize(cross(uFoot, uBack));
      vec3 vR = cross(vN, uFoot);
      float s = abs(asin(clamp(dot(n, vN), -1.0, 1.0))) * 57.29578;
      float a = atan(dot(n, vR), dot(n, uFoot));
      float k = clamp(a / uTrail, 0.0, 1.0);
      float seg = step(0.0, a) * step(a, uTrail);
      float w2 = aa * mix(2.3, 0.8, k) * max(uScale * 0.5, 0.9);
      float body = 1.0 - smoothstep(w2 * 0.7, w2 * 1.35, s);
      col = mix(col, lime, (1.0 - smoothstep(0.0, w2 * 6.0, s)) * seg * (1.0 - k) * 0.30);
      col = mix(col, lime, body * seg * pow(1.0 - k, 0.75));
    }

    // 目的地：两圈往外扩
    if (uPin > 0.001) {
      float db = acos(clamp(dot(g, uB), -1.0, 1.0)) * 57.29578;
      float rr = deg * 13.0 * uScale;
      float q0 = fract(uT * 0.38);
      float q1 = fract(uT * 0.38 + 0.5);
      col = mix(col, lime, ln(db, rr * (1.6 + q0 * 4.6), aa * 1.7) * (1.0 - q0) * uPin);
      col = mix(col, lime, ln(db, rr * (1.6 + q1 * 4.6), aa * 1.7) * (1.0 - q1) * uPin);
      col = mix(col, lime, (1.0 - smoothstep(rr * 1.3, rr * 1.42, db)) * 0.92 * uPin);
    }

    // 边缘光
    float fr = pow(1.0 - z, 3.2);
    col = mix(col, mix(vec3(0.90, 0.97, 1.0), vec3(0.42, 0.78, 0.90), uDark), fr * mix(0.62, 0.42, uDark));
    col = mix(col, vec3(0.80, 0.97, 0.55), fr * uOn * 0.35);
    outc = mix(outc, vec4(col, 1.0), inside);
  }
  return outc;
}

void main() {
  fragColor = planet(FlutterFragCoord().xy);
}
