import 'dart:math' as math;

/// 三维向量和四元数，只放星球要用的几样。
/// 画面坐标：x 向右、y 向上、z 朝着人；地理坐标：z 是北极。
class V3 {
  const V3(this.x, this.y, this.z);
  final double x, y, z;

  static V3 geo(double lat, double lon) {
    final a = lat * math.pi / 180, o = lon * math.pi / 180;
    return V3(math.cos(a) * math.cos(o), math.cos(a) * math.sin(o), math.sin(a));
  }

  double dot(V3 b) => x * b.x + y * b.y + z * b.z;
  V3 cross(V3 b) =>
      V3(y * b.z - z * b.y, z * b.x - x * b.z, x * b.y - y * b.x);
  V3 operator *(double k) => V3(x * k, y * k, z * k);
  V3 operator +(V3 b) => V3(x + b.x, y + b.y, z + b.z);
  double get length => math.sqrt(dot(this));
  V3 get unit {
    final l = length;
    return l == 0 ? this : V3(x / l, y / l, z / l);
  }

  double operator [](int i) => i == 0 ? x : (i == 1 ? y : z);
}

class Quat {
  const Quat(this.x, this.y, this.z, this.w);
  final double x, y, z, w;

  static const identity = Quat(0, 0, 0, 1);

  static Quat axis(V3 n, double angle) {
    final s = math.sin(angle / 2);
    return Quat(n.x * s, n.y * s, n.z * s, math.cos(angle / 2));
  }

  /// 把 [from] 转到 [to] 的最短转动。两个都是单位向量，不会正好相反。
  static Quat between(V3 from, V3 to) {
    final n = from.cross(to);
    return Quat(n.x, n.y, n.z, 1 + from.dot(to))._unit;
  }

  /// 三列是画面三个轴对应的地理方向。
  static Quat fromBasis(V3 bx, V3 by, V3 bz) {
    final m = [
      [bx.x, by.x, bz.x],
      [bx.y, by.y, bz.y],
      [bx.z, by.z, bz.z],
    ];
    final t = m[0][0] + m[1][1] + m[2][2];
    final List<double> q;
    if (t > 0) {
      final s = math.sqrt(t + 1) * 2;
      q = [
        (m[2][1] - m[1][2]) / s,
        (m[0][2] - m[2][0]) / s,
        (m[1][0] - m[0][1]) / s,
        s / 4
      ];
    } else {
      final i = m[0][0] > m[1][1] && m[0][0] > m[2][2]
          ? 0
          : (m[1][1] > m[2][2] ? 1 : 2);
      final a = (i + 1) % 3, b = (i + 2) % 3;
      final s = math.sqrt(1 + m[i][i] - m[a][a] - m[b][b]) * 2;
      q = [0, 0, 0, 0];
      q[i] = s / 4;
      q[a] = (m[a][i] + m[i][a]) / s;
      q[b] = (m[b][i] + m[i][b]) / s;
      q[3] = (m[b][a] - m[a][b]) / s;
    }
    return Quat(q[0], q[1], q[2], q[3])._unit;
  }

  Quat get _unit {
    final l = math.sqrt(x * x + y * y + z * z + w * w);
    return Quat(x / l, y / l, z / l, w / l);
  }

  /// 反方向的转动。
  Quat get inverse => Quat(-x, -y, -z, w);

  (V3, V3, V3) get basis => (
        V3(1 - 2 * (y * y + z * z), 2 * (x * y + z * w), 2 * (x * z - y * w)),
        V3(2 * (x * y - z * w), 1 - 2 * (x * x + z * z), 2 * (y * z + x * w)),
        V3(2 * (x * z + y * w), 2 * (y * z - x * w), 1 - 2 * (x * x + y * y)),
      );

  V3 rotate(V3 v) {
    final (a, b, c) = basis;
    return a * v.x + b * v.y + c * v.z;
  }

  Quat operator *(Quat b) => Quat(
        w * b.x + x * b.w + y * b.z - z * b.y,
        w * b.y - x * b.z + y * b.w + z * b.x,
        w * b.z + x * b.y - y * b.x + z * b.w,
        w * b.w - x * b.x - y * b.y - z * b.z,
      );

  static Quat slerp(Quat a, Quat b, double t) {
    var d = a.x * b.x + a.y * b.y + a.z * b.z + a.w * b.w;
    if (d < 0) {
      b = Quat(-b.x, -b.y, -b.z, -b.w);
      d = -d;
    }
    if (d > .9995) {
      return Quat(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t,
              a.z + (b.z - a.z) * t, a.w + (b.w - a.w) * t)
          ._unit;
    }
    final w = math.acos(d), s = math.sin(w);
    final p = math.sin((1 - t) * w) / s, q = math.sin(t * w) / s;
    return Quat(a.x * p + b.x * q, a.y * p + b.y * q, a.z * p + b.z * q,
        a.w * p + b.w * q);
  }
}

/// 她跑的方向：画面的左前方，和跑步画面里身体的朝向一致（侧过来 46 度）。
/// 返回脚下那一点的切线方向，地面就朝相反的方向走，脚不会打滑。
V3 runWay(V3 foot) {
  const yaw = .80;
  final f = V3(-math.sin(yaw), 0, math.cos(yaw));
  return (f + foot * -f.dot(foot)).unit;
}

/// 让地面上的 [place] 转到画面里的 [foot] 位置，[travel] 是前进方向（对着 [runWay]）。
Quat orientPlanet(V3 place, V3 travel, V3 foot) {
  final vN = foot.cross(runWay(foot)).unit;
  final vT = vN.cross(foot);
  final gT = (travel + place * -place.dot(travel)).unit;
  final gN = place.cross(gT);
  V3 axis(int i) => place * foot[i] + gT * vT[i] + gN * vN[i];
  return Quat.fromBasis(axis(0), axis(1), axis(2));
}

/// 从 [from] 出发、沿大圆去 [to] 时，在 [from] 处的方向。
V3 headingTo(V3 from, V3 to) {
  final n = from.cross(to);
  if (n.length < 1e-6) return const V3(0, 0, 1).cross(from).unit;
  return n.unit.cross(from).unit;
}

double smooth(double a, double b, double x) {
  final t = ((x - a) / (b - a)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}
