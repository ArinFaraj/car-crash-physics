const el = id => document.getElementById(id);

/// Everything that drives the car or turns the camera: keys, gamepad, mouse and fingers.
export class Controls {
  constructor(canvas, onKey, onFinger){
    this.keys = {}; this.held = []; this.stick = 0; this.pressed = {}; this.wheel = null; this.fingers = new Map(); this.yaw = this.pitch = 0; this.zoom = 1; this.spin = [0, 0];
    addEventListener('keydown', e => { if (e.ctrlKey || e.metaKey || e.altKey || /^(Enter|Space)$/.test(e.code) && e.target.closest?.('button, a')) return; this.keys[e.code] = true; if (!e.repeat) onKey(e.code); if (/^(Space|Arrow|Enter)/.test(e.code) && e.target.type !== 'range') e.preventDefault(); });
    addEventListener('keyup', e => { this.keys[e.code] = false; });
    addEventListener('blur', () => { this.keys = {}; this.pressed = {}; this.turnWheel(null); for (const b of document.querySelectorAll('#pedals button')) b.classList.remove('on'); });
    addEventListener('pointerdown', e => { if (e.pointerType === 'touch') onFinger(); }, true);
    for (const n of ['gesturestart', 'contextmenu', 'dblclick']) addEventListener(n, e => { if (n !== 'contextmenu' || e.target === canvas || e.target.closest('#touch')) e.preventDefault(); }, {passive: false});
    this.watch(canvas); this.pedals();
  }
  pedals(){
    for (const id of ['gas', 'brake', 'hand']){
      const b = el(id), set = on => { this.pressed[id] = on; b.classList.toggle('on', on); };
      b.addEventListener('pointerdown', e => { e.preventDefault(); b.setPointerCapture(e.pointerId); set(true); }); for (const n of ['pointerup', 'pointercancel', 'lostpointercapture']) b.addEventListener(n, () => set(false));
    }
    const pad = el('steer'); let from = 0;
    pad.addEventListener('pointerdown', e => { e.preventDefault(); pad.setPointerCapture(e.pointerId); const r = pad.getBoundingClientRect(), middle = r.left + r.width/2; from = Math.abs(e.clientX - middle) < r.width*0.22 ? e.clientX : middle; this.turnWheel((e.clientX - from)/(r.width*0.34)); });
    pad.addEventListener('pointermove', e => { if (this.wheel !== null) this.turnWheel((e.clientX - from)/(pad.clientWidth*0.34)); });
    for (const n of ['pointerup', 'pointercancel']) pad.addEventListener(n, () => this.turnWheel(null));
  }
  turnWheel(x){
    this.wheel = x === null ? null : Math.max(-1, Math.min(1, x)); el('steer').style.setProperty('--at', (this.wheel || 0)*el('steer').clientWidth*0.32 + 'px');
  }
  watch(c){
    const f = this.fingers, apart = () => { const [a, b] = [...f.values()]; return Math.hypot(a.x - b.x, a.y - b.y); }; let wide = 0;
    c.addEventListener('pointerdown', e => { c.setPointerCapture(e.pointerId); f.set(e.pointerId, {x: e.clientX, y: e.clientY}); this.spin = [0, 0]; c.classList.add('held'); if (f.size === 2) wide = apart(); });
    c.addEventListener('pointermove', e => {
      const p = f.get(e.pointerId); if (!p) return; const x = e.clientX - p.x, y = e.clientY - p.y; p.x = e.clientX; p.y = e.clientY;
      if (f.size === 2){ const now = apart(); if (wide > 20 && now > 20) this.zoom *= wide/now; wide = now; }
      const k = (e.pointerType === 'touch' ? 0.0075 : 0.0055)/f.size; this.yaw += x*k; this.pitch += y*k;
    });
    for (const n of ['pointerup', 'pointercancel']) c.addEventListener(n, e => { f.delete(e.pointerId); if (!f.size) c.classList.remove('held'); });
    c.addEventListener('wheel', e => { e.preventDefault(); this.zoom *= Math.exp(e.deltaY*(e.deltaMode ? 0.04 : e.ctrlKey ? 0.01 : 0.0013)); }, {passive: false});
  }
  pad(){ for (const p of navigator.getGamepads ? navigator.getGamepads() : []) if (p?.connected && p.buttons.length > 7) return p; }

  /// Gamepad buttons that went down since the last call, by their number in the standard layout.
  /// The d-pad repeats while it is held.
  presses(dt){
    const p = this.pad(), out = [];
    for (let n = 0; n < 16; n++){
      const down = !!p?.buttons[n]?.pressed, was = this.held[n];
      if (!down){ this.held[n] = undefined; continue; }
      if (was === undefined){ out.push(n); this.held[n] = 0.4; }
      else if (n >= 12 && (this.held[n] = was - dt) <= 0){ out.push(n); this.held[n] = 0.12; }
    }
    return out;
  }

  /// What the driver wants, stick and pedals from -1 or 0 to 1.
  drive(dt){
    const k = this.keys, t = this.pressed, gas = k.KeyW || k.ArrowUp || t.gas ? 1 : 0, brk = k.KeyS || k.ArrowDown || t.brake ? 1 : 0, p = this.pad(), menu = document.body.classList.contains('menu');
    // A selects in the menu, so it is the handbrake only while the menu is closed.
    const hb = !!(k.Space || t.hand || p?.buttons[5].pressed || !menu && p?.buttons[0].pressed);
    if (p){ const q = JSON.parse(simPad(p.axes[0] || 0, -(p.axes[1] || 0), p.buttons[6].value, p.buttons[7].value)); if (q.stick || q.gas || q.brake) return {stick: q.stick, y: q.stickY, gas: q.gas, brk: q.brake, hb}; }
    if (this.wheel !== null){ this.stick = Math.sign(this.wheel)*Math.abs(this.wheel)**1.4; return {stick: this.stick, y: 0, gas, brk, hb}; }
    const to = (k.KeyD || k.ArrowRight ? 1 : 0) - (k.KeyA || k.ArrowLeft ? 1 : 0); this.stick += (to - this.stick)*Math.min(1, dt*12); if (!to && Math.abs(this.stick) < 0.004) this.stick = 0;
    return {stick: this.stick, y: 0, gas, brk, hb};
  }

  /// How the camera was moved since the last call. It keeps swinging a little after a flick.
  camera(dt){
    const k = this.keys, p = this.pad(), dead = v => Math.abs(v) < 0.15 ? 0 : v, held = this.fingers.size > 0; let {yaw, pitch, zoom} = this; this.yaw = this.pitch = 0; this.zoom = 1;
    if (held) this.spin = this.spin.map((v, i) => v + ((i ? pitch : yaw)/Math.max(dt, 0.004) - v)*Math.min(1, dt*18));
    else { yaw += this.spin[0]*dt; pitch += this.spin[1]*dt; const f = Math.exp(-7*dt); this.spin = this.spin.map(v => Math.abs(v*f) < 0.02 ? 0 : v*f); }
    if (p){ yaw += dead(p.axes[2] || 0)*2.8*dt; pitch += dead(p.axes[3] || 0)*1.6*dt; }
    yaw += ((k.KeyE ? 1 : 0) - (k.KeyQ ? 1 : 0))*2.2*dt; zoom *= Math.exp(((k.Minus || k.NumpadSubtract ? 1 : 0) - (k.Equal || k.NumpadAdd ? 1 : 0))*1.6*dt);
    return {yaw, pitch, zoom, held};
  }
}
