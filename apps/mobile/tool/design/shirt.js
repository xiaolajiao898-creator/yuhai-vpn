// 上衣的布料：原来的衣服只有 1210 个面，跟着骨头走，像一块板。
// 这里把它细分到两万个面，当成真的布来算：手臂放下来腋下会挤出褶子，袖子垂在胳膊上，下摆跟着身体晃。
// 骨头带出来的形状只当「大概在哪」，布最多偏离一小段距离，所以款式不会走样，也不会穿进身体。
import * as THREE from 'three'
import WASM from './cloth.wasm'
const H = 1 / 240, V = () => new THREE.Vector3()
const sm = (a, b, x) => { const t = Math.max(0, Math.min(1, (x - a) / (b - a))); return t * t * (3 - 2 * t) }
export class Shirt {
  constructor(vrm, sim, scene, o = {}) {
    this.vrm = vrm; this.sim = sim; this.o = { levels: 2, iter: 7, ...o }
    let src; vrm.scene.traverse(m => { if (m.isSkinnedMesh && [].concat(m.material)[0].name === 'Tops_01_CLOTH') src = m }); this.src = src; src.visible = false
    this.w = new WebAssembly.Instance(new WebAssembly.Module(WASM), {}).exports; this.build(src); this.move(); this.regions(); this.mesh = this.makeMesh(src); scene.add(this.mesh); this.reset()
  }
  /** 把数组搬进 wasm 的内存。内存变大时旧的视图会失效，所以先全部分好再建视图。 */
  move() {
    const w = this.w, n = this.n, D = Float64Array, U = Uint32Array, plan = [], put = (k, T, len, from) => plan.push([k, T, len, from])
    for (const k of ['X', 'Q', 'T0', 'T1', 'T', 'TN', 'R0']) put(k, D, n * 3, this[k]); for (const k of ['free', 'out', 'pull']) put(k, D, n); put('W', D, n * 6, this.W); put('tmp', D, n * 3); put('rsk', D, n); for (const k of ['pin', 'sleeve', 'bor']) put(k, Uint8Array, n); put('J', Uint16Array, n * 6, this.J); put('tri', U, this.tri.length, this.tri); put('nbO', U, n + 1, this.nbO); put('nbI', U, this.nbI.length, this.nbI); put('nearN', Uint8Array, n); put('nearI', Uint16Array, n * 14); put('clr', D, n * 5); put('arm', Uint8Array, n); put('cC', D, n * 12); put('cOn', Uint8Array, n)
    const N0 = plan.length; for (const k of ['S', 'SN', 'B1', 'BN']) put(k, D, n * 3); put('cav', D, n); put('tm1', D, n); put('cv', U, this.cor.length, this.cv); put('B', D, this.src.skeleton.bones.length * 12); put('c0', D, 80 * 9); put('c1', D, 80 * 9); put('sk0', D, 300); put('sk1', D, 300); put('v', D, 16); for (const k of ['gP', 'gN', 'gC']) put(k, Float32Array, this.cor.length * 3); put('ptr', U, 32); this.C.forEach((c, i) => { put('ca' + i, U, c.a.length, c.a); put('cb' + i, U, c.a.length, c.b); put('cl' + i, D, c.a.length, c.l) })
    const at = plan.map(([, T, len]) => w.alloc(len * T.BYTES_PER_ELEMENT)); this.p = {}; plan.forEach(([k, T, len, from], i) => { this[k] = new T(w.memory.buffer, at[i], len); this.p[k] = at[i]; if (from) this[k].set(from) }); this.border.forEach(i => { this.bor[i] = 1 }); this.ptr.set(at.slice(0, N0)); w.reset_(); w.init(n, this.tri.length / 3, this.p.ptr); this.C.forEach((c, i) => w.cons(c.a.length, this.p['ca' + i], this.p['cb' + i], this.p['cl' + i]))
  }
  // ---------------------------------------------------------------- 网格
  build(src) {
    const g = src.geometry, P = g.attributes.position, U = g.attributes.uv, SI = g.attributes.skinIndex, SW = g.attributes.skinWeight, gr = g.groups[0] || { start: 0, count: g.index.count }, I = g.index.array.slice(gr.start, gr.start + gr.count)
    let pos = [], wts = [], cor = [], faces = []; const at = new Map(), cv = new Map()
    const vert = i => { const k = [P.getX(i), P.getY(i), P.getZ(i)].map(v => Math.round(v * 2e4)).join(); if (!at.has(k)) { at.set(k, pos.length); pos.push([P.getX(i), P.getY(i), P.getZ(i)]); const w = new Map(); for (let c = 0; c < 4; c++) { const q = SW.getComponent(i, c); if (q > 0) w.set(SI.getComponent(i, c), (w.get(SI.getComponent(i, c)) || 0) + q) } wts.push(w) } return at.get(k) }
    const corner = i => { if (!cv.has(i)) { cv.set(i, cor.length); cor.push({ v: vert(i), u: U.getX(i), w: U.getY(i) }) } return cv.get(i) }
    for (let i = 0; i < I.length; i += 3) { const f = [corner(I[i]), corner(I[i + 1]), corner(I[i + 2])], v = f.map(c => cor[c].v); if (v[0] !== v[1] && v[1] !== v[2] && v[0] !== v[2]) faces.push(f) }
    this.edges = []
    const uniq = () => { const s = new Map(); for (const f of faces) for (let e = 0; e < 3; e++) { const a = cor[f[e]].v, b = cor[f[(e + 1) % 3]].v, k = a < b ? a * 1e6 + b : b * 1e6 + a; s.set(k, (s.get(k) || 0) + 1) } return s }
    for (let L = 0; L < this.o.levels; L++) {
      this.edges.unshift([...uniq().keys()])
      const nr = pos.map(() => [0, 0, 0]); for (const f of faces) { const [a, b, c] = f.map(x => pos[cor[x].v]), u = [b[0] - a[0], b[1] - a[1], b[2] - a[2]], w = [c[0] - a[0], c[1] - a[1], c[2] - a[2]], n = [u[1] * w[2] - u[2] * w[1], u[2] * w[0] - u[0] * w[2], u[0] * w[1] - u[1] * w[0]]; for (const x of f) for (let k = 0; k < 3; k++) nr[cor[x].v][k] += n[k] }
      nr.forEach(n => { const l = Math.hypot(...n) || 1; n[0] /= l; n[1] /= l; n[2] /= l })
      const mv = new Map(), mc = new Map(), midV = (a, b) => { const k = a < b ? a * 1e6 + b : b * 1e6 + a; if (!mv.has(k)) { const p = pos[a], q = pos[b], n = nr[a], m = nr[b], wa = (q[0] - p[0]) * n[0] + (q[1] - p[1]) * n[1] + (q[2] - p[2]) * n[2], wb = (p[0] - q[0]) * m[0] + (p[1] - q[1]) * m[1] + (p[2] - q[2]) * m[2]; mv.set(k, pos.length); pos.push([0, 1, 2].map(c => (p[c] + q[c]) / 2 - (wa * n[c] + wb * m[c]) / 8)); const w = new Map(); for (const s of [wts[a], wts[b]]) for (const [j, x] of s) w.set(j, (w.get(j) || 0) + x / 2); wts.push(w) } return mv.get(k) }
      const midC = (a, b) => { const k = a < b ? a * 1e6 + b : b * 1e6 + a; if (!mc.has(k)) { mc.set(k, cor.length); cor.push({ v: midV(cor[a].v, cor[b].v), u: (cor[a].u + cor[b].u) / 2, w: (cor[a].w + cor[b].w) / 2 }) } return mc.get(k) }
      const F = []; for (const [a, b, c] of faces) { const x = midC(a, b), y = midC(b, c), z = midC(c, a); F.push([a, x, z], [x, b, y], [z, y, c], [x, y, z]) } faces = F
    }
    const last = uniq(); this.edges.unshift([...last.keys()]); this.border = new Set(); for (const [k, c] of last) if (c === 1) { this.border.add(Math.floor(k / 1e6)); this.border.add(k % 1e6) }
    const n = this.n = pos.length; this.cor = cor; this.R0 = new Float64Array(n * 3); pos.forEach((p, i) => this.R0.set(p, i * 3)); this.tri = new Uint32Array(faces.length * 3); faces.forEach((f, i) => { for (let k = 0; k < 3; k++) this.tri[i * 3 + k] = cor[f[k]].v }); this.face = new Uint32Array(faces.flat()); this.cv = new Uint32Array(cor.map(c => c.v))
    this.K = 6; this.J = new Uint16Array(n * this.K); this.W = new Float64Array(n * this.K); wts.forEach((w, i) => { const a = [...w].sort((x, y) => y[1] - x[1]).slice(0, this.K), s = a.reduce((t, x) => t + x[1], 0); a.forEach(([j, x], k) => { this.J[i * this.K + k] = j; this.W[i * this.K + k] = x / s }) })
    // 约束：三种粗细的边，细的管伸缩，粗的管弯折
    this.C = this.edges.map(L => { const a = new Uint32Array(L.length), b = new Uint32Array(L.length), l = new Float64Array(L.length); L.forEach((k, i) => { a[i] = Math.floor(k / 1e6); b[i] = k % 1e6; const p = a[i] * 3, q = b[i] * 3; l[i] = Math.hypot(this.R0[p] - this.R0[q], this.R0[p + 1] - this.R0[q + 1], this.R0[p + 2] - this.R0[q + 2]) }); return { a, b, l } })
    const nb = Array.from({ length: n }, () => []); { const { a, b } = this.C[0]; for (let i = 0; i < a.length; i++) { nb[a[i]].push(b[i]); nb[b[i]].push(a[i]) } } this.nbO = new Uint32Array(n + 1); this.nbI = new Uint32Array(nb.reduce((s, x) => s + x.length, 0)); let q = 0; nb.forEach((x, i) => { this.nbO[i] = q; for (const y of x) this.nbI[q++] = y }); this.nbO[n] = q
    for (const k of ['X', 'Q', 'T0', 'T1', 'T', 'TN', 'S', 'SN']) this[k] = new Float64Array(n * 3); this.cav = new Float64Array(n); this.tmp = new Float64Array(n * 3); this.tm1 = new Float64Array(n)
  }
  // ---------------------------------------------------------------- 每个地方多松
  regions() {
    const { n, R0: R, free, out, pull, pin, sleeve } = this
    let lan = []; this.vrm.scene.traverse(m => { if (m.isMesh && [].concat(m.material)[0].name === 'Lanyard_CLOTH') { const p = m.geometry.attributes.position; for (let i = 0; i < p.count; i++) lan.push([p.getX(i), p.getY(i), p.getZ(i)]) } })
    // 袖口收窄一点，贴着胳膊，不像伞
    for (let i = 0; i < n; i++) { const x = Math.abs(R[i * 3]), k = 1 - (this.o.slim ?? .17) * sm(.175, .290, x); if (k < 1) { R[i * 3 + 1] = 1.283 + (R[i * 3 + 1] - 1.283) * k; R[i * 3 + 2] = -.021 + (R[i * 3 + 2] + .021) * k } }
    // 领子底下的布压在领子下面
    const N0 = this.TN; this.w.normals(this.p.R0, this.p.TN); const tuck = new Float64Array(n), tri = []; this.vrm.scene.traverse(m => { if (m.isMesh && [].concat(m.material)[0].name === 'Collar_CLOTH') { const p = m.geometry.attributes.position, g = m.geometry.groups[0] || { start: 0, count: m.geometry.index.count }, I = m.geometry.index.array, v = i => new THREE.Vector3().fromBufferAttribute(p, i); for (let i = g.start; i < g.start + g.count; i += 3) tri.push(new THREE.Triangle(v(I[i]), v(I[i + 1]), v(I[i + 2]))) } })
    const q = V(), c = V(), nn = V(); for (let i = 0; i < n; i++) { q.fromArray(R, i * 3); if (q.y < 1.2 || Math.abs(q.x) > .19) continue; nn.fromArray(N0, i * 3); let bd = 9, bg = 0; for (const t of tri) { t.closestPointToPoint(q, c); const d = c.distanceToSquared(q); if (d < bd) { bd = d; bg = c.sub(q).dot(nn) } } bd = Math.sqrt(bd); if (bd > .035) continue; const lat = Math.sqrt(Math.max(0, bd * bd - bg * bg)), f = 1 - sm(.004, .026, lat); tuck[i] = f; const e = Math.max(0, (this.o.gap ?? .0046) - bg) * f; q.addScaledVector(nn, -e); this.tmp.set([q.x, q.y, q.z], i * 3); if (e > 0) R.set([q.x, q.y, q.z], i * 3) }
    for (let i = 0; i < n; i++) this.arm[i] = Math.hypot(Math.abs(R[i * 3]) - .135, R[i * 3 + 1] - 1.275) < .115 ? 1 : 0
    // 衣摆原来就离裙子多远（不到 1 厘米的按原样，不硬撑开）
    { const S = this.sim, I = S.hipsRest.clone().invert(), C = []; for (let c = 0; c < 20; c++) { const r = []; for (let k = 0; k < 4; k++) { const v = S.S(c, k).l; r.push([Math.atan2(v.x, v.z), Math.hypot(v.x, v.z), v.y]) } C.push(r) } const rad = (L, y) => { if (y > L[0][2]) return y < L[0][2] + .055 ? L[0][1] - (y - L[0][2]) * .22 : -1; for (let r = 0; r < 3; r++) if (y <= L[r][2] && y > L[r + 1][2]) { const k = (L[r][2] - y) / (L[r][2] - L[r + 1][2]); return L[r][1] + (L[r + 1][1] - L[r][1]) * k } return -1 }, wrap = a => a > Math.PI ? a - 2 * Math.PI : a < -Math.PI ? a + 2 * Math.PI : a; for (let i = 0; i < n; i++) { this.rsk[i] = .010; if (R[i * 3 + 1] >= 1.0 || sleeve[i]) continue; q.fromArray(R, i * 3).applyMatrix4(I); const th = Math.atan2(q.x, q.z), rho = Math.hypot(q.x, q.z); for (let c = 0; c < 20; c++) { const a = C[c], b = C[(c + 1) % 20], w = wrap(b[1][0] - a[1][0]), u = wrap(th - a[1][0]) / w; if (u >= 0 && u < 1) { const r0 = rad(a, q.y), r1 = rad(b, q.y); if (r0 > 0 && r1 > 0) this.rsk[i] = Math.min(.010, Math.max(.002, rho - (r0 + (r1 - r0) * u))); break } } } }
    // 身体的胶囊比衣服原样还鼓的地方，不许把布往外顶
    { const B = [...this.sim.body.slice(0, 4), this.sim.pel[0]]; B.forEach((k, b) => { const ex = b === 4 ? .012 : 0, d = k.z0.clone().sub(k.a0), l2 = d.lengthSq(); for (let i = 0; i < n; i++) { q.fromArray(R, i * 3); const t = Math.max(0, Math.min(1, c.copy(q).sub(k.a0).dot(d) / l2)), r = k.ra + ex + (k.rz - k.ra) * t + .003; this.clr[i * 5 + b] = Math.min(r, q.distanceTo(c.copy(k.a0).addScaledVector(d, t)) - .0006) } }) }
    this.C.forEach((c, L) => { const l = this['cl' + L]; for (let i = 0; i < l.length; i++) { const a = c.a[i] * 3, b = c.b[i] * 3; l[i] = Math.hypot(R[a] - R[b], R[a + 1] - R[b + 1], R[a + 2] - R[b + 2]) } })
    for (let i = 0; i < n; i++) {
      const x = Math.abs(R[i * 3]), y = R[i * 3 + 1], z = R[i * 3 + 2], sl = sm(.150, .215, x), neck = Math.hypot(R[i * 3], (y - 1.325) * 1.0, z + .015); sleeve[i] = x > .185 ? (R[i * 3] > 0 ? 1 : 2) : 0
      const body = .004 + .050 * sm(1.27, .86, y), arm = .010 + .034 * sm(.17, .29, x); let f = body * (1 - sl) + arm * sl; f *= sm(.085, .150, neck); f = Math.max(f, .0004)
      f *= 1 - tuck[i] * .92; free[i] = f; out[i] = f * (sl > .5 ? .9 : .55); pull[i] = (.010 * (1 - sm(.004, .030, f)) + .0012) * 1
      if (z > 0 && !sleeve[i]) { let d = 9; for (const l of lan) { const e = Math.hypot(l[0] - R[i * 3], l[1] - y, l[2] - z); if (e < d) d = e } const k = sm(.016, .045, d); out[i] = Math.min(out[i], .0015 + (out[i]) * k) }
      if (neck < .088 || y > 1.318 && x < .09) pin[i] = 1
    }
  }
  makeMesh(src) {
    const g = this.geo = new THREE.BufferGeometry(), m = this.cor.length; this.gp = new THREE.BufferAttribute(new Float32Array(m * 3), 3); this.gn = new THREE.BufferAttribute(new Float32Array(m * 3), 3); this.gc = new THREE.BufferAttribute(new Float32Array(m * 3).fill(1), 3); g.setAttribute('position', this.gp); g.setAttribute('normal', this.gn); g.setAttribute('color', this.gc); g.setAttribute('uv', new THREE.BufferAttribute(new Float32Array(this.cor.flatMap(c => [c.u, c.w])), 2)); g.setIndex(new THREE.BufferAttribute(this.face, 1)); const M = [].concat(src.material); M.forEach((_, i) => g.addGroup(0, this.face.length, i)); const mesh = new THREE.Mesh(g, M); mesh.frustumCulled = false; mesh.matrixAutoUpdate = false; mesh.castShadow = mesh.receiveShadow = true; mesh.name = 'Shirt'; mesh.renderOrder = src.renderOrder; return mesh
  }
  // ---------------------------------------------------------------- 骨头带出来的形状
  skin(k) {
    const sk = this.src.skeleton, bm = this.src.bindMatrix, N = sk.bones.length, B = this.B, m = new THREE.Matrix4()
    for (let j = 0; j < N; j++) { m.multiplyMatrices(sk.bones[j].matrixWorld, sk.boneInverses[j]).multiply(bm); const e = m.elements; for (let r = 0; r < 3; r++) for (let c = 0; c < 4; c++) B[j * 12 + r * 4 + c] = e[c * 4 + r] }
    this.w.skin(this.p.B, this.p[k])
  }
  // ---------------------------------------------------------------- 会碰到的东西
  colliders() {
    const s = this.sim, w = n => this.vrm.humanoid.getRawBoneNode(n).getWorldPosition(V()), o = []; const add = (a, b, ra, rb, who) => o.push([a.x, a.y, a.z, b.x, b.y, b.z, ra, rb, who])
    // who: 0 全部, 1 只碰左袖, 2 只碰右袖, 3 只碰身子
    const body = s.body; for (let i = 0; i < 4; i++) add(body[i].wa, body[i].wz, body[i].ra, body[i].rz, 3); add(s.pel[0].wa, s.pel[0].wz, s.pel[0].ra + .012, s.pel[0].rz + .012, 3)
    const A = [['left', 1], ['right', 2]].map(([x, k]) => [w(x + 'UpperArm'), w(x + 'LowerArm'), w(x + 'Hand'), w(x + 'MiddleProximal'), k]); for (const [u, e] of A) add(u, e, .046, .040, 3); for (const [u, e, , , k] of A) add(u, e, .041, .036, k); for (const [, e, h, m] of A) { add(e, h, .036, .027, 3); add(h, h.clone().lerp(m, 1.7), .028, .024, 3) }
    for (const a of s.br) for (let j = 1; j < 8; j++) add(a[j].p, a[j + 1].p, .0165, .0165, 3)
    return o
  }
  skirt() {   // 裙子上半截的 5 行：最上面一行是裙腰往上延、往里收一点，衣摆翻不进裙腰
    const s = this.sim, up = V().set(0, 1, 0).transformDirection(s.hips.matrixWorld), mid = V().setFromMatrixPosition(s.hips.matrixWorld), o = this.sk1, v = V(), w = V(); for (let c = 0; c < 20; c++) { v.copy(s.S(c, 0).p); w.copy(v).sub(mid); w.addScaledVector(up, -w.dot(up)).normalize(); v.addScaledVector(up, .055).addScaledVector(w, -.012); v.toArray(o, c * 15); for (let k = 0; k < 4; k++) s.S(c, k).p.toArray(o, c * 15 + 3 + k * 3) }
  }
  put(k, L) { const a = this[k]; L.forEach((c, i) => a.set(c, i * 9)) }
  reset() { this.vrm.scene.updateMatrixWorld(true); this.skin('T1'); this.T0.set(this.T1); this.X.set(this.T1); this.Q.set(this.T1); this.had = false; this.odd = 0; this.t = 0; this.finish() }
  step(dt) {
    const { w, p, v, o, C } = this, S = Math.max(1, Math.round(dt / H)), h = dt / S; w.copy(p.T0, p.T1); this.skin('T1'); w.normals(p.T1, p.TN)
    const c1 = this.colliders(), wind = this.sim.wind; if (this.had) { this.c0.set(this.c1); this.sk0.set(this.sk1) } this.skirt(); if (!this.had) this.sk0.set(this.sk1); this.put('c1', c1); if (!this.had) this.c0.set(this.c1); w.skirtc(p.sk0, p.sk1); w.near(p.c1, c1.length, .05)
    v[1] = Math.pow(o.damp ?? .006, h); v[2] = -9.8 * h * h * (o.g ?? .75); v[3] = wind.x * h * h * .55; v[5] = o.iter; v[6] = o.ex ?? 1.012;[.92, .46, .30].forEach((x, i) => { v[7 + i] = x });[o.cp ?? .34, o.b1 ?? .16, o.b2 ?? .05].forEach((x, i) => { v[10 + i] = x })
    for (let s = 1; s <= S; s++) { this.t += h; v[0] = s / S; v[4] = .5 + .5 * Math.sin(this.t * 9.3); w.sub(p.v, p.c0, p.c1, c1.length, this.odd ^= 1); this.had = true }
    this.finish()
  }
  finish() {
    const { w, p, o } = this; w.copy(p.S, o.raw ? p.T1 : p.X); w.smooth(p.S, .5, o.sm ?? 2); w.normals(p.S, p.SN); w.copy(p.B1, p.S); w.smooth(p.B1, .6, o.wide ?? 40); w.normals(p.B1, p.BN); w.cavity(p.S, p.SN, p.cav, p.tm1); w.emit(p.S, p.SN, p.BN, p.cav, p.cv, this.cor.length, o.gain ?? 2.0, o.cav ?? .016, p.gP, p.gN, p.gC)
    this.gp.array.set(this.gP); this.gn.array.set(this.gN); this.gc.array.set(this.gC); this.gp.needsUpdate = this.gn.needsUpdate = this.gc.needsUpdate = true
  }
}
