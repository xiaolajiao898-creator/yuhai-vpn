// 上衣布料的计算部分（编译成 wasm）。数组都由 shirt.js 分配好，这里只管算。
typedef unsigned int u32; typedef unsigned short u16; typedef unsigned char u8; typedef double f64;
#define EX(n) __attribute__((export_name(#n)))
#define SQ(x) __builtin_sqrt(x)
extern u8 __heap_base; static u32 top = 0;
EX(alloc) u32 alloc(u32 bytes) { if (!top) top = (u32)&__heap_base; u32 p = (top + 15) & ~15u; top = p + bytes; u32 need = (top + 65535) >> 16, have = __builtin_wasm_memory_size(0); if (need > have) __builtin_wasm_memory_grow(0, need - have + 16); return p; }
static int n, nt; static f64 *X, *Q, *T0, *T1, *T, *TN, *R0, *Fr, *Ou, *Pu, *W, *tmp, *rsk; static u8 *pin, *sl, *bor; static u16 *J; static u32 *tri, *nO, *nI;
static struct { int m; u32 *a, *b; f64 *l; } C[4]; static int nC; static u8 *nearN; static u16 *nearI; static f64 *clr, *cC; static u8 *arm, *cOn; static f64 col[80 * 9];
EX(init) void init(int n_, int nt_, u32 *p) { n = n_; nt = nt_; X = (f64 *)p[0]; Q = (f64 *)p[1]; T0 = (f64 *)p[2]; T1 = (f64 *)p[3]; T = (f64 *)p[4]; TN = (f64 *)p[5]; R0 = (f64 *)p[6]; Fr = (f64 *)p[7]; Ou = (f64 *)p[8]; Pu = (f64 *)p[9]; W = (f64 *)p[10]; tmp = (f64 *)p[11]; rsk = (f64 *)p[12]; pin = (u8 *)p[13]; sl = (u8 *)p[14]; bor = (u8 *)p[15]; J = (u16 *)p[16]; tri = (u32 *)p[17]; nO = (u32 *)p[18]; nI = (u32 *)p[19]; nearN = (u8 *)p[20]; nearI = (u16 *)p[21]; clr = (f64 *)p[22]; arm = (u8 *)p[23]; cC = (f64 *)p[24]; cOn = (u8 *)p[25]; }
EX(cons) void cons(int m, u32 *a, u32 *b, f64 *l) { C[nC].m = m; C[nC].a = a; C[nC].b = b; C[nC++].l = l; }
EX(skin) void skin(f64 *B, f64 *o) { for (int i = 0; i < n; i++) { f64 x = R0[i * 3], y = R0[i * 3 + 1], z = R0[i * 3 + 2], a = 0, b = 0, c = 0; for (int k = 0; k < 6; k++) { f64 w = W[i * 6 + k]; if (w == 0) break; f64 *m = B + J[i * 6 + k] * 12; a += w * (m[0] * x + m[1] * y + m[2] * z + m[3]); b += w * (m[4] * x + m[5] * y + m[6] * z + m[7]); c += w * (m[8] * x + m[9] * y + m[10] * z + m[11]); } o[i * 3] = a; o[i * 3 + 1] = b; o[i * 3 + 2] = c; } }
EX(normals) void normals(f64 *P, f64 *N) {
  for (int i = 0; i < n * 3; i++) N[i] = 0;
  for (int i = 0; i < nt * 3; i += 3) { int a = tri[i] * 3, b = tri[i + 1] * 3, c = tri[i + 2] * 3; f64 ux = P[b] - P[a], uy = P[b + 1] - P[a + 1], uz = P[b + 2] - P[a + 2], vx = P[c] - P[a], vy = P[c + 1] - P[a + 1], vz = P[c + 2] - P[a + 2], x = uy * vz - uz * vy, y = uz * vx - ux * vz, z = ux * vy - uy * vx; N[a] += x; N[a + 1] += y; N[a + 2] += z; N[b] += x; N[b + 1] += y; N[b + 2] += z; N[c] += x; N[c + 1] += y; N[c + 2] += z; }
  for (int i = 0; i < n * 3; i += 3) { f64 l = SQ(N[i] * N[i] + N[i + 1] * N[i + 1] + N[i + 2] * N[i + 2]); if (l < 1e-30) l = 1; N[i] /= l; N[i + 1] /= l; N[i + 2] /= l; }
}
EX(smooth) void smooth(f64 *P, f64 k, int times) { while (times--) { for (int i = 0; i < n; i++) { u32 a = nO[i], b = nO[i + 1]; f64 x = 0, y = 0, z = 0; for (u32 q = a; q < b; q++) { int j = nI[q] * 3; x += P[j]; y += P[j + 1]; z += P[j + 2]; } f64 c = b > a ? b - a : 1, w = bor[i] ? 0 : k; tmp[i * 3] = P[i * 3] + (x / c - P[i * 3]) * w; tmp[i * 3 + 1] = P[i * 3 + 1] + (y / c - P[i * 3 + 1]) * w; tmp[i * 3 + 2] = P[i * 3 + 2] + (z / c - P[i * 3 + 2]) * w; } for (int i = 0; i < n * 3; i++) P[i] = tmp[i]; } }
EX(near) void near(f64 *c1, int nc, f64 pad) {
  for (int i = 0; i < n; i++) { int m = 0; f64 x = X[i * 3], y = X[i * 3 + 1], z = X[i * 3 + 2]; for (int q = 0; q < nc && m < 14; q++) { f64 *c = c1 + q * 9; int w = (int)c[8]; if (w == 3 ? sl[i] != 0 : w ? sl[i] != w : 0) continue; f64 ax = c[3] - c[0], ay = c[4] - c[1], az = c[5] - c[2], l2 = ax * ax + ay * ay + az * az + 1e-12, k = ((x - c[0]) * ax + (y - c[1]) * ay + (z - c[2]) * az) / l2; k = k < 0 ? 0 : k > 1 ? 1 : k; f64 dx = x - c[0] - ax * k, dy = y - c[1] - ay * k, dz = z - c[2] - az * k, r = (c[6] > c[7] ? c[6] : c[7]) + pad; if (dx * dx + dy * dy + dz * dz < r * r) nearI[i * 14 + m++] = q; } nearN[i] = m; }
}
/* 裙子上半截：20 列 × 5 行（最上面一行是裙腰往上延出来的），上一格和这一格的位置 */
#define SR 5
static f64 sN0[20 * SR * 3], sN1[20 * SR * 3];    /* 每点：c0(3) c1(3) n0(3) n1(3) */
static void snorm(f64 *P, f64 *N) {
  for (int i = 0; i < 20 * SR * 3; i++) N[i] = 0;
  for (int c = 0; c < 20; c++) for (int r = 0; r < SR - 1; r++) for (int t = 0; t < 2; t++) { int d = (c + 1) % 20, a = (c * SR + r) * 3, b = t ? (d * SR + r + 1) * 3 : (d * SR + r) * 3, e = t ? (c * SR + r + 1) * 3 : (d * SR + r + 1) * 3; f64 ux = P[b] - P[a], uy = P[b + 1] - P[a + 1], uz = P[b + 2] - P[a + 2], vx = P[e] - P[a], vy = P[e + 1] - P[a + 1], vz = P[e + 2] - P[a + 2], x = uy * vz - uz * vy, y = uz * vx - ux * vz, z = ux * vy - uy * vx; int q[3] = {a, b, e}; for (int k = 0; k < 3; k++) { N[q[k]] += x; N[q[k] + 1] += y; N[q[k] + 2] += z; } }
  for (int i = 0; i < 20 * SR * 3; i += 3) { f64 l = -SQ(N[i] * N[i] + N[i + 1] * N[i + 1] + N[i + 2] * N[i + 2]) - 1e-20; N[i] /= l; N[i + 1] /= l; N[i + 2] /= l; }
}
static f64 dt3(f64 *a, f64 *b) { return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]; }
static void cpt(f64 *p, f64 *a, f64 *b, f64 *c, f64 *w) { /* 三角形上离 p 最近的点的重心坐标 */
  f64 ab[3], ac[3], ap[3], bp[3], cp[3]; for (int k = 0; k < 3; k++) { ab[k] = b[k] - a[k]; ac[k] = c[k] - a[k]; ap[k] = p[k] - a[k]; bp[k] = p[k] - b[k]; cp[k] = p[k] - c[k]; }
  f64 d1 = dt3(ab, ap), d2 = dt3(ac, ap), d3 = dt3(ab, bp), d4 = dt3(ac, bp), d5 = dt3(ab, cp), d6 = dt3(ac, cp); w[0] = 1; w[1] = w[2] = 0; if (d1 <= 0 && d2 <= 0) return; if (d3 >= 0 && d4 <= d3) { w[0] = 0; w[1] = 1; return; }
  f64 vc = d1 * d4 - d3 * d2; if (vc <= 0 && d1 >= 0 && d3 <= 0) { w[1] = d1 / (d1 - d3); w[0] = 1 - w[1]; return; } if (d6 >= 0 && d5 <= d6) { w[0] = 0; w[2] = 1; return; }
  f64 vb = d5 * d2 - d1 * d6; if (vb <= 0 && d2 >= 0 && d6 <= 0) { w[2] = d2 / (d2 - d6); w[0] = 1 - w[2]; return; } f64 va = d3 * d6 - d5 * d4; if (va <= 0 && d4 - d3 >= 0 && d5 - d6 >= 0) { w[0] = 0; w[2] = (d4 - d3) / ((d4 - d3) + (d5 - d6)); w[1] = 1 - w[2]; return; }
  f64 d = 1 / (va + vb + vc); w[1] = vb * d; w[2] = vc * d; w[0] = 1 - w[1] - w[2];
}
EX(skirtc) void skirtc(f64 *P0, f64 *P1) {
  snorm(P0, sN0); snorm(P1, sN1);
  for (int i = 0; i < n; i++) { cOn[i] = 0; if (R0[i * 3 + 1] >= 1.03 || sl[i]) continue; f64 *p = X + i * 3, bd = .07 * .07, bw[3]; int bq[3] = {-1, 0, 0};
    for (int c = 0; c < 20; c++) { int d = (c + 1) % 20; f64 *m = P1 + (c * SR + 2) * 3, ex = p[0] - m[0], ey = p[1] - m[1], ez = p[2] - m[2]; if (ex * ex + ey * ey + ez * ez > .05) continue;
      for (int r = 0; r < SR - 1; r++) for (int t = 0; t < 2; t++) { int A = (c * SR + r) * 3, B = t ? (d * SR + r + 1) * 3 : (d * SR + r) * 3, E = t ? (c * SR + r + 1) * 3 : (d * SR + r + 1) * 3; f64 w[3]; cpt(p, P1 + A, P1 + B, P1 + E, w); f64 q = 0; for (int k = 0; k < 3; k++) { f64 v = p[k] - w[0] * P1[A + k] - w[1] * P1[B + k] - w[2] * P1[E + k]; q += v * v; } if (q < bd) { bd = q; bq[0] = A; bq[1] = B; bq[2] = E; for (int k = 0; k < 3; k++) bw[k] = w[k]; } } }
    if (bq[0] < 0) continue; cOn[i] = 1; f64 *o = cC + i * 12; for (int k = 0; k < 12; k++) o[k] = 0; for (int e = 0; e < 3; e++) for (int k = 0; k < 3; k++) { o[k] += bw[e] * P0[bq[e] + k]; o[3 + k] += bw[e] * P1[bq[e] + k]; o[6 + k] += bw[e] * sN0[bq[e] + k]; o[9 + k] += bw[e] * sN1[bq[e] + k]; } }
}
static f64 kk;
static void limit(void) {
  for (int i = 0; i < n; i++) {
    if (pin[i]) continue; int a = i * 3; f64 x = X[a], y = X[a + 1], z = X[a + 2], dx = x - T[a], dy = y - T[a + 1], dz = z - T[a + 2], nd = dx * TN[a] + dy * TN[a + 1] + dz * TN[a + 2];
    if (nd > Ou[i]) { f64 e = nd - Ou[i]; x -= TN[a] * e; y -= TN[a + 1] * e; z -= TN[a + 2] * e; dx = x - T[a]; dy = y - T[a + 1]; dz = z - T[a + 2]; }
    f64 d = SQ(dx * dx + dy * dy + dz * dz), f = Fr[i]; if (d > f) { f64 e = f / d; x = T[a] + dx * e; y = T[a + 1] + dy * e; z = T[a + 2] + dz * e; }
    for (int q = nearN[i] - 1; q >= 0; q--) { int id = nearI[i * 14 + q]; f64 *c = col + id * 9, ax = c[3] - c[0], ay = c[4] - c[1], az = c[5] - c[2], l2 = ax * ax + ay * ay + az * az + 1e-12, k = ((x - c[0]) * ax + (y - c[1]) * ay + (z - c[2]) * az) / l2; k = k < 0 ? 0 : k > 1 ? 1 : k; f64 px = x - c[0] - ax * k, py = y - c[1] - ay * k, pz = z - c[2] - az * k, r = id < 5 ? clr[i * 5 + id] : c[6] + (c[7] - c[6]) * k + .003, d2 = px * px + py * py + pz * pz;
      if (id >= 5 && !sl[i]) { // 手、小臂、辫子永远在衣服外面：碰到了只往身体这边压，不会从里面顶出来
        if (d2 >= r * r) continue; f64 il = 1 / l2, un = (TN[a] * ax + TN[a + 1] * ay + TN[a + 2] * az) * il, nx = TN[a] - un * ax, ny = TN[a + 1] - un * ay, nz = TN[a + 2] - un * az, A = nx * nx + ny * ny + nz * nz; if (A < .06) continue; f64 b = px * nx + py * ny + pz * nz, D = b * b - A * (d2 - r * r), e = (b + SQ(D < 0 ? 0 : D)) / A; if (e > .06) e = .06; if (arm[i] && id < 9) continue; x -= TN[a] * e; y -= TN[a + 1] * e; z -= TN[a + 2] * e; Q[a] += (x - Q[a]) * .2; Q[a + 1] += (y - Q[a + 1]) * .2; Q[a + 2] += (z - Q[a + 2]) * .2; continue; }
      if (d2 < r * r && d2 > 1e-10) { f64 e = r / SQ(d2) - 1; x += px * e; y += py * e; z += pz * e; Q[a] += (x - Q[a]) * .12; Q[a + 1] += (y - Q[a + 1]) * .12; Q[a + 2] += (z - Q[a + 2]) * .12; } }
    if (cOn[i]) { f64 *o = cC + i * 12, nx = o[6] + (o[9] - o[6]) * kk, ny = o[7] + (o[10] - o[7]) * kk, nz = o[8] + (o[11] - o[8]) * kk, l = 1 / (SQ(nx * nx + ny * ny + nz * nz) + 1e-12), g; nx *= l; ny *= l; nz *= l; g = (x - o[0] - (o[3] - o[0]) * kk) * nx + (y - o[1] - (o[4] - o[1]) * kk) * ny + (z - o[2] - (o[5] - o[2]) * kk) * nz - rsk[i]; if (g < 0) { x -= nx * g; y -= ny * g; z -= nz * g; } }
    X[a] = x; X[a + 1] = y; X[a + 2] = z;
  }
}
/* v: 0 这一小步的位置 1 damp 2 重力 3 风 4 阵风 5 迭代 6 余量 7..9 拉伸 10..12 压缩 */
EX(sub) void sub(f64 *v, f64 *c0, f64 *c1, int nc, int odd) {
  kk = v[0];  f64 k = v[0], damp = v[1], gy = v[2], wx = v[3], fl = v[4], ex = v[6]; int iter = (int)v[5];
  for (int i = 0; i < n * 3; i++) T[i] = T0[i] + (T1[i] - T0[i]) * k; for (int q = 0; q < nc * 9; q++) col[q] = c0[q] + (c1[q] - c0[q]) * k;
  for (int i = 0; i < n; i++) { int a = i * 3; if (pin[i]) { for (int e = 0; e < 3; e++) X[a + e] = Q[a + e] = T[a + e]; continue; } f64 p = Pu[i], nw = TN[a] < 0 ? -TN[a] : TN[a], vx = (X[a] - Q[a]) * damp, vy = (X[a + 1] - Q[a + 1]) * damp, vz = (X[a + 2] - Q[a + 2]) * damp; Q[a] = X[a]; Q[a + 1] = X[a + 1]; Q[a + 2] = X[a + 2]; X[a] += vx + wx * nw * (.7 + .6 * fl); X[a + 1] += vy + gy; X[a + 2] += vz; for (int e = 0; e < 3; e++) X[a + e] += (T[a + e] - X[a + e]) * p; }
  for (int it = 0; it < iter; it++) {
    for (int L = nC - 1; L >= 0; L--) { u32 *A = C[L].a, *B = C[L].b; f64 *R = C[L].l, st = v[7 + L] * .5, cp = v[10 + L] * .5; int m = C[L].m, back = (it + odd) & 1; for (int e = 0; e < m; e++) { int c = back ? m - 1 - e : e, i = A[c] * 3, j = B[c] * 3; u8 pi = pin[A[c]], pj = pin[B[c]]; if (pi && pj) continue; f64 dx = X[j] - X[i], dy = X[j + 1] - X[i + 1], dz = X[j + 2] - X[i + 2], d = SQ(dx * dx + dy * dy + dz * dz) + 1e-12, r = R[c] * ex, g = (d - r) / d * (d > r ? st : cp), wi = pi ? 0 : pj ? 2 : 1, wj = pj ? 0 : pi ? 2 : 1; X[i] += dx * g * wi; X[i + 1] += dy * g * wi; X[i + 2] += dz * g * wi; X[j] -= dx * g * wj; X[j + 1] -= dy * g * wj; X[j + 2] -= dz * g * wj; } }
    limit();
  }
}
EX(cavity) void cavity(f64 *S, f64 *N, f64 *cv, f64 *t) {
  for (int i = 0; i < n; i++) { f64 c = 0, l = 0; for (u32 q = nO[i]; q < nO[i + 1]; q++) { int j = nI[q] * 3, p = i * 3; f64 dx = S[j] - S[p], dy = S[j + 1] - S[p + 1], dz = S[j + 2] - S[p + 2]; c += dx * N[p] + dy * N[p + 1] + dz * N[p + 2]; l += dx * dx + dy * dy + dz * dz; } cv[i] = bor[i] || l == 0 ? 0 : c / l; }
  for (int r = 0; r < 3; r++) { for (int i = 0; i < n; i++) t[i] = cv[i]; for (int i = 0; i < n; i++) { f64 c = 0; u32 a = nO[i], b = nO[i + 1]; for (u32 q = a; q < b; q++) c += t[nI[q]]; cv[i] = t[i] * .5 + (b > a ? c / (b - a) : 0) * .5; } }
}
EX(emit) void emit(f64 *S, f64 *SN, f64 *BN, f64 *cv, u32 *vi, int m, f64 gain, f64 ck, float *P, float *N, float *c) {
  for (int i = 0; i < m; i++) { int v = vi[i] * 3; P[i * 3] = S[v]; P[i * 3 + 1] = S[v + 1]; P[i * 3 + 2] = S[v + 2]; f64 x = SN[v] + (SN[v] - BN[v]) * gain, y = SN[v + 1] + (SN[v + 1] - BN[v + 1]) * gain, z = SN[v + 2] + (SN[v + 2] - BN[v + 2]) * gain, l = SQ(x * x + y * y + z * z); if (l < 1e-20) l = 1; N[i * 3] = x / l; N[i * 3 + 1] = y / l; N[i * 3 + 2] = z / l; f64 q = 1 - cv[vi[i]] * ck; q = q < .70 ? .70 : q > 1.05 ? 1.05 : q; c[i * 3] = c[i * 3 + 1] = c[i * 3 + 2] = q; }
}
EX(copy) void copy(f64 *a, f64 *b) { for (int i = 0; i < n * 3; i++) a[i] = b[i]; }
EX(reset_) void reset_(void) { nC = 0; }
