// 艾丽的布料和绳索物理（位置约束法）：百褶裙 20×6 布点、两条辫子各 9 节、胸牌一个摆。
// 能碰到大腿、小腿、胯、胸、肩、上臂；和帧率无关（固定 1/240 秒一小步）。
import * as THREE from 'three'
const V = () => new THREE.Vector3(), t1 = V(), t2 = V(), t3 = V(), t4 = V(), m1 = new THREE.Matrix4(), m2 = new THREE.Matrix4(), q1 = new THREE.Quaternion(), q2 = new THREE.Quaternion()
const COL = 20, ROW = 6, H = 1 / 240
// 辫子每一节的厚薄（半径）：上粗下细，最后一节是发尾
const KB = .045, KT = .030, BR = [.012, .0155, .0155, .015, .0145, .014, .0135, .0125, .0125]
export class AiliSim {
  constructor(vrm) {
    this.vrm = vrm; const h = vrm.humanoid, b = n => h.getRawBoneNode(n); this.b = b; const by = {}; vrm.scene.traverse(o => { if (o.isBone || o.type === 'Bone' || o.name) by[o.name] = o }); this.by = by
    vrm.scene.updateMatrixWorld(true); const wp = o => o.getWorldPosition(V())
    this.hips = b('hips'); this.head = b('head'); this.chest = b('upperChest')
    const local = (par, w) => w.clone().applyMatrix4(m1.copy(par.matrixWorld).invert())
    // 裙子
    this.sk = []; for (let c = 0; c < COL; c++) for (let r = 0; r < ROW; r++) { const n = by['J_Sec_Skirt' + String(c).padStart(2, '0') + '_' + r], w = wp(n); this.sk.push({ n, rest: w.clone(), l: local(this.hips, w), p: w.clone(), q: w.clone(), r, c }) }
    this.hipsRest = this.hips.matrixWorld.clone(); const S = (c, r) => this.sk[((c + COL) % COL) * ROW + r]; this.S = S
    this.vl = this.sk.map(k => k.r ? k.rest.distanceTo(S(k.c, k.r - 1).rest) : 0); this.hl = this.sk.map(k => k.rest.distanceTo(S(k.c + 1, k.r).rest))
    this.fr0 = this.sk.map(k => k.r < ROW - 1 ? this.frame(k, 'rest', m1).clone().invert() : null)
    // 辫子
    this.br = ['L', 'R'].map(t => { const a = []; for (let i = 0; i < 9; i++) { const n = by['J_Sec_Braid' + t + i], w = wp(n); a.push({ n, rest: w.clone(), l: local(this.head, w), p: w.clone(), q: w.clone() }) } a.len = a.map((k, i) => i ? k.rest.distanceTo(a[i - 1].rest) : 0); return a })
    this.headQ0 = this.head.getWorldQuaternion(new THREE.Quaternion()); this.headInv0 = this.headQ0.clone().invert()
    // 胸牌
    const bn = by.J_Sec_Badge1, bw = wp(bn), be = wp(by.J_Sec_Badge1_end); this.bd = { n: bn, l: local(this.chest, bw), le: local(this.chest, be), len: bw.distanceTo(be), p: be.clone(), q: be.clone(), dir0: be.clone().sub(bw).normalize() }; this.chQ0 = this.chest.getWorldQuaternion(new THREE.Quaternion()).invert()
    this.fwd = new THREE.Vector3(0, 0, 1).applyQuaternion(this.chQ0); this.chInv0 = this.chest.matrixWorld.clone().invert()
    // 碰撞体（挂在骨头上的胶囊，两端半径可以不同）
    const cap = (par, a, z, ra, rz = ra, pz = par) => ({ par, pz, a: local(par, a), z: local(pz, z), a0: a.clone(), z0: z.clone(), ra, rz, wa: V(), wz: V() }), P = n => wp(b(n)), off = (v, x, y, z) => v.clone().add(new THREE.Vector3(x, y, z))
    this.legs = []; for (const s of ['left', 'right']) { const hip = P(s + 'UpperLeg'), kn = P(s + 'LowerLeg'), an = P(s + 'Foot'), k = s === 'left' ? 1 : -1; this.legs.push(cap(b(s + 'UpperLeg'), off(hip, 0, -.012, .004), off(kn, 0, .01, .006), .086, .067), cap(b(s + 'LowerLeg'), kn, an, .062, .045), cap(b(s + 'UpperLeg'), off(hip, k * -.02, -.035, .0), off(kn, k * -.02, .03, 0), .084, .062)) }
    this.pel = [cap(this.hips, new THREE.Vector3(-.050, .872, -.003), new THREE.Vector3(.050, .872, -.003), .094)]
    const C = this.chest, v3 = (x, y, z) => new THREE.Vector3(x, y, z)
    this.body = [cap(C, v3(-.080, 1.266, .008), v3(.080, 1.266, .008), .054), cap(C, v3(-.058, 1.178, .030), v3(.058, 1.178, .030), .078), cap(b('chest'), v3(-.055, 1.085, .022), v3(.055, 1.085, .022), .082), cap(b('spine'), v3(-.055, .985, .012), v3(.055, .985, .012), .090), cap(b('neck'), v3(0, 1.31, -.030), v3(0, 1.41, -.018), .050)]
    for (const s of ['left', 'right']) { const k = s === 'left' ? 1 : -1; this.body.push(cap(b(s + 'Shoulder'), v3(k * .05, 1.302, -.004), v3(k * .115, 1.284, -.002), .036), cap(b(s + 'UpperArm'), P(s + 'UpperArm'), P(s + 'LowerArm'), .047, .036)) }
    // 辫子专用的一套：照着衣服和领子的真实表面量的（锁骨斜面、胸前、肚子、脖子、两边肩头、上臂），辫子才会真的搭在上面
    this.drape = [cap(C, v3(-.085, 1.225, .0264), v3(.085, 1.225, .0264), .045), cap(C, v3(-.070, 1.165, .060), v3(.070, 1.165, .060), .055), cap(b('chest'), v3(-.066, 1.085, .055), v3(.066, 1.085, .055), .056), cap(b('neck'), v3(0, 1.31, -.030), v3(0, 1.41, -.018), .050)]
    for (const s of ['left', 'right']) { const k = s === 'left' ? 1 : -1; this.drape.push(cap(b(s + 'Shoulder'), v3(k * .05, 1.276, -.016), v3(k * .122, 1.268, -.016), .037), cap(b(s + 'UpperArm'), P(s + 'UpperArm'), P(s + 'LowerArm'), .050, .040)) }
    // 小臂和手：扫到辫子会把辫子带开，不会从头发里穿过去
    this.arms = []; for (const s of ['left', 'right']) { const e = P(s + 'LowerArm'), h = P(s + 'Hand'), m = P(s + 'MiddleProximal'); this.arms.push(cap(b(s + 'LowerArm'), e.clone().lerp(h, .25), h, .030, .024), cap(b(s + 'Hand'), h, h.clone().lerp(m, 1.35), .025, .021)) }
    // 真正的小臂、手掌、手指有多粗（上面那两节故意放宽了），只用来判断手和辫子谁在前
    this.limbs = ['left', 'right'].map(s => { const J = n => b(s + n), S = (f, g, r, q, over = 0) => { const a = wp(J(f)), z = wp(J(g)); return cap(J(f), a, z.clone().add(z.clone().sub(a).multiplyScalar(over)), r, q, J(g)) }
      return [S('LowerArm', 'Hand', .029, .022), S('Hand', 'IndexProximal', .019, .015), S('Hand', 'LittleProximal', .019, .014), ...['Index', 'Middle', 'Ring', 'Little'].flatMap(f => [S(f + 'Proximal', f + 'Intermediate', .0095, .009), S(f + 'Intermediate', f + 'Distal', .009, .007, .8)]), S('ThumbMetacarpal', 'ThumbProximal', .013, .011), S('ThumbProximal', 'ThumbDistal', .011, .008, .8)] })
    this.eye = null
    this.wind = V(); this.acc = 0; this.t = 0
  }
  frame(k, key, out) {   // 每个布点的朝向：沿布往下 + 朝外法线
    const S = this.S, d = t1.copy(S(k.c, k.r + 1)[key]).sub(k[key]).normalize(), a = t2.copy(S(k.c + 1, k.r)[key]).add(S(k.c + 1, k.r + 1)[key]).sub(S(k.c - 1, k.r)[key]).sub(S(k.c - 1, k.r + 1)[key]).normalize(), n = t3.crossVectors(a, d).normalize(); a.crossVectors(d, n).normalize(); return out.makeBasis(a, d, n)
  }
  caps(L) { for (const c of L) { c.wa.copy(c.a).applyMatrix4(c.par.matrixWorld); c.wz.copy(c.z).applyMatrix4(c.pz.matrixWorld) } }
  push(p, L, m, prev, fr = 0) {
    for (const c of L) { const ab = t1.copy(c.wz).sub(c.wa), l2 = ab.lengthSq() || 1e-9, k = Math.min(1, Math.max(0, t2.copy(p).sub(c.wa).dot(ab) / l2)), o = t2.copy(c.wa).addScaledVector(ab, k), r = c.ra + (c.rz - c.ra) * k + m, d = t3.copy(p).sub(o), l = d.length(); if (l < r && l > 1e-6) { p.copy(o).addScaledVector(d, r / l); if (fr && prev) prev.lerp(p, fr) } }
  }
  /** 辫子上的取样点：[第几节, 往下一节走多少, 多粗, 前后挪的时候这里挪几成] */
  spots() { return this.spot || (this.spot = [[2, 0, .0280], [2, .5, .0272], [3, 0, .0264], [3, .5, .0257], [4, 0, .0250], [4, .5, .0243], [5, 0, .0237], [5, .5, .0231], [6, 0, .0225], [6, .5, .0218], [7, 0, .0175], [7, .22, .0250], [7, .45, .0275], [7, .72, .0225], [8, 0, .012]].map(([j, u, r]) => [j, u, r, this.bend(j + u)])) }
  bend(j) { const t = Math.max(0, Math.min(1, (j - .5) / 4.5)); return t * t * (3 - 2 * t) }
  /** 从镜头看，每根辫子和两只手臂叠在一起的地方：[画面里隔多远, 手臂比辫子远多少, 两个加起来多粗, 前后挪的时候这里挪几成]；
   *  back[x]=最多能往后挪多少，再多就陷进身体 */
  lanes() {
    const p = V(), ray = V(), A = V(), B = V(), C = V(), hit = [[], []], back = [.075, .075]; this.vrm.scene.updateMatrixWorld(true); this.limbs.forEach(L => this.caps(L)); this.caps(this.drape)
    for (let x = 0; x < 2; x++) for (const [j, u, r, f] of this.spots()) {
      const a = this.br[x]; p.copy(a[j].p); if (u) p.lerp(a[j + 1].p, u); ray.copy(p).sub(this.eye).normalize()
      for (let k = 0; k < 2; k++) for (const c of this.limbs[k]) {
        A.copy(c.wa).sub(p); B.copy(c.wz).sub(p); const az = A.dot(ray), bz = B.dot(ray); A.addScaledVector(ray, -az); B.addScaledVector(ray, -bz).sub(A)
        const t = Math.min(1, Math.max(0, -A.dot(B) / (B.lengthSq() || 1e-9))), d = A.addScaledVector(B, t).length(), R = r + c.ra + (c.rz - c.ra) * t + .003; if (d < R) hit[x].push([d, az + (bz - az) * t, R, f])
      }
      if (j > 3) for (let q = .004; q <= back[x]; q += .004) { A.copy(p).addScaledVector(ray, q * f); for (const c of this.drape.slice(0, 5)) { B.copy(c.wz).sub(c.wa); const t = Math.min(1, Math.max(0, C.copy(A).sub(c.wa).dot(B) / B.lengthSq())); if (A.distanceTo(C.copy(c.wa).addScaledVector(B, t)) < c.ra + (c.rz - c.ra) * t + r * .55) { back[x] = q - .004; break } } }
    }
    return [hit, back]
  }
  reset() { this.vrm.scene.updateMatrixWorld(true); for (const k of this.sk) { k.p.copy(k.l).applyMatrix4(this.hips.matrixWorld); k.q.copy(k.p) } for (const a of this.br) for (const k of a) { k.p.copy(k.l).applyMatrix4(this.head.matrixWorld); k.q.copy(k.p) } this.bd.p.copy(this.bd.le).applyMatrix4(this.chest.matrixWorld); this.bd.q.copy(this.bd.p); this.prev = null }
  step(dt) {
    this.vrm.scene.updateMatrixWorld(true); const now = [this.hips, this.head, this.chest].map(o => o.matrixWorld.clone()), pr = this.prev || now; this.prev = now
    this.caps(this.legs); this.caps(this.pel); this.caps(this.body); this.caps(this.arms); this.caps(this.drape); const snap = L => L.map(c => [c.wa.clone(), c.wz.clone()]), cur = [this.legs, this.pel, this.body, this.arms, this.drape].map(snap), old = this.capPrev || cur; this.capPrev = cur
    const n = Math.max(1, Math.round(dt / H)), h = dt / n, pa = V(), pb = V(), tg = V(), wv = V()
    for (let i = 1; i <= n; i++) {
      const k = i / n; this.t += h; [this.legs, this.pel, this.body, this.arms, this.drape].forEach((L, x) => L.forEach((c, y) => { c.wa.lerpVectors(old[x][y][0], cur[x][y][0], k); c.wz.lerpVectors(old[x][y][1], cur[x][y][1], k) }))
      const at = (l, x, o) => { pa.copy(l).applyMatrix4(pr[x]); pb.copy(l).applyMatrix4(now[x]); return o.lerpVectors(pa, pb, k) }
      wv.copy(this.wind).multiplyScalar(1 + .35 * Math.sin(this.t * 7.1) + .2 * Math.sin(this.t * 13.7))
      // —— 裙子
      const g = -9.8 * h * h, damp = Math.pow(.0022, h)
      for (const s of this.sk) {
        at(s.l, 0, tg); if (s.r === 0) { s.q.copy(s.p); s.p.copy(tg); (s.g || (s.g = V())).copy(tg); continue }
        const vx = (s.p.x - s.q.x) * damp, vy = (s.p.y - s.q.y) * damp, vz = (s.p.z - s.q.z) * damp; s.q.copy(s.p); s.p.x += vx + wv.x * h * h; s.p.y += vy + g * .62 + wv.y * h * h; s.p.z += vz + wv.z * h * h
        s.p.lerp(tg, [0, .085, .034, .017, .010, .007][s.r])            // 褶裙自己有挺度，会回到原形
        ;(s.g || (s.g = V())).copy(tg)
      }
      for (let it = 0; it < 3; it++) {
        for (const s of this.sk) if (s.r) { const u = this.S(s.c, s.r - 1), d = t1.copy(s.p).sub(u.p), l = d.length(), L = this.vl[s.c * ROW + s.r], e = (l - L) / l; if (s.r === 1) s.p.addScaledVector(d, -e); else { s.p.addScaledVector(d, -e * .62); u.p.addScaledVector(d, e * .38) } }
        for (const s of this.sk) if (s.r && s.r < ROW - 1) { const u = this.S(s.c, s.r - 1), w = this.S(s.c, s.r + 1), m = t1.copy(u.p).add(w.p).multiplyScalar(.5).sub(s.p).sub(t2.copy(u.g).add(w.g).multiplyScalar(.5).sub(s.g)); s.p.addScaledVector(m, .42); w.p.addScaledVector(m, -.21); if (s.r > 1) u.p.addScaledVector(m, -.21) }   // 褶子是熨过的，不会上下拧成波浪
        for (const s of this.sk) if (s.r) { const u = this.S(s.c + 1, s.r), d = t1.copy(u.p).sub(s.p), l = d.length(), L = this.hl[s.c * ROW + s.r], mx = L * 1.42, mn = L * .62, w = l > mx ? (l - mx) / l * .5 : l < mn ? (l - mn) / l * .5 : (l - L) / l * .02; s.p.addScaledVector(d, w); u.p.addScaledVector(d, -w) }
        for (const s of this.sk) if (s.r) { this.push(s.p, this.pel, .004, s.q); this.push(s.p, this.legs, s.r === 1 ? .002 : .012, s.q, .12) }
      }
      // —— 辫子
      const db = Math.pow(.010, h), fo = at(this.fo || (this.fo = V().set(0, 1.29, 0).applyMatrix4(this.chInv0)), 2, V()), ff = V().copy(this.fwd).transformDirection(now[2])
      for (const a of this.br) {
        a.forEach((s, j) => { at(s.l, 1, tg); (s.g || (s.g = V())).copy(tg); if (j === 0) { s.q.copy(s.p); s.p.copy(tg); return } const vx = (s.p.x - s.q.x) * db, vy = (s.p.y - s.q.y) * db, vz = (s.p.z - s.q.z) * db; s.q.copy(s.p); s.p.x += vx + wv.x * .5 * h * h; s.p.y += vy + g; s.p.z += vz + wv.z * .5 * h * h; s.p.lerp(tg, [0, .10, .030, .010, .005, .003, .002, .0015, .001][j]) })
        for (let it = 0; it < 5; it++) {
          for (let j = 1; j < 9; j++) { const s = a[j], u = a[j - 1], d = t1.copy(s.p).sub(u.p), l = d.length(), e = (l - a.len[j]) / l; if (j === 1) s.p.addScaledVector(d, -e); else { s.p.addScaledVector(d, -e * .6); u.p.addScaledVector(d, e * .4) } }
          for (let j = 1; j < 8; j++) { const s = a[j], u = a[j - 1], w = a[j + 1], k = j < 7 ? KB : KT, m = t1.copy(u.p).add(w.p).multiplyScalar(.5).sub(s.p).sub(t2.copy(u.g).add(w.g).multiplyScalar(.5).sub(s.g)); s.p.addScaledVector(m, k); u.p.addScaledVector(m, j > 1 ? -k / 2 : 0); w.p.addScaledVector(m, -k / 2) }   // 抗弯：弯了会回到搭在锁骨上的样子，不是回到一根直棍
          for (let j = 1; j < 9; j++) { if (j > 2 && !this.freeHair) this.push(a[j].p, this.arms, j > 7 ? .006 : .0115, a[j].q, .04); this.push(a[j].p, this.drape, BR[j], a[j].q, .10); if (j > 2) { const d = t1.copy(a[j].p).sub(fo).dot(ff); if (d < .006) a[j].p.addScaledVector(ff, (.006 - d) * .5) }   /* 不会甩到肩膀后面去 */ }
        }
      }
      // —— 胸牌
      const B = this.bd, an = at(B.l, 2, V()), nf = t4.copy(this.fwd).transformDirection(now[2]), bdm = Math.pow(.004, h), vx = (B.p.x - B.q.x) * bdm, vy = (B.p.y - B.q.y) * bdm, vz = (B.p.z - B.q.z) * bdm; B.q.copy(B.p); B.p.x += vx; B.p.y += vy + g * 1.25; B.p.z += vz
      for (let it = 0; it < 2; it++) { const d = t1.copy(B.p).sub(an); B.p.copy(an).addScaledVector(d, B.len / d.length()); const f = t1.copy(B.p).sub(an).dot(nf); if (f < .003) B.p.addScaledVector(nf, .003 - f); this.push(B.p, this.body, .012, B.q, .05) }
    }
    this.apply()
  }
  apply() {
    const set = (n, par, pos, q) => { m1.compose(pos, q, t4.set(1, 1, 1)); m2.copy(par.matrixWorld).invert().multiply(m1); m2.decompose(n.position, n.quaternion, n.scale); n.scale.set(1, 1, 1); n.updateMatrix() }
    this.sk.forEach((k, i) => { if (k.r < ROW - 1) { this.frame(k, 'p', m1); m1.multiply(this.fr0[i]); q1.setFromRotationMatrix(m1); set(k.n, this.hips, k.p, q1) } })
    const hq = q2.setFromRotationMatrix(this.head.matrixWorld).multiply(this.headInv0).clone()
    for (const a of this.br) for (let j = 0; j < 9; j++) { const u = a[Math.min(j, 7)], w = a[Math.min(j, 7) + 1], d0 = t1.copy(w.rest).sub(u.rest).normalize().applyQuaternion(hq), d = t2.copy(w.p).sub(u.p).normalize(), q = q1.setFromUnitVectors(d0, d).multiply(hq); set(a[j].n, this.head, a[j].p, q) }
    const B = this.bd, an = t3.copy(B.l).applyMatrix4(this.chest.matrixWorld).clone(), cq = q2.setFromRotationMatrix(this.chest.matrixWorld).multiply(this.chQ0).clone(), d0 = t1.copy(B.dir0).applyQuaternion(cq), d = t2.copy(B.p).sub(an).normalize(); set(B.n, this.chest, an, q1.setFromUnitVectors(d0, d).multiply(cq))
    this.vrm.scene.updateMatrixWorld(true)
  }
}
