// 第十轮画质：真的投影（刘海落在额头、下巴落在脖子、辫子和手臂落在衣服、裙子落在腿上）、
// 上衣用真的布、明暗分三层、边缘的天光和从海面反上来的光。
import * as THREE from 'three'
import { Shirt } from './shirt.js'
const C = (r, g, b) => new THREE.Vector3(r, g, b)
// 每种材质：两道明暗交界（位置、软硬）、暗部颜色（乘在贴图上）、天光、反光
export const TONE = {
  skin: { t: [-.04, .16, .30, .30], mid: .72, shade: C(.93, .62, .50), sky: .10, up: .10, vol: .07 },
  face: { t: [-.42, .12, -.10, .25], mid: .86, shade: C(.97, .73, .64), sky: 0, up: 0 },
  shirt: { t: [.10, .13, .40, .22], mid: .56, shade: C(.44, .62, .52), sky: .16, up: .10, vol: .26 },
  cloth: { t: [.08, .12, .40, .26], mid: .60, shade: C(.50, .56, .68), sky: .22, up: .12, vol: .16 },
  white: { t: [.02, .14, .34, .30], mid: .70, shade: C(.66, .74, .86), sky: .10, up: .06, vol: .10 },
  hair: { t: [-.02, .18, .40, .30], mid: .62, shade: C(.55, .46, .50), sky: 0, up: .05, vol: .14 },
  shoe: { t: [.02, .10, .42, .20], mid: .55, shade: C(.44, .40, .46), sky: .18, up: .12 },
}
function style(x, k) {
  const o = TONE[k]; x.uniforms.uTone = { value: new THREE.Vector4(...o.t) }; x.uniforms.uMid = { value: o.mid }; x.uniforms.uShade = { value: o.shade }; x.uniforms.uSky = { value: o.sky }; x.uniforms.uUp = { value: o.up }; x.uniforms.uVol = { value: o.vol ?? .0 }
  let f = x.fragmentShader
  f = f.replace('float linearstep(', 'uniform vec4 uTone; uniform float uMid, uSky, uUp, uVol; uniform vec3 uShade; float gLit = 1.0;\nfloat linearstep(')
  f = f.replace(/float shading = getShading\( dotNL, shadow, material\.shadingShift \);\s*\/\/ toon shaded diffuse\s*reflectedLight\.directDiffuse \+= getDiffuse\( material, shading, directLight\.color \);/g, `
    float s1 = smoothstep( uTone.x - uTone.y, uTone.x + uTone.y, dotNL ) * shadow, s2 = smoothstep( uTone.z - uTone.w, uTone.z + uTone.w, dotNL );
    float shading = s1 * mix( uMid, 1.0, s2 ); gLit = shading;
    float vol = smoothstep( -.25, .98, dotNL ); reflectedLight.directDiffuse += directLight.color * BRDF_Lambert( material.diffuseColor * mix( uShade, vec3( 1.0 ), shading ) * mix( vec3( 1.0 - uVol, 1.0 - uVol * .72, 1.0 - uVol * .45 ), vec3( 1.0 + uVol * .30 ), vol ) );`)
  f = f.replace('gl_FragColor = vec4( col, diffuseColor.a );', `
    vec3 gN = normalize( normal ), gV = normalize( vViewPosition ); float gF = 1.0 - saturate( dot( gN, gV ) );
    col += uSky * vec3( .62, .86, 1.0 ) * pow( gF, 3.2 ) * ( .35 + .65 * saturate( gN.y * .6 + .4 ) ) * ( .25 + .75 * gLit );
    col += uUp * vec3( .30, .62, .80 ) * saturate( - gN.y * .9 + .12 ) * ( 1.0 - .6 * gLit ) * ( .35 + diffuseColor.rgb );
    gl_FragColor = vec4( col, diffuseColor.a );`)
  if (!/uShade, vec3/.test(f) || !/gF, 3\.2/.test(f)) console.log('没有改成', x.name)
  x.fragmentShader = f; x.needsUpdate = true
}
/** 鬓角：从刘海底下往后梳、盖过耳朵上沿的几缕，补上鬓角那块露出来的头皮 */
function temples(aili) {
  let ref, sk; aili.vrm.scene.traverse(m => { if (m.isSkinnedMesh && /^Hair_00/.test([].concat(m.material)[0].name) && m.name !== 'Hair') { ref = m; sk = m.skeleton } if (m.name === 'Body_4') { const g = m.geometry, P = g.attributes.position, I = g.index.array; /* 盖帽边上那块零碎的三角 */ for (let i = 0; i < I.length; i += 3) { const y = Math.max(P.getY(I[i]), P.getY(I[i + 1]), P.getY(I[i + 2])), x = Math.min(...[0, 1, 2].map(k => Math.abs(P.getX(I[i + k])))), z = Math.max(...[0, 1, 2].map(k => P.getZ(I[i + k]))); if (y < 1.4905 && x > .072 && z > -.012) I[i + 1] = I[i + 2] = I[i] } g.index.needsUpdate = true } })
  const head = aili.vrm.humanoid.getRawBoneNode('head'), inv = sk.boneInverses[sk.bones.indexOf(head)], HC = C(0, 1.473, -.013), HA = C(.1045, .1440, .1215), P = [], N = [], U = [], I = []
  for (const sd of [1, -1]) { const G = C(sd * .0828, 1.3929, -.0207), g1 = G.clone().sub(HC).divide(HA).normalize(), L = 7; for (let k = 0; k < L; k++) {
    const el = (54 + 5.0 * k) * Math.PI / 180, s0 = C(sd * .30, Math.sin(el), Math.cos(el)).normalize(), w = Math.acos(s0.dot(g1)), n = 22, m = 8, base = P.length / 3, c = [], fr = []; for (let i = 0; i <= n; i++) { const t = i / n, u = s0.clone().multiplyScalar(Math.sin((1 - t) * w) / Math.sin(w)).addScaledVector(g1, Math.sin(t * w) / Math.sin(w)), lift = .0038 + .0016 * (k % 2) + .004 * Math.sin(Math.PI * t); c.push(HC.clone().add(C(u.x * (HA.x + lift), u.y * (HA.y + lift), u.z * (HA.z + lift)))); fr.push(C(u.x / HA.x, u.y / HA.y, u.z / HA.z).normalize()) }
    for (let i = 0; i <= n; i++) { const t = i / n, T = c[Math.min(n, i + 1)].clone().sub(c[Math.max(0, i - 1)]).normalize(), B = T.clone().cross(fr[i]).normalize(), O = B.clone().cross(T).normalize(), wd = .0135 * Math.pow(Math.sin(Math.PI * Math.min(1, .16 + t * .74)), .8), th = .0036 * Math.sin(Math.PI * Math.min(1, .12 + t * .8)); for (let j = 0; j <= m; j++) { const a = j / m * 2 * Math.PI, q = c[i].clone().addScaledVector(B, Math.cos(a) * wd).addScaledVector(O, Math.sin(a) * th), nn = B.clone().multiplyScalar(Math.cos(a) * th).addScaledVector(O, Math.sin(a) * wd).normalize(); q.applyMatrix4(inv); nn.transformDirection(inv); P.push(q.x, q.y, q.z); N.push(nn.x, nn.y, nn.z); U.push(.08 * k + .1 * j / m, .06 + .8 * t); if (i < n && j < m) { const x = base + i * (m + 1) + j, y = x + m + 1; I.push(x, y, x + 1, x + 1, y, y + 1) } } } } }
  // 左右两边镜像，面的朝向会反；反了描边就成了一整条黑的，按法线统一
  for (let i = 0; i < I.length; i += 3) { const v = k => new THREE.Vector3(...P.slice(I[i + k] * 3, I[i + k] * 3 + 3)), a = v(0), c = v(1).sub(a).cross(v(2).sub(a)), n = new THREE.Vector3(...N.slice(I[i] * 3, I[i] * 3 + 3)); if (c.dot(n) < 0) [I[i + 1], I[i + 2]] = [I[i + 2], I[i + 1]] }
  const g = new THREE.BufferGeometry(); g.setAttribute('position', new THREE.Float32BufferAttribute(P, 3)); g.setAttribute('normal', new THREE.Float32BufferAttribute(N, 3)); g.setAttribute('uv', new THREE.Float32BufferAttribute(U, 2)); g.setIndex(I); const M = [].concat(ref.material).map(m => { const x = m.clone(); x.isOutline = m.isOutline; return x }); M.forEach((_, i) => g.addGroup(0, I.length, i)); const o = new THREE.Mesh(g, M); o.name = 'Temples'; o.frustumCulled = false; head.add(o)
}
export async function dress(stage, aili, o = {}) {
  const { shadow = 1, cloth = 1, tone = 1 } = o, r = stage.r, key = stage.key
  if (o.key) key.position.set(...o.key); else key.position.set(-1.5, 3.3, 2.2)
  if (shadow) {
    r.shadowMap.enabled = true; r.shadowMap.type = THREE.PCFShadowMap; key.castShadow = true; const s = key.shadow; s.mapSize.set(2048, 2048); const c = s.camera; c.left = -.75; c.right = .75; c.top = 1.05; c.bottom = -1.0; c.near = .5; c.far = 7; s.bias = o.bias ?? -.0004; s.normalBias = o.nb ?? .004; s.radius = o.radius ?? 1.25; const d = key.position.clone(); key.target.position.set(0, .85, 0); key.position.copy(d).add(new THREE.Vector3(0, .0, 0)); stage.s.add(key.target); c.updateProjectionMatrix()
  }
  const line = n => /Tops/.test(n) ? 0x47610f : /SKIN/.test(n) ? 0x9a5744 : /HAIR/.test(n) ? 0x1b0d0a : /Sock|Badge/.test(n) ? 0x6f7f92 : /Loafer/.test(n) ? 0x1a0b08 : 0x0a1622
  // 上衣底下的身体不画：看不到，动起来还会戳出来
  aili.vrm.scene.traverse(m => { if (m.name !== 'Body_1') return; const g = m.geometry, P = g.attributes.position, I = g.index.array, K = [], G = []; for (const r of g.groups) { const at = K.length; for (let i = r.start; i < r.start + r.count; i += 3) { let lo = 9, hi = -9, ax = 0, rn = 9, zz = 0; for (let k = 0; k < 3; k++) { const x = P.getX(I[i + k]), y = P.getY(I[i + k]), z = P.getZ(I[i + k]); lo = Math.min(lo, y); hi = Math.max(hi, y); ax = Math.max(ax, Math.abs(x)); rn = Math.min(rn, Math.hypot(x / .062, (z + .018) / .053)); zz += z / 3 } const front = zz > 0 && ax < .062 && lo > 1.215; if (lo > 1.10 && hi < 1.342 && ax < .235 && rn > 1.12 && !front) continue; K.push(I[i], I[i + 1], I[i + 2]) } G.push([at, K.length - at, r.materialIndex]) } g.setIndex(K); g.clearGroups(); G.forEach(r => g.addGroup(...r)) })
  const top = await new THREE.TextureLoader().loadAsync('tex10/tops.png'); top.flipY = false; top.colorSpace = THREE.SRGBColorSpace; top.anisotropy = 8
  const mouth = await new THREE.TextureLoader().loadAsync('tex10/mouth.png'); mouth.flipY = false; mouth.colorSpace = THREE.SRGBColorSpace
  aili.vrm.scene.traverse(m => { if (m.isMesh) for (const x of [].concat(m.material)) if (/^FaceMouth/.test(x.name)) { x.map = x.shadeMultiplyTexture = mouth; x.shadeColorFactor.set(0xffffff); x.needsUpdate = true } })
  // 下巴的影子落在脖子上：脸自己不投影（鼻子会在脸上留黑块），用缩小一圈的脸来投
  { const f = []; aili.vrm.scene.traverse(m => { if (m.isSkinnedMesh && /^Face_00/.test([].concat(m.material)[0].name)) f.push(m) }); for (const m of f) { const g = new THREE.BufferGeometry(), P = m.geometry.attributes.position, A = new Float32Array(P.count * 3), c = [0, 1.455, -.012], head = aili.vrm.humanoid.getRawBoneNode('head'), hi = m.skeleton.bones.indexOf(head), v = new THREE.Vector3(); for (let i = 0; i < P.count; i++) { v.fromBufferAttribute(P, i); for (let k = 0; k < 3; k++) { const e = v.getComponent(k) - c[k]; v.setComponent(k, c[k] + e * .955) } v.applyMatrix4(m.skeleton.boneInverses[hi]); v.toArray(A, i * 3) } g.setAttribute('position', new THREE.BufferAttribute(A, 3)); g.setIndex(m.geometry.index); const o2 = new THREE.Mesh(g, new THREE.MeshBasicMaterial({ colorWrite: false, depthWrite: false, side: THREE.DoubleSide })); o2.castShadow = true; o2.frustumCulled = false; o2.name = 'JawShadow'; head.add(o2) } }
  temples(aili)
  // 耳朵贴近一点，耳尖不会从头发外面冒出来
  aili.vrm.scene.traverse(m => { if (!m.isSkinnedMesh || !/^Face_00/.test([].concat(m.material)[0].name)) return; const P = m.geometry.attributes.position; for (let i = 0; i < P.count; i++) { const x = P.getX(i), a = Math.abs(x), y = P.getY(i), z = P.getZ(i); if (a > .090 && y > 1.38 && y < 1.52 && z < .035) P.setX(i, Math.sign(x) * (.090 + (a - .090) * .5)) } P.needsUpdate = true })
  // 小腿和脚踝收细一点点，袜子跟着收
  { const w = n => { const b = aili.vrm.humanoid.getRawBoneNode(n); let sk; aili.vrm.scene.traverse(m => { if (m.name === 'Body_1') sk = m.skeleton }); return new THREE.Vector3().setFromMatrixPosition(sk.boneInverses[sk.bones.indexOf(b)].clone().invert()) }, Y = [[.03, .97], [.075, .90], [.13, .865], [.20, .90], [.28, .945], [.36, .975], [.44, 1]], f = y => { if (y <= Y[0][0] || y >= .44) return 1; let i = 0; while (y > Y[i + 1][0]) i++; const t = (y - Y[i][0]) / (Y[i + 1][0] - Y[i][0]); return Y[i][1] + (Y[i + 1][1] - Y[i][1]) * t * t * (3 - 2 * t) }; const ax = ['left', 'right'].map(s => [w(s + 'LowerLeg'), w(s + 'Foot')])
    if (o.legs !== 0) aili.vrm.scene.traverse(m => { if (m.name !== 'Body_1' && !(m.isMesh && /^Sock/.test([].concat(m.material)[0].name))) return; const g = m.geometry = m.geometry.clone(), P = g.attributes.position; for (let i = 0; i < P.count; i++) { const y = P.getY(i), k = f(y); if (k === 1) continue; const x = P.getX(i); const [a, b] = ax[(x > 0) === (ax[0][0].x > 0) ? 0 : 1], t = (y - b.y) / (a.y - b.y), cx = b.x + (a.x - b.x) * t, cz = b.z + (a.z - b.z) * t; P.setX(i, cx + (x - cx) * k); P.setZ(i, cz + (P.getZ(i) - cz) * k) } }) }
  const kind = n => /^Face_00/.test(n) ? 'face' : /SKIN/.test(n) ? 'skin' : /HAIR/.test(n) ? 'hair' : /^Tops/.test(n) ? 'shirt' : /Sock|Badge/.test(n) ? 'white' : /Loafer/.test(n) ? 'shoe' : 'cloth'
  aili.vrm.scene.traverse(m => {
    if (!m.isMesh || m.name === 'JawShadow') return; const M = [].concat(m.material), n = M[0].name, face = /^(FaceMouth|EyeIris|EyeWhite|FaceEyeline|FaceBrow|EyeHighlight)/.test(n)
    m.castShadow = !face && !/^Face_00/.test(n) && !/^Lanyard/.test(n); m.receiveShadow = !face
    for (const x of M) if (x.isOutline) x.outlineColorFactor.set(line(n))
    if (tone && !face && !(cloth && /^Tops/.test(n))) for (const x of M) if (!x.isOutline && !x.uniforms.uTone) style(x, kind(n))
  })
  if (cloth) {
    const sh = aili.shirt = new Shirt(aili.vrm, aili.sim, stage.s, o.sh || {}), st = aili.sim.step.bind(aili.sim), rs = aili.sim.reset.bind(aili.sim); aili.sim.step = dt => { st(dt); if (!aili.hairOnly) sh.step(dt) }; aili.sim.reset = () => { rs(); aili.vrm.scene.updateMatrixWorld(true); aili.sim.caps(aili.sim.legs); aili.sim.caps(aili.sim.pel); aili.sim.caps(aili.sim.body); sh.reset() }
    sh.mesh.material = [].concat(sh.src.material).map(m => { const x = m.clone(); x.isOutline = m.isOutline; x.vertexColors = !m.isOutline; x.map = x.shadeMultiplyTexture = top; x.alphaTest = .5; if (!m.isOutline) { if (o.grey) { x.map = null; x.shadeMultiplyTexture = null } if (tone) style(x, 'shirt') } x.needsUpdate = true; return x })
  }
}
