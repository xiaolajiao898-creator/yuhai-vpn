// 官网首页：艾丽站在海图星球上。动作素材和星球着色器都来自 App（scripts/assets.mjs）。
// 先显示两张静态图（星球、艾丽）；页面忙完了再换成会动的艾丽。
// 点了「看她跑一趟」才去取跑步动作和海岸线图，星球这时才真的转起来。
// 系统开了「减少动态效果」、或者省流量模式，就只留静态图。
(() => {
  'use strict';
  const host = document.querySelector('[data-stage]');
  if (!host || !window.createImageBitmap) return;
  const calm = matchMedia('(prefers-reduced-motion: reduce)');
  const net = navigator.connection || {};
  if (calm.matches || net.saveData || /2g/.test(net.effectiveType || '')) return;

  // ---------- 画面摆在哪里：和静态图同一套坐标，按 object-fit: cover 的规则缩放 ----------
  const SCENES = {
    wide: { w: 1920, h: 900, px: 0.75, py: 0.5, cx: 1341, limb: 669, r: 1185, fx: 1447, fy: 709, ph: 521 },
    tall: { w: 900, h: 560, px: 0.5, py: 0.5, cx: 450, limb: 397, r: 760, fx: 458, fy: 441, ph: 372 },
  };
  const wide = matchMedia('(min-width: 900px)');
  function place() {
    const s = SCENES[wide.matches ? 'wide' : 'tall'];
    const w = host.clientWidth, h = host.clientHeight;
    const k = Math.max(w / s.w, h / s.h);
    const x = (w - s.w * k) * s.px, y = (h - s.h * k) * s.py;
    return { w, h, k, cx: x + s.cx * k, limb: y + s.limb * k, r: s.r * k, fx: x + s.fx * k, fy: y + s.fy * k, ph: s.ph * k };
  }

  // ---------- 三维小工具，和 App 的 planet_math.dart 一致 ----------
  const dot = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
  const cross = (a, b) => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
  const mul = (a, k) => [a[0] * k, a[1] * k, a[2] * k];
  const add = (a, b) => [a[0] + b[0], a[1] + b[1], a[2] + b[2]];
  const unit = (a) => mul(a, 1 / (Math.hypot(a[0], a[1], a[2]) || 1));
  const geo = (lat, lon) => {
    const a = lat * Math.PI / 180, o = lon * Math.PI / 180;
    return [Math.cos(a) * Math.cos(o), Math.cos(a) * Math.sin(o), Math.sin(a)];
  };
  const q4 = (q) => { const l = Math.hypot(...q); return q.map((v) => v / l); };
  const qmul = (a, b) => [
    a[3] * b[0] + a[0] * b[3] + a[1] * b[2] - a[2] * b[1],
    a[3] * b[1] - a[0] * b[2] + a[1] * b[3] + a[2] * b[0],
    a[3] * b[2] + a[0] * b[1] - a[1] * b[0] + a[2] * b[3],
    a[3] * b[3] - a[0] * b[0] - a[1] * b[1] - a[2] * b[2],
  ];
  const qaxis = (n, angle) => [...mul(n, Math.sin(angle / 2)), Math.cos(angle / 2)];
  const between = (from, to) => q4([...cross(from, to), 1 + dot(from, to)]);
  const basis = ([x, y, z, w]) => [
    [1 - 2 * (y * y + z * z), 2 * (x * y + z * w), 2 * (x * z - y * w)],
    [2 * (x * y - z * w), 1 - 2 * (x * x + z * z), 2 * (y * z + x * w)],
    [2 * (x * z + y * w), 2 * (y * z - x * w), 1 - 2 * (x * x + y * y)],
  ];
  const rotate = (q, v) => { const [a, b, c] = basis(q); return add(add(mul(a, v[0]), mul(b, v[1])), mul(c, v[2])); };
  function slerp(a, b, t) {
    let d = a.reduce((s, v, i) => s + v * b[i], 0);
    if (d < 0) { b = b.map((v) => -v); d = -d; }
    if (d > 0.9995) return q4(a.map((v, i) => v + (b[i] - v) * t));
    const w = Math.acos(d), s = Math.sin(w);
    return a.map((v, i) => (Math.sin((1 - t) * w) * v + Math.sin(t * w) * b[i]) / s);
  }
  function fromBasis(bx, by, bz) {
    const m = [[bx[0], by[0], bz[0]], [bx[1], by[1], bz[1]], [bx[2], by[2], bz[2]]];
    const t = m[0][0] + m[1][1] + m[2][2];
    if (t > 0) {
      const s = Math.sqrt(t + 1) * 2;
      return q4([(m[2][1] - m[1][2]) / s, (m[0][2] - m[2][0]) / s, (m[1][0] - m[0][1]) / s, s / 4]);
    }
    const i = m[0][0] > m[1][1] && m[0][0] > m[2][2] ? 0 : (m[1][1] > m[2][2] ? 1 : 2);
    const a = (i + 1) % 3, b = (i + 2) % 3;
    const s = Math.sqrt(1 + m[i][i] - m[a][a] - m[b][b]) * 2, q = [0, 0, 0, 0];
    q[i] = s / 4;
    q[a] = (m[a][i] + m[i][a]) / s;
    q[b] = (m[b][i] + m[i][b]) / s;
    q[3] = (m[b][a] - m[a][b]) / s;
    return q4(q);
  }
  // 她往画面左前方跑，和跑步画面里身体的朝向一致。
  const runWay = (foot) => {
    const f = [-Math.sin(0.8), 0, Math.cos(0.8)];
    return unit(add(f, mul(foot, -dot(f, foot))));
  };
  // 让地面上的 where 转到脚下，travel 是前进方向。
  function orient(where, travel, foot) {
    const vN = unit(cross(foot, runWay(foot))), vT = cross(vN, foot);
    const gT = unit(add(travel, mul(where, -dot(where, travel)))), gN = cross(where, gT);
    const axis = (i) => add(add(mul(where, foot[i]), mul(gT, vT[i])), mul(gN, vN[i]));
    return fromBasis(axis(0), axis(1), axis(2));
  }
  const heading = (from, to) => unit(cross(unit(cross(from, to)), from));
  const smooth = (a, b, x) => { const t = Math.min(1, Math.max(0, (x - a) / (b - a))); return t * t * (3 - 2 * t); };

  // ---------- 动作：一个文件是一串透明画面 ----------
  // 时间按「格」走，一秒 fps 格；动得慢的地方几格才一帧，t 是每一帧从第几格开始。
  // 手机和普通屏幕上她没那么大，常放的几段取小一号的，流量少一半。
  const SMALL = ['hi', 'idle', 'look'];
const CLIPS = '28a461d869'; // 动作文件的指纹，构建时填上
  const small = place().ph * Math.min(2, window.devicePixelRatio || 1) <= 640;
  const clips = new Map();
  function load(name) {
    if (!clips.has(name)) {
      clips.set(name, (async () => {
        const res = await fetch(`/assets/aili${small && SMALL.includes(name) ? '-m' : ''}/${name}.bin?v=${CLIPS}`);
        if (!res.ok) throw new Error(`${name} ${res.status}`);
        const data = new Uint8Array(await res.arrayBuffer());
        const size = new DataView(data.buffer).getUint32(0, true);
        const clip = JSON.parse(new TextDecoder().decode(data.subarray(4, 4 + size)));
        let at = 4 + size;
        clip.name = name;
        clip.count = clip.sizes.length;
        clip.total = clip.total || clip.count;
        clip.seconds = clip.total / clip.fps;
        clip.frame = new Uint16Array(clip.total);
        for (let tick = 0, i = 0; tick < clip.total; tick++) {
          while (i + 1 < clip.count && (clip.t ? clip.t[i + 1] : i + 1) <= tick) i++;
          clip.frame[tick] = i;
        }
        clip.blobs = clip.sizes.map((n) => new Blob([data.subarray(at, at += n)], { type: 'image/webp' }));
        return clip;
      })());
      clips.get(name).catch(() => clips.delete(name));
    }
    return clips.get(name);
  }
  const speedAt = (clip, t) => {
    const v = clip.v || [];
    if (!v.length) return 0;
    const x = Math.min(v.length - 1, Math.max(0, t * (clip.vr || clip.fps))), i = Math.floor(x), j = Math.min(v.length - 1, i + 1);
    return v[i] + (v[j] - v[i]) * (x - i);
  };

  // 播放器：提前解好后面几帧；解慢了就停在上一帧，不会闪空。
  const figure = {
    clip: null, time: 0, scale: 1, frames: new Map(), asked: new Set(), shown: null, under: null, cover: 1,
    shift: 0, shiftTime: 0, token: 0, waiting: true, blend: false, align: false, after: null,

    // 刷新的时刻有零点几毫秒误差，正好卡在换帧那一刻会一帧停、一帧跳，往后让一点。
    index(clip = this.clip, time = this.time) {
      const tick = Math.floor(time * clip.fps + 0.15);
      return clip.frame[clip.loop ? tick % clip.total : Math.min(clip.total - 1, tick)];
    },
    async decode(clip, i) {
      const small = this.scale < 0.85;
      if (!small) return createImageBitmap(clip.blobs[i]);
      try {
        return await createImageBitmap(clip.blobs[i], {
          resizeWidth: Math.max(1, Math.round(clip.w * this.scale)),
          resizeHeight: Math.max(1, Math.round(clip.h * this.scale)),
          resizeQuality: 'high',
        });
      } catch (_) {
        return createImageBitmap(clip.blobs[i]);
      }
    },
    play(clip, { at = 0, blend = true, align = blend } = {}) {
      this.token++;
      this.clip = clip;
      this.time = at;
      for (const f of this.frames.values()) f.close();
      this.frames.clear();
      this.asked.clear();
      this.waiting = true;
      this.blend = blend;
      this.align = align;
      this.pull();
      if (clip.next) load(clip.next).catch(() => {});
    },
    pull() {
      const { clip, token } = this, from = this.index();
      for (let n = 0; n < 5; n++) {
        const i = clip.loop ? (from + n) % clip.count : from + n;
        if (i >= clip.count || this.asked.has(i)) continue;
        this.asked.add(i);
        this.decode(clip, i).then((image) => {
          if (token !== this.token) image.close(); else this.frames.set(i, image);
        }, () => this.asked.delete(i));
      }
    },
    drop(i) {
      const f = this.frames.get(i);
      if (f) f.close();
      this.frames.delete(i);
      this.asked.delete(i);
    },
    advance(dt) {
      const clip = this.clip;
      if (!clip) return;
      if (!this.waiting) {
        this.time += dt;
        // 站满两圈，往远处看一眼（那一段已经取好的话）。
        if (clip.loop && this.time >= clip.seconds) {
          this.time %= clip.seconds;
          if (this.idle) this.idle(clip);
          if (this.clip !== clip) return;
        }
      }
      if (this.shift && !this.waiting) {
        this.shiftTime += dt;
        if (this.shiftTime >= 0.32) this.shift = 0;
      }
      if (this.under) {
        this.cover += dt / 0.1;
        if (this.cover >= 1) { this.under.image.close(); this.under = null; }
      }
      if (!clip.loop && this.index() >= clip.count - 1 && this.time >= clip.seconds - 0.15 / clip.fps) {
        const next = this.after;
        this.time = clip.seconds - 1e-3;
        if (next) { this.after = null; this.play(next.clip, { at: next.at, blend: false }); return this.advance(0); }
      }
      const want = this.index();
      if (this.shown && this.shown.clip === clip && this.shown.index === want) { this.pull(); return; }
      const age = (i) => (clip.loop ? (want - i + clip.count) % clip.count : want - i);
      let best = -1, bestAge = this.waiting || !this.shown || this.shown.clip !== clip ? 9 : age(this.shown.index);
      for (const i of this.frames.keys()) { const a = age(i); if (a >= 0 && a < bestAge) { best = i; bestAge = a; } }
      if (best >= 0) {
        const old = this.shown, image = this.frames.get(best);
        this.frames.delete(best);
        if (this.waiting) {
          const lean = (c, i) => ((c.lean || [])[i] || 0) / c.ph;
          if (this.align && old) { this.shift = lean(old.clip, old.index) + this.slant * 0.74 - lean(clip, best); this.shiftTime = 0; }
          if (this.under) this.under.image.close();
          this.under = this.blend && old ? old : null;
          this.cover = 0;
          if (old && !this.under) old.image.close();
          this.waiting = false;
        } else if (old) old.image.close();
        this.shown = { clip, image, index: best };
        for (const i of [...this.asked]) { const a = age(i); if (a > 0 && a < (clip.loop ? clip.count / 2 : 1e9)) this.drop(i); }
      }
      this.pull();
    },
    get slant() {
      if (!this.shift) return 0;
      const x = Math.min(1, this.shiftTime / 0.32);
      return this.shift * (1 - x * x * (3 - 2 * x)) / 0.74;
    },
    get untilLoop() {
      const c = this.clip;
      if (!c || !c.loop) return 0;
      const left = c.seconds - (this.time % c.seconds);
      return left === c.seconds ? 0 : left;
    },
  };

  // ---------- 星球 ----------
  const planet = {
    gl: null, uniforms: {}, canvas: null,
    async init() {
      if (this.gl) return;
      const canvas = document.createElement('canvas');
      canvas.className = 'stage-planet';
      canvas.setAttribute('aria-hidden', 'true');
      const gl = canvas.getContext('webgl', { alpha: true, premultipliedAlpha: true, antialias: false });
      if (!gl) throw new Error('webgl');
      const [source, blob] = await Promise.all([
        fetch('/assets/planet.glsl?v=767d29526d').then((r) => { if (!r.ok) throw new Error('shader'); return r.text(); }),
        fetch('/assets/earth.webp?v=75afa4f07c').then((r) => { if (!r.ok) throw new Error('earth'); return r.blob(); }),
      ]);
      const image = await createImageBitmap(blob, { premultiplyAlpha: 'none', colorSpaceConversion: 'none' }).catch(() => createImageBitmap(blob));
      const shader = (type, text) => {
        const s = gl.createShader(type);
        gl.shaderSource(s, text);
        gl.compileShader(s);
        if (!gl.getShaderParameter(s, gl.COMPILE_STATUS)) throw new Error(gl.getShaderInfoLog(s) || 'compile');
        return s;
      };
      const program = gl.createProgram();
      gl.attachShader(program, shader(gl.VERTEX_SHADER, 'attribute vec2 a;void main(){gl_Position=vec4(a,0.,1.);}'));
      gl.attachShader(program, shader(gl.FRAGMENT_SHADER, source));
      gl.linkProgram(program);
      if (!gl.getProgramParameter(program, gl.LINK_STATUS)) throw new Error(gl.getProgramInfoLog(program) || 'link');
      gl.useProgram(program);
      gl.bindBuffer(gl.ARRAY_BUFFER, gl.createBuffer());
      gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 3, -1, -1, 3]), gl.STATIC_DRAW);
      const corner = gl.getAttribLocation(program, 'a');
      gl.enableVertexAttribArray(corner);
      gl.vertexAttribPointer(corner, 2, gl.FLOAT, false, 0, 0);
      gl.bindTexture(gl.TEXTURE_2D, gl.createTexture());
      gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGB, gl.RGB, gl.UNSIGNED_BYTE, image);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.REPEAT);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
      const n = gl.getProgramParameter(program, gl.ACTIVE_UNIFORMS);
      for (let i = 0; i < n; i++) { const u = gl.getActiveUniform(program, i).name; this.uniforms[u] = gl.getUniformLocation(program, u); }
      canvas.addEventListener('webglcontextlost', () => { this.gl = null; canvas.remove(); host.classList.remove('turning'); });
      this.canvas = canvas;
      this.gl = gl;
    },
    draw(s) {
      const { gl, canvas } = this, l = s.at;
      if (!gl) return;
      const dpr = Math.min(2, window.devicePixelRatio || 1);
      const top = Math.max(0, Math.floor(l.limb - 130 * l.k)), h = Math.max(1, l.h - top);
      const w = Math.round(l.w * dpr), hh = Math.round(h * dpr);
      if (canvas.width !== w || canvas.height !== hh) { canvas.width = w; canvas.height = hh; }
      canvas.style.top = `${top}px`;
      canvas.style.height = `${h}px`;
      gl.viewport(0, 0, w, hh);
      const f = (name, ...v) => { const u = this.uniforms[name]; if (u) gl[`uniform${v.length}f`](u, ...v); };
      const [x, y, z] = basis(s.q);
      f('uH', hh);
      f('uC', l.cx * dpr, (l.limb + l.r - top) * dpr);
      f('uR', l.r * dpr);
      f('uT', s.t % 1000);
      f('uOn', s.on);
      f('uGo', s.go);
      f('uDark', 0);
      f('uTrail', s.trail);
      f('uPin', s.pin);
      f('uScale', dpr * Math.max(0.7, l.k));
      f('uMove', ...s.move);
      f('uX', ...x);
      f('uY', ...y);
      f('uZ', ...z);
      f('uB', ...s.where);
      f('uFoot', ...s.foot);
      f('uBack', ...mul(runWay(s.foot), -1));
      gl.drawArrays(gl.TRIANGLES, 0, 3);
    },
  };

  // ---------- 状态：站着、在跑、到了 ----------
  const scene = {
    at: place(), t: 0, since: -100, landing: 0.9, mode: 'on', q: null, target: null, where: geo(1.35, 103.8), foot: [0, 0, 1],
    on: 1, go: 0, pin: 1, spin: 0, trail: 0, move: [0, 0, 0], queue: null, queueIn: 0,

    layout() {
      const l = this.at = place(), first = !this.q, before = this.foot;
      const x = (l.fx - l.cx) / l.r, y = (l.limb + l.r - l.fy) / l.r;
      this.foot = [x, y, Math.sqrt(Math.max(0, 1 - x * x - y * y))];
      if (first) this.q = orient(this.where, heading(this.where, geo(-12, 60)), this.foot);
      else {
        const turn = between(this.foot, before);
        this.q = qmul(this.q, turn);
        if (this.target) this.target = qmul(this.target, turn);
      }
    },
    get moving() {
      return !!this.target || this.spin > 0 || this.trail > 0 || this.mode === 'go' || this.t - this.since < 24 ||
        (this.mode === 'on' && (this.on < 0.995 || this.pin < 0.995));
    },
    land(seconds) {
      this.landing = seconds;
      this.since = this.t;
      this.target = orient(this.where, rotate(this.q, runWay(this.foot)), this.foot);
    },
    tick(dt) {
      const from = this.q, l = this.at;
      const ease = (a, b, rate) => a + (b - a) * (1 - Math.exp(-dt * rate));
      this.t += dt;
      const on = this.mode === 'on', go = this.mode === 'go';
      this.on = ease(this.on, on ? 1 : 0, 2.6);
      this.go = ease(this.go, go ? 1 : 0, 5.2);
      this.pin = ease(this.pin, on && this.t - this.since > 0.5 ? 1 : 0, 5.2);
      this.spin = !this.target && figure.clip ? speedAt(figure.clip, figure.time) * l.ph / l.r : ease(this.spin, 0, 3.2);
      this.trail = ease(this.trail, go ? 1.35 : 0, go ? 1.6 : 2.2);
      if (!go && this.trail < 0.003) this.trail = 0;
      if (this.spin < 0.002) this.spin = 0;
      if (this.spin) this.q = qmul(this.q, qaxis(unit(cross(this.foot, runWay(this.foot))), this.spin * dt));
      if (this.target) {
        const e = (this.t - this.since) / this.landing;
        const a = smooth(0, 1, Math.max(0, e - dt / this.landing)), b = smooth(0, 1, e);
        this.q = slerp(this.q, this.target, a >= 1 ? 1 : (b - a) / (1 - a));
        if (e >= 1) { this.q = this.target; this.target = null; this.spin = 0; }
      }
      const turn = qmul([-from[0], -from[1], -from[2], from[3]], this.q);
      this.move = dt > 0 ? mul(turn, (turn[3] < 0 ? -2 : 2) / dt / 45) : [0, 0, 0];
      if (Math.hypot(...this.move) < 0.002) this.move = [0, 0, 0];
      if (this.queue) {
        this.queueIn -= dt;
        if (this.queueIn <= 0) { figure.play(this.queue, { blend: false }); this.queue = null; }
      }
      figure.advance(dt);
    },
  };

  // ---------- 画艾丽和她的影子 ----------
  const canvas = document.createElement('canvas');
  canvas.className = 'stage-aili';
  canvas.setAttribute('aria-hidden', 'true');
  const pen = canvas.getContext('2d');
  function paint() {
    const l = scene.at, dpr = Math.min(2, window.devicePixelRatio || 1), shown = figure.shown;
    if (!shown) return;
    const box = { x: Math.floor(l.fx - l.ph * 0.46), y: Math.floor(l.fy - l.ph * 1.3), w: Math.ceil(l.ph * 0.9), h: Math.ceil(l.ph * 1.38) };
    const w = Math.round(box.w * dpr), h = Math.round(box.h * dpr);
    if (canvas.width !== w || canvas.height !== h) { canvas.width = w; canvas.height = h; }
    canvas.style.cssText = `left:${box.x}px;top:${box.y}px;width:${box.w}px;height:${box.h}px`;
    figure.scale = l.ph / shown.clip.ph * dpr;
    pen.setTransform(1, 0, 0, 1, 0, 0);
    pen.clearRect(0, 0, w, h);
    pen.setTransform(dpr, 0, 0, dpr, -box.x * dpr, -box.y * dpr);
    pen.imageSmoothingQuality = 'high';
    shadow(l, shown);
    const k = figure.under ? figure.cover : 1;
    if (figure.under) body(l, figure.under, 1 - smooth(0.45, 1, k), 0);
    body(l, shown, smooth(0, 0.6, k), figure.slant);
  }
  function body(l, { clip, image }, alpha, slant) {
    if (alpha <= 0) return;
    const k = l.ph / clip.ph;
    pen.save();
    pen.globalAlpha = alpha;
    if (slant) pen.transform(1, 0, -slant, 1, slant * l.fy, 0);
    pen.drawImage(image, l.fx - clip.fx * k, l.fy - clip.fy * k, clip.w * k, clip.h * k);
    pen.restore();
  }
  function shadow(l, { clip, index }) {
    const k = l.ph / clip.ph, h = l.ph, feet = clip.feet || [];
    const spot = (x, y, rx, ry, alpha) => {
      pen.save();
      pen.translate(l.fx + (x - clip.fx) * k, l.fy + (y - clip.fy) * k);
      pen.scale(rx, ry);
      const g = pen.createRadialGradient(0, 0, 0, 0, 0, 1);
      [[0, 1], [0.25, 0.8], [0.5, 0.46], [0.75, 0.17], [0.9, 0.04], [1, 0]].forEach(([at, a]) => g.addColorStop(at, `rgba(6,28,44,${a * alpha})`));
      pen.fillStyle = g;
      pen.beginPath();
      pen.arc(0, 0, 1, 0, 7);
      pen.fill();
      pen.restore();
    };
    let x = 0, y = 0, low = 9;
    for (let i = index * 6; i < index * 6 + 6 && i + 2 < feet.length; i += 3) {
      const up = feet[i + 2] * k / h;
      spot(feet[i], feet[i + 1], h * (0.062 + up * 0.22), h * (0.021 + up * 0.07), 0.5 / (1 + up * 16));
      x += feet[i] / 2;
      y += feet[i + 1] / 2;
      low = Math.min(low, up);
    }
    if (low < 9) spot(x, y, h * (0.175 + low * 0.3), h * (0.046 + low * 0.08), 0.24 / (1 + low * 6));
  }

  // ---------- 每一帧 ----------
  let last = 0, raf = 0, visible = true, odd = false;
  function frame(now) {
    raf = 0;
    if (!visible || document.hidden) return;
    const dt = last ? Math.min(0.1, (now - last) / 1000) : 0;
    // 只是站着的时候每秒画 30 次就够了，省电。
    const busy = scene.mode === 'go' || scene.target || figure.under || scene.queue || (figure.clip && figure.clip.name !== 'idle');
    odd = !odd;
    if (!busy && odd && dt < 0.03) { raf = requestAnimationFrame(frame); return; }
    last = now;
    const moving = scene.moving;
    scene.tick(dt);
    if (planet.gl && moving) planet.draw(scene);
    paint();
    raf = requestAnimationFrame(frame);
  }
  function wake() {
    if (raf || !visible || document.hidden || !figure.clip) return;
    last = 0;
    raf = requestAnimationFrame(frame);
  }
  function relayout() {
    scene.layout();
    if (planet.gl) planet.draw(scene);
    paint();
  }

  // ---------- 开始：接着静态图里挥手的那一帧往下动，挥完站着 ----------
  const HELLO = 0.9;
  let turns = 0;
  function look(clip) {
    if (clip.name !== 'idle' || scene.mode !== 'on') return;
    turns += 1;
    if (turns === 1) load('look').then((c) => { figure.look = c; }, () => {});
    if (turns < 2 || !figure.look) return;
    turns = 0;
    const at = figure.time;
    figure.play(figure.look, { at, blend: false });
    figure.after = { clip, at: figure.look.at };
  }
  async function begin() {
    const hi = await load('hi');
    scene.layout();
    figure.scale = scene.at.ph / hi.ph * Math.min(2, window.devicePixelRatio || 1);
    figure.play(hi, { at: HELLO, blend: false });
    figure.idle = look;
    load('idle').then((idle) => { figure.after = { clip: idle, at: hi.at }; });
    host.append(canvas);
    const ready = () => (figure.shown ? host.classList.add('alive') : requestAnimationFrame(ready));
    ready();
    if ('ResizeObserver' in window) new ResizeObserver(relayout).observe(host);
    if ('IntersectionObserver' in window) new IntersectionObserver((e) => { visible = e[0].isIntersecting; wake(); }).observe(host);
    document.addEventListener('visibilitychange', wake);
    calm.addEventListener('change', () => location.reload());
    wake();
    trips();
  }

  // ---------- 「看她跑一趟」 ----------
  const PLACES = [
    ['jp', '东京', 35.7, 139.7], ['de', '法兰克福', 50.1, 8.7], ['us', '洛杉矶', 34.1, -118.2], ['sg', '新加坡', 1.35, 103.8],
  ];
  const wait = (ms) => new Promise((r) => setTimeout(r, ms));
  function trips() {
    const panel = document.querySelector('[data-trip]');
    if (!panel) return;
    const button = panel.querySelector('button'), name = panel.querySelector('[data-trip-name]'), flag = panel.querySelector('img');
    const idleText = button.textContent;
    let n = 0, running = false;
    panel.hidden = false;
    button.addEventListener('click', async () => {
      if (running) return;
      running = true;
      button.disabled = true;
      button.textContent = '正在准备';
      try {
        const [run, arrive, start] = await Promise.all([load('run'), load('arrive'), load('start'), planet.init(), load('idle')]);
        if (!planet.canvas.isConnected) {
          planet.draw(scene);
          host.insertBefore(planet.canvas, canvas);
          host.classList.add('turning');
        }
        // 从站着起跑：挑开头姿势和现在最接近的那一小段，接过去没有重影。
        // 待机的文件里写着每 0.1 秒接几号开头最顺；取它要一点时间，所以先看稍后的那一刻。
        const table = figure.clip.name === 'idle' ? figure.clip.leave || '' : '';
        const pick = (ahead) => (table ? +table[Math.floor((figure.time + ahead) * 10) % table.length] : 0);
        const best = pick(0.12);
        const first = best ? await load(`start_${best}`).catch(() => null) : null;
        turns = 0;
        const [code, city, lat, lon] = PLACES[n++ % PLACES.length];
        button.textContent = '正在路上';
        name.textContent = `去${city}`;
        flag.src = `/assets/flags/${code}.webp`;
        scene.mode = 'go';
        figure.play(first || start);
        figure.after = first ? { clip: start, at: first.at } : { clip: run, at: start.at || 0 };
        if (first) { while (figure.clip !== start) await wait(16); figure.after = { clip: run, at: start.at || 0 }; }
        while (figure.clip !== run) await wait(16);
        await wait(1500);
        scene.mode = 'on';
        scene.where = geo(lat, lon);
        scene.queue = arrive;
        scene.queueIn = figure.untilLoop;
        scene.land(Math.max(0.86, scene.queueIn + 0.28));
        while (figure.clip !== arrive) await wait(16);
        figure.after = { clip: await load('idle'), at: arrive.at };
        name.textContent = city;
        button.textContent = '再跑一趟';
      } catch (_) {
        // 取不到素材、浏览器不支持 WebGL：按钮收起来，画面保持原样。
        panel.hidden = true;
        scene.mode = 'on';
      }
      button.disabled = false;
      running = false;
      if (button.textContent === '正在准备') button.textContent = idleText;
    });
    // 点到她：挥挥手。
    host.addEventListener('click', async (e) => {
      const l = scene.at, r = host.getBoundingClientRect(), x = e.clientX - r.left, y = e.clientY - r.top;
      if (running || !figure.clip || !['idle', 'look'].includes(figure.clip.name) || Math.abs(x - l.fx) > l.ph * 0.24 || y > l.fy || y < l.fy - l.ph) return;
      const hi = await load('hi');
      figure.play(hi);
      figure.after = { clip: await load('idle'), at: hi.at };
    });
  }

  // 生成静态图、检查画面时用。
  host.stage = { scene, figure, planet, load, paint, place, relayout };

  // 有的浏览器在页面静止时一直不给「空闲」，所以最多等 1.5 秒。
  const later = (f) => (window.requestIdleCallback ? requestIdleCallback(f, { timeout: 1500 }) : setTimeout(f, 200));
  const go = () => later(() => begin().catch(() => {}));
  if (document.readyState === 'complete') go(); else window.addEventListener('load', go, { once: true });
})();
