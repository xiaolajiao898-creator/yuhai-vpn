// 把艾丽的每个动作渲染成一串透明画面（含脚下的影子），给 App 播放
import * as THREE from 'three'
import { Aili, Stage } from './aili.js'
const W = 320, H = 420, FEET = [160, 372], PH = 272
export class Actor {
  static async make(k, o = {}) { const s = new Actor(); s.k = k; s.o = { w: W, h: H, feet: FEET, ph: PH, shadow: false, ...o }; const { w, h } = s.o, c = document.createElement('canvas'); s.stage = new Stage(c, w, h, k); s.a = s.stage.a = await Aili.load('aili.vrm', ['idle', 'wave', 'run', 'cheer', 'bye', 'oops', 'think', 'point', 'go', 'halt', 'via', 'look']); s.stage.s.add(s.a.root); s.a.root.updateMatrixWorld(true); s.a.ry = ['Foot', 'Toes'].map(n => s.a.vrm.humanoid.getRawBoneNode('left' + n).getWorldPosition(new THREE.Vector3()).y); s.out = document.createElement('canvas'); s.out.width = w * k; s.out.height = h * k; s.yaw = s.ty = -.14; s.go = s.tg = 0; return s }
  tick(dt) { const n = Math.max(1, Math.round(dt * 60)), d = dt / n; for (let i = 0; i < n; i++) { const e = r => 1 - Math.exp(-d * r); this.yaw += (this.ty - this.yaw) * e(6.4); this.go += (this.tg - this.go) * e(5.2); this.a.root.rotation.y = this.yaw; this.a.sim.wind.set(this.go * 5.5, 0, 0); this.a.step(d) } }
  run(sec) { for (let i = 0, n = Math.round(sec * 30); i < n; i++) this.tick(1 / 30) }
  idle(warm = 1) { this.ty = this.yaw = -.14; this.tg = this.go = 0; this.a.reset('idle'); this.a.t = 0; for (let i = 0; i < warm * 270; i++) this.tick(1 / 30); this.a.t = 0 }
  running(warm = 12) { this.idle(.1); this.ty = -.80; this.tg = 1; this.a.play('run', { fade: .32 }); const T = 22 / 30; for (let i = 0; i < warm * 22; i++) this.tick(1 / 30); this.a.t = Math.round(this.a.t / T) * T }
  /** 先不算布料空跑一遍，量出每一刻手臂要让开多少，抹平以后正式跑的时候用 */
  plan(n) {
    const a = this.a, keep = ['cur', 't', 'fade', 'fd', 'from', 'pose', 'then', 'via', 'until'], s = Object.fromEntries(keep.map(k => [k, a[k]])), m = [this.yaw, this.ty, this.go, this.tg]; a.dry = []; for (let i = 0; i < n; i++) this.tick(1 / 60); const N = a.dry; a.dry = null; keep.forEach(k => { a[k] = s[k] });[this.yaw, this.ty, this.go, this.tg] = m
    const L = N.length, o0 = a.off ? a.off[Math.min(a.offk, a.off.length - 1)] : N[0], out = N.map(() => [0, 0]); for (let c = 0; c < 2; c++) { const x = N.map(v => v[c]), at = i => i < 0 ? o0[c] : x[Math.min(L - 1, i)], mx = x.map((_, i) => { let v = 0; for (let k = -7; k <= 7; k++) v = Math.max(v, at(i + k)); return v }), g = i => i < 0 ? o0[c] : mx[Math.min(L - 1, i)]; for (let i = 0; i < L; i++) { let s = 0, w = 0; for (let k = -15; k <= 15; k++) { const e = Math.exp(-k * k / 50); s += e * g(i + k); w += e } out[i][c] = s / w } }
    a.off = out; a.offk = 0; /* 空跑把骨头摆到了最后一刻，摆回来 */ a.root.rotation.y = this.yaw; a.apply(a.pose); a.root.updateMatrixWorld(true); a.splay(o0[0], o0[1]); a.stand(); a.root.updateMatrixWorld(true); return out
  }
  /** 空跑 n 格（不算布料），量出每一刻辫子要往前或往后挪多少，手臂扫过去时才不会从头发里穿过去。
   *  只在前后方向挪，画面里的位置不变，变的只是谁挡住谁。用动态规划找一条尽量短、又平滑的路。
   *  from / to：开头、结尾要接上的值；loop：循环动作一圈多少格；mix：接头处头发往哪一份样子靠多少，要和画的时候一样 */
  lanes(n, { from = null, to = null, loop = 0, mix = null } = {}) {
    const a = this.a, s = a.sim, { feet, ph, pitch } = this.o, z = this.snap(), N = loop ? loop * 4 : n, T = []
    this.stage.frame(feet, ph, pitch); this.stage.cam.updateMatrixWorld(true); s.eye = this.stage.cam.getWorldPosition(new THREE.Vector3()); a.hairOnly = true; for (let i = 0; i < N; i++) { const m = mix && mix(i); if (m && m[1] > 0) this.mix(m[0], m[1]); T.push(s.lanes()); if (m && m[1] > 0) this.unmix(); this.tick(1 / 60) } a.hairOnly = false; this.restore(z)
    const ST = .004, LO = -19, G = 87, val = g => (g + LO) * ST, out = [0, 1].map(x => {
      const cost = i => { const h = T[i][0][x], b = T[i][1][x], c = new Float64Array(G); for (let g = 0; g < G; g++) { const D = val(g); let m = 0; for (const [d, z, R, f] of h) m = Math.max(m, R - Math.hypot(d, z + D * f)); const e = Math.max(0, -b - D); c[g] = D * D * 30 + (m > .001 ? ((m - .001) / .0025) ** 2 : 0) + (e / .004) ** 2 } return c }
      const at = v => Math.max(0, Math.min(G - 1, Math.round(v / ST) - LO)); let best = new Float64Array(G).fill(from ? 1e9 : 0); if (from) best[at(from[x])] = 0; const prev = []
      for (let i = 0; i < N; i++) { const c = cost(i), nb = new Float64Array(G).fill(1e18), pv = new Int16Array(G); for (let g = 0; g < G; g++) for (let q = Math.max(0, g - 9); q <= Math.min(G - 1, g + 9); q++) { const v = best[q] + (g - q) * (g - q) * .09 + c[g]; if (v < nb[g]) { nb[g] = v; pv[g] = q } } best = nb; prev.push(pv) }
      let g = 0; if (to) g = at(to[x]); else for (let q = 1; q < G; q++) if (best[q] < best[g]) g = q; const P = new Array(N); for (let i = N - 1; i >= 0; i--) { P[i] = val(g); g = prev[i][g] }
      const e = j => j < 0 ? (from ? from[x] : P[0]) : j >= N ? (to ? to[x] : P[N - 1]) : P[j]; let Q = P.map((_, i) => { let v = 0, w = 0; for (let k = -3; k <= 3; k++) { const m = Math.exp(-k * k / 2); v += m * e(i + k); w += m } return v / w }); return Q
    })
    const L = Array.from({ length: loop || N }, (_, i) => out.map(q => q[loop ? i + loop * 2 : i])); if (loop) for (let i = 0; i < 6; i++) for (let x = 0; x < 2; x++) { const w = (i + 1) / 7, j = loop - 6 + i; L[j][x] = out[x][j + loop * 2] * (1 - w) + out[x][j + loop] * w }
    return L
  }
  /** 画之前把两根辫子前后挪 D=[左, 右] 米；画完 unshift */
  shift(D) { const s = this.a.sim, r = new THREE.Vector3(); this.held = s.br.map(b => b.map(k => k.p.clone())); s.br.forEach((b, x) => b.forEach((k, j) => { r.copy(k.p).sub(s.eye).normalize(); k.p.addScaledVector(r, -D[x] * s.bend(j)) })); this.a.vrm.scene.updateMatrixWorld(true); s.apply() }
  unshift() { if (!this.held) return; const s = this.a.sim; s.br.forEach((b, x) => b.forEach((k, j) => k.p.copy(this.held[x][j]))); this.held = null; this.a.vrm.scene.updateMatrixWorld(true); s.apply() }
  act(cmd) {
    const a = this.a, home = { name: 'idle', fade: .42, via: true }
    a.sim.freeHair = cmd === 'look'   /* 手举到额前时小臂从辫子前面过，别把辫子拨到胳膊后面去 */
    if (cmd === 'go') { this.ty = -.80; this.tg = 1; a.play('go', { fade: .30, via: true, then: { name: 'run', fade: .001 } }) }
    else if (cmd === 'on') { this.ty = -.14; this.tg = 0; a.play('cheer', { fade: .24, then: home }) }
    else if (cmd === 'stop') { this.ty = -.14; this.tg = 0; a.play('halt', { fade: .06, then: home }) }
    else if (cmd === 'bye') a.play('bye', { fade: .36, via: true, then: home })
    else if (cmd === 'look') a.play('look', { fade: .12, then: { name: 'idle', fade: .25 } })
    else if (cmd === 'hi') a.play('wave', { fade: .34, via: true, then: home })
    else if (cmd === 'oops') { this.ty = -.14; this.tg = 0; a.play('halt', { fade: .06, until: .86, then: { name: 'oops', fade: .34, then: home } }) }
  }
  /** 两只脚：离地多高、在自己身体坐标里的前后位置、脚下那块地在画布里的位置（画影子、对地面速度用） */
  feet() {
    const a = this.a, o = [], { w, h } = this.o; this.stage.frame(this.o.feet, this.o.ph, this.o.pitch); this.stage.cam.updateMatrixWorld(true); const inv = new THREE.Quaternion().setFromAxisAngle(new THREE.Vector3(0, 1, 0), -this.yaw)
    for (const x of ['left', 'right']) { const f = a.vrm.humanoid.getRawBoneNode(x + 'Foot').getWorldPosition(new THREE.Vector3()), t = a.vrm.humanoid.getRawBoneNode(x + 'Toes').getWorldPosition(new THREE.Vector3()), m = f.clone().lerp(t, .55), g = new THREE.Vector3(m.x, 0, m.z).project(this.stage.cam), l = t.clone().applyQuaternion(inv); o.push((g.x + 1) / 2 * w, (1 - g.y) / 2 * h, Math.min(f.y - a.ry[0], t.y - a.ry[1]), l.z, l.x) }
    const c = a.vrm.humanoid.getRawBoneNode('upperChest').getWorldPosition(new THREE.Vector3()).project(this.stage.cam); o.push((c.x + 1) / 2 * w)
    return o
  }
  /** 身上各处在画面里的位置（按人高 898 像素算）：挑哪几帧留下、两段动作接得上接不上，都看它 */
  kp() {
    const a = this.a, { w, h, ph } = this.o, k = 898 / ph, W = n => a.vrm.humanoid.getRawBoneNode(n).getWorldPosition(new THREE.Vector3()), s = a.sim, P = []; this.stage.frame(this.o.feet, this.o.ph, this.o.pitch); this.stage.cam.updateMatrixWorld(true); const hd = a.vrm.humanoid.getRawBoneNode('head'); P.push(new THREE.Vector3(0, .2, 0).applyMatrix4(hd.matrixWorld), new THREE.Vector3(0, .06, .11).applyMatrix4(hd.matrixWorld)); for (const x of ['left', 'right']) for (const n of ['UpperArm', 'LowerArm', 'Hand', 'MiddleDistal', 'LowerLeg', 'Foot', 'Toes']) P.push(W(x + n)); P.push(W('hips'), W('upperChest')); for (const b of s.br) P.push(b[3].p.clone(), b[6].p.clone(), b[8].p.clone()); P.push(s.bd.p.clone()); for (const c of [0, 3, 6, 10, 14, 17]) P.push(s.S(c, 5).p.clone()); if (a.shirt) { const X = a.shirt.X, n = a.shirt.n; for (let i = 0; i < n; i += 97) P.push(new THREE.Vector3(X[i * 3], X[i * 3 + 1], X[i * 3 + 2])) }
    const o = []; for (const p of P) { p.project(this.stage.cam); o.push((p.x + 1) / 2 * w * k, (1 - p.y) / 2 * h * k) } return o
  }
  /** 头发、辫子、裙子、胸牌、上衣现在的样子，都换算成跟着身体走的坐标 */
  phys() {
    const a = this.a, s = a.sim, inv = o => new THREE.Matrix4().copy(o.matrixWorld).invert(), L = (p, m) => p.clone().applyMatrix4(m), ih = inv(s.hips), id = inv(s.head), ic = inv(s.chest), o = { sk: s.sk.map(k => L(k.p, ih)), br: s.br.map(b => b.map(k => L(k.p, id))), bd: L(s.bd.p, ic), q: a.vrm.springBoneManager.joints ? [...a.vrm.springBoneManager.joints].map(j => j.bone.quaternion.clone()) : [] }
    if (a.shirt) { const { X, T1, n } = a.shirt, d = o.d = new Float32Array(n * 3), c = Math.cos(-this.yaw), z = Math.sin(-this.yaw); for (let i = 0; i < n * 3; i += 3) { const x = X[i] - T1[i], w = X[i + 2] - T1[i + 2]; d[i] = c * x + z * w; d[i + 1] = X[i + 1] - T1[i + 1]; d[i + 2] = -z * x + c * w } } return o
  }
  /** 只在画的时候往另一份样子靠过去 w 份（循环首尾、两段动作的接头用），画完要 unmix */
  mix(S, w) {
    const a = this.a, s = a.sim, N = this.phys(), J = [...a.vrm.springBoneManager.joints]; this.keep = { sk: s.sk.map(k => k.p.clone()), br: s.br.map(b => b.map(k => k.p.clone())), bd: s.bd.p.clone(), q: J.map(j => j.bone.quaternion.clone()), X: a.shirt && a.shirt.X.slice() }
    s.sk.forEach((k, i) => k.p.copy(N.sk[i]).lerp(S.sk[i], w).applyMatrix4(s.hips.matrixWorld)); /* 靠过去的裙子别让腿戳出来 */ s.caps(s.legs); s.caps(s.pel); for (let k = 0; k < 3; k++) for (const x of s.sk) if (x.r) { s.push(x.p, s.pel, .004); s.push(x.p, s.legs, x.r === 1 ? .002 : .014) } s.br.forEach((b, x) => b.forEach((k, i) => k.p.copy(N.br[x][i]).lerp(S.br[x][i], w).applyMatrix4(s.head.matrixWorld))); s.bd.p.copy(N.bd).lerp(S.bd, w).applyMatrix4(s.chest.matrixWorld); J.forEach((j, i) => j.bone.quaternion.slerp(S.q[i], w)); a.vrm.scene.updateMatrixWorld(true); s.apply()
    if (a.shirt) { const { X, T1, n } = a.shirt, c = Math.cos(this.yaw), z = Math.sin(this.yaw); for (let i = 0; i < n * 3; i += 3) { const x = N.d[i] + (S.d[i] - N.d[i]) * w, y = N.d[i + 1] + (S.d[i + 1] - N.d[i + 1]) * w, u = N.d[i + 2] + (S.d[i + 2] - N.d[i + 2]) * w; X[i] = T1[i] + c * x + z * u; X[i + 1] = T1[i + 1] + y; X[i + 2] = T1[i + 2] - z * x + c * u } a.shirt.finish() }
  }
  unmix() { const a = this.a, s = a.sim, k = this.keep; if (!k) return; s.sk.forEach((x, i) => x.p.copy(k.sk[i])); s.br.forEach((b, x) => b.forEach((y, i) => y.p.copy(k.br[x][i]))); s.bd.p.copy(k.bd);[...a.vrm.springBoneManager.joints].forEach((j, i) => j.bone.quaternion.copy(k.q[i])); if (k.X) a.shirt.X.set(k.X); a.vrm.scene.updateMatrixWorld(true); s.apply(); this.keep = null }
  /** 存下这一刻的全部状态（动作、头发、辫子、裙子、上衣），之后能原样回来，不用每段都从头热身 */
  snap() {
    const a = this.a, s = a.sim, h = a.shirt, J = [...a.vrm.springBoneManager.joints], pq = k => [k.p.clone(), k.q.clone()]
    return { me: [this.yaw, this.ty, this.go, this.tg], a: Object.fromEntries(['cur', 't', 'fade', 'fd', 'from', 'pose', 'then', 'via', 'until', 'off', 'offk'].map(k => [k, a[k]])), sk: s.sk.map(pq), br: s.br.map(b => b.map(pq)), bd: pq(s.bd), prev: s.prev && s.prev.map(m => m.clone()), cap: s.capPrev, st: s.t, j: J.map(j => [j.bone.quaternion.clone(), j._currentTail.clone(), j._prevTail.clone(), j.bone.matrix.clone(), j.bone.matrixWorld.clone()]), wind: s.wind.clone(), h: h && { ...Object.fromEntries(['X', 'Q', 'T0', 'T1', 'c0', 'c1', 'sk0', 'sk1', 'S', 'SN'].map(k => [k, h[k].slice()])), had: h.had, odd: h.odd, t: h.t } }
  }
  restore(z) {
    const a = this.a, s = a.sim, h = a.shirt, J = [...a.vrm.springBoneManager.joints], pq = (k, [p, q]) => { k.p.copy(p); k.q.copy(q) };[this.yaw, this.ty, this.go, this.tg] = z.me; Object.assign(a, z.a); if (a.off) a.off = a.off.map(o => o.slice()); a.dry = null; a.root.rotation.y = this.yaw; a.apply(a.pose); if (a.off) { a.root.updateMatrixWorld(true); const o = a.off[Math.min(Math.max(0, a.offk - 1), a.off.length - 1)]; a.splay(o[0], o[1]) } a.stand(); a.vrm.nodeConstraintManager?.update(); J.forEach((j, i) => { j.bone.quaternion.copy(z.j[i][0]); j._currentTail.copy(z.j[i][1]); j._prevTail.copy(z.j[i][2]) }); a.vrm.lookAt.applier.applyYawPitch(Math.max(-24, Math.min(24, a.gz[0])), Math.max(-14, Math.min(14, a.gz[1]))); s.sk.forEach((k, i) => pq(k, z.sk[i])); s.br.forEach((b, x) => b.forEach((k, i) => pq(k, z.br[x][i]))); pq(s.bd, z.bd); s.prev = z.prev && z.prev.map(m => m.clone()); s.capPrev = z.cap; s.t = z.st; s.wind.copy(z.wind); a.vrm.scene.updateMatrixWorld(true); s.apply(); J.forEach((j, i) => { j.bone.updateMatrix() }); a.vrm.scene.updateMatrixWorld(true)
    if (h) { for (const k of ['X', 'Q', 'T0', 'T1', 'c0', 'c1', 'sk0', 'sk1', 'S', 'SN']) h[k].set(z.h[k]); h.had = z.h.had; h.odd = z.h.odd; h.t = z.h.t; h.finish() }
  }
  /** 站着的循环走到第 t 秒的样子：从 2.5 秒前开始热身，头发衣服就都到位了 */
  idleAt(t) { this.ty = this.yaw = -.14; this.tg = this.go = 0; this.a.off = null; this.a.reset('idle'); this.a.t = (t - 2.5 + 18) % 9; for (let i = 0; i < 150; i++) this.tick(1 / 60) }
  /** 自检：手和小臂离躯干表面多远（负数是插进去了）、刘海和裙子有没有变形 */
  probe() {
    const a = this.a, s = a.sim, v = () => new THREE.Vector3(), W = n => a.vrm.humanoid.getRawBoneNode(n).getWorldPosition(v()), T = [...s.body.slice(0, 4), ...s.pel], P = []
    for (const x of ['left', 'right']) { const e = W(x + 'LowerArm'), h = W(x + 'Hand'), m = W(x + 'MiddleProximal'); P.push(['h' + x[0], h.clone().lerp(m, .6), .020], ['w' + x[0], h, .020], ['f' + x[0], e.clone().lerp(h, .55), .026]) }
    let worst = [9, '']; for (const [n, p, r] of P) for (const c of T) { const A = c.a.clone().applyMatrix4(c.par.matrixWorld), Z = c.z.clone().applyMatrix4(c.par.matrixWorld), d = Z.clone().sub(A), k = Math.max(0, Math.min(1, p.clone().sub(A).dot(d) / d.lengthSq())), g = p.distanceTo(A.addScaledVector(d, k)) - (c.ra + (c.rz - c.ra) * k) - r; if (g < worst[0]) worst = [g, n] }
    let bend = 0; for (let c = 0; c < 20; c++) for (let r = 1; r < 5; r++) { const u = s.S(c, r - 1), m = s.S(c, r), w = s.S(c, r + 1), a1 = v().subVectors(m.p, u.p).normalize(), a2 = v().subVectors(w.p, m.p).normalize(), b1 = v().subVectors(m.rest, u.rest).normalize(), b2 = v().subVectors(w.rest, m.rest).normalize(); bend = Math.max(bend, Math.abs(a1.angleTo(a2) - b1.angleTo(b2))) }
    const F = {}; for (const j of a.vrm.springBoneManager.joints) { const n = j.bone.name, k = /Hair[12]_0/.test(n) ? 'bang' : /Hair/.test(n) ? 'side' : /UpperArm/.test(n) ? 'sleeve' : 'hem', g = j.bone.quaternion.angleTo(j.initialLocalRotation || j._initialLocalRotation) * 180 / Math.PI; F[k] = Math.max(F[k] || 0, g) }
    return { gap: +worst[0].toFixed(3), who: worst[1], skirt: +(bend * 180 / Math.PI).toFixed(1), ...Object.fromEntries(Object.entries(F).map(([k, x]) => [k, +x.toFixed(1)])) }
  }
  async shot() {
    const { w, h, feet, ph, shadow } = this.o, k = this.k, c = this.out.getContext('2d'); this.stage.frame(feet, ph, this.o.pitch); this.stage.render(); c.setTransform(1, 0, 0, 1, 0, 0); c.clearRect(0, 0, this.out.width, this.out.height); c.setTransform(k, 0, 0, k, 0, 0)
    if (shadow) { const hop = Math.max(0, this.a.pose.root[1] - .985) * ph * .55, sh = 1 / (1 + hop / 26); c.save(); c.translate(feet[0], feet[1] - 2); c.scale(1, .27); const g = c.createRadialGradient(0, 0, 0, 0, 0, ph * .20); g.addColorStop(0, `rgba(6,28,44,${.46 * sh})`); g.addColorStop(.55, `rgba(6,28,44,${.22 * sh})`); g.addColorStop(1, 'rgba(6,28,44,0)'); c.fillStyle = g; c.beginPath(); c.arc(0, 0, ph * .20, 0, 7); c.fill(); c.restore() }
    c.drawImage(this.stage.r.domElement, 0, 0, w, h); const b = await new Promise(r => this.out.toBlob(r, 'image/png')); const u = new Uint8Array(await b.arrayBuffer()); let s = ''; for (let i = 0; i < u.length; i += 32768) s += String.fromCharCode.apply(null, u.subarray(i, i + 32768)); return btoa(s)
  }
}
window.Actor = Actor
