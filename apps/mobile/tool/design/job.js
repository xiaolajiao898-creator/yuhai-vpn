// 第十轮成品渲染：每段动作按 1/60 秒往前走，画面动得多就多留几帧，动得少就少留几帧
import { Actor } from './sprites.js'
import { dress } from './look.js'
const sm = (a, b, x) => { const t = Math.max(0, Math.min(1, (x - a) / (b - a))); return t * t * (3 - 2 * t) }
export const FAST = { start: [12, 999], run: [0, 999], arrive: [0, 80], stop: [0, 66], oops: [0, 66] }
class Job {
  static async make(k, opt = {}) { const j = new Job(); j.A = await Actor.make(k, { shadow: false }); await dress(j.A.stage, j.A.a, opt); return j }
  /** 跑步的参考：前一圈每一格的样子（循环首尾、起跑收尾都往这上面靠） */
  refRun() { const A = this.A; if (this.runZ) { A.restore(this.runZ); return } A.running(10); A.a.off = null; A.plan(44 * 6); for (let i = 0; i < 44; i++) A.tick(1 / 60); this.runS = []; for (let i = 0; i < 44; i++) { this.runS.push(A.phys()); A.tick(1 / 60) } this.runZ = A.snap(); this.DR = A.lanes(0, { loop: 44 }) }
  refIdle() { const A = this.A; if (this.idleS) return; A.idleAt(0); this.idleZ = A.snap(); this.idleS = []; for (let i = 0; i < 70; i++) { this.idleS.push(A.phys()); A.tick(1 / 60) } }
  /** 准备第 n 段：摆好开头的姿势，下指令 */
  start(n) {
    const A = this.A, [b, v] = n.split('_'); this.n = n; this.b = b; this.i = 0; this.last = -9; this.kp = null; this.end = 1e9; this.S = []; this.var = v !== undefined
    const cmd = { look: 'look', hi: 'hi', start: 'go', bye: 'bye', arrive: 'on', stop: 'stop', oops: 'oops' }[b]
    if (b === 'run') { this.refRun(); this.end = 44 } else if (b === 'arrive' || b === 'stop' || b === 'oops') { if (!this.idleS) this.refIdle(); this.refRun() } else if (b === 'idle') { this.refIdle(); A.restore(this.idleZ); this.end = 540 } else { if (!this.idleS && !this.var) this.refIdle(); if (b === 'start' && !this.runS) this.refRun(); this.var ? A.idleAt(this.AT[+v]) : A.restore(this.idleZ) }
    if (cmd) { A.act(cmd); A.plan(420) }
    // 手臂从辫子旁边扫过的几段：先算好辫子每一刻该往前后挪多少
    this.D = b === 'run' ? this.DR : n === 'start' ? (this.DS = A.lanes(67, { from: [0, 0], to: this.DR[0], mix: i => [this.runS[(i - 66 + 88) % 44], sm(52, 66, i)] })) : b === 'start' ? A.lanes(25, { from: [0, 0], to: this.DS[24], mix: i => [this.S_start[i], sm(11, 24, i)] }) : b === 'arrive' || b === 'stop' || b === 'oops' ? A.lanes(300, { from: this.DR[0], to: [0, 0] }) : null
    if (b === 'start') this.end = this.var ? 24 : 66; if (b === 'bye' && this.var) this.end = 26
    if (this.var) { const o = this['off_' + b], f = A.a.off; for (let i = 0; i < 60; i++) { const w = sm(6, 18, i); f[i] = [0, 1].map(c => f[i][c] + (o[i][c] - f[i][c]) * w) } } else if (b === 'start' || b === 'bye') this['off_' + b] = A.a.off.slice(0, 60)
    return true
  }
  /** 往前走，直到有一帧值得留下；返回 null 表示这段完了 */
  async next(draw = true) {
    const A = this.A, a = A.a
    for (;;) {
      const i = this.i; if (i >= this.end) { return null }
      if (this.end > 1e8 && a.name === 'idle') this.end = i + 40
      if (a.off && this.end < 1e8 && this.b !== 'idle' && this.b !== 'run' && this.b !== 'start' && !this.var) { const o = a.off[Math.min(a.offk, a.off.length - 1)], w = 1 - sm(this.end - 22, this.end - 4, i); if (!o.d) { o[0] *= w; o[1] *= w; o.d = 1 } }
      // 接头：头发、衣服慢慢靠到下一段开头的样子
      let S = null, w = 0; if (this.b === 'run') { S = this.runS[i]; w = sm(26, 44, i) } else if (this.n === 'start') { S = this.runS[(i - 66 + 88) % 44]; w = sm(52, 66, i) } else if (this.var) { S = this['S_' + this.b][i]; w = sm(11, this.end, i) } else if (this.b !== 'idle' && this.end < 1e8) { S = this.idleS[Math.min(69, Math.round(a.t * 60))]; w = a.name === 'idle' ? sm(this.end - 20, this.end, i) : 0 }
      if (this.n === 'start' || this.n === 'bye') this.S.push(A.phys())
      if (S && w > 0) A.mix(S, w)
      const D = this.D && this.D[Math.min(i, this.D.length - 1)]; if (this.see) { if (D) A.shift(D); this.see(i, D); if (D) A.unshift() }
      const k = A.kp(), f = FAST[this.b] || [9999, 0], step = i >= f[0] && i <= f[1] ? 1 : 2; let d = 1e9; if (this.kp) { d = 0; for (let j = 0; j < k.length; j += 2) d = Math.max(d, Math.hypot(k[j] - this.kp[j], k[j + 1] - this.kp[j + 1])) }
      const keep = i - this.last >= step && (d >= 2.4 || i - this.last >= 4); let r = null
      if (keep) { if (D && draw) A.shift(D); r = { i, feet: A.feet(), at: a.t, name: a.name, d: +Math.min(d, 999).toFixed(1), png: draw ? await A.shot() : '' }; this.last = i; this.kp = k; A.unshift() }
      A.unmix(); A.tick(1 / 60); this.i++; this.at = a.t; this.nm = a.name
      if (this.i >= this.end && (this.n === 'start' || this.n === 'bye')) this['S_' + this.n] = this.S
      if (r) return r
    }
  }
}
window.Job = Job
