'use strict';

const CRASH = (() => {
const $ = id => document.getElementById(id);
const keys = {};
const hash = new URLSearchParams(location.hash.slice(1));
const toWorld = p => [-p[0], p[2], p[1]];
let look = 0, stick = 0, autoT = 0, camView = 1, last = 0;
let state = null, lot = null, mine = null, parked = null, peak = null, paused = false;
const orbit = {yaw: 0.7, pitch: 0.22, dist: 6.5};
const bits = [];

function readInput(dt) {
  let gas = (keys.KeyW || keys.ArrowUp) ? 1 : 0;
  let brk = (keys.KeyS || keys.ArrowDown) ? 1 : 0;
  let target = ((keys.KeyD || keys.ArrowRight) ? 1 : 0) - ((keys.KeyA || keys.ArrowLeft) ? 1 : 0);
  let hb = !!keys.Space;
  look = ((keys.KeyE ? 1 : 0) - (keys.KeyQ ? 1 : 0));
  const pads = navigator.getGamepads ? navigator.getGamepads() : [];
  for (const p of pads) {
    if (!p) continue;
    const rx = p.axes[2] || 0;
    if (Math.abs(rx) > 0.15) look = rx;
    const pad = JSON.parse(simPad(p.axes[0] || 0, -(p.axes[1] || 0),
      p.buttons[6] ? p.buttons[6].value : 0, p.buttons[7] ? p.buttons[7].value : 0));
    let stickY = 0;
    if (pad.stick !== 0 || pad.stickY !== 0) { target = pad.stick; stickY = pad.stickY; stick = target; }
    gas = Math.max(gas, pad.gas);
    brk = Math.max(brk, pad.brake);
    hb = hb || [0, 5].some((i) => p.buttons[i] && p.buttons[i].value >= 0.5);
    return { stick: target, stickY, gas, brk, hb };
  }
  if (location.hash.includes('auto')) { autoT += dt; return { stick: autoT > 3 ? 0.6 : 0, stickY: 0, gas: 1, brk: 0, hb: false }; }
  stick += (target - stick) * Math.min(1, dt * 12);
  return { stick, stickY: 0, gas, brk, hb };
}

function drawGG(css) {
  const c = $('gg'), g = c.getContext('2d'), R = 65, cx = 75, cy = 75;
  g.clearRect(0, 0, 150, 150);
  g.fillStyle = 'rgba(0,0,0,0.35)'; g.beginPath(); g.arc(cx, cy, 72, 0, 7); g.fill();
  g.strokeStyle = css.getPropertyValue('--line'); g.lineWidth = 1;
  for (const k of [0.5, 1, 1.5, 2]) { g.beginPath(); g.arc(cx, cy, R * k / 2, 0, 7); g.stroke(); }
  g.fillStyle = css.getPropertyValue('--muted'); g.font = '10px system-ui'; g.fillText('1 g', cx + R / 2 + 2, cy - 2); g.fillText('2 g', cx + R - 14, cy - 2);
  g.fillStyle = css.getPropertyValue('--accent');
  g.beginPath(); g.arc(cx + state.latG * R / 2, cy - state.longG * R / 2, 5, 0, 7); g.fill();
}

function drawTach(css) {
  const c = $('tach'), g = c.getContext('2d');
  g.clearRect(0, 0, 220, 150);
  g.fillStyle = 'rgba(0,0,0,0.35)'; g.fillRect(0, 0, 220, 150);
  const f = Math.min(1, state.rpm / state.redline);
  g.fillStyle = f > 0.95 ? css.getPropertyValue('--bad') : css.getPropertyValue('--accent');
  g.fillRect(10, 12, 200 * f, 14);
  g.fillStyle = css.getPropertyValue('--text'); g.font = '12px system-ui';
  g.fillText(Math.round(state.rpm) + ' rpm', 10, 42);
  const bars = [['gas', state.throttle, '--good'], ['brake', state.brake, '--bad'], ['steer', (state.steer + 1) / 2, '--warn']];
  bars.forEach((b, i) => {
    const y = 56 + i * 18;
    g.fillStyle = css.getPropertyValue('--muted'); g.fillText(b[0], 10, y + 10);
    g.fillStyle = css.getPropertyValue('--line'); g.fillRect(56, y, 150, 12);
    g.fillStyle = css.getPropertyValue(b[2]); g.fillRect(56, y, 150 * Math.max(0, Math.min(1, b[1])), 12);
  });
  g.fillStyle = css.getPropertyValue('--muted');
  g.fillText('lat ' + state.latG.toFixed(2) + ' g   long ' + state.longG.toFixed(2) + ' g', 10, 128);
  g.fillText('roll ' + (state.roll * 57.3).toFixed(1) + ' deg  yaw ' + state.yawRate.toFixed(2), 10, 144);
}

const mul = (a, b) => M4.mul(a, b);
const move = (x, y, z) => new Float32Array([1,0,0,0, 0,1,0,0, 0,0,1,0, x,y,z,1]);
const turnX = a => { const c = Math.cos(a), s = Math.sin(a); return new Float32Array([1,0,0,0, 0,c,s,0, 0,-s,c,0, 0,0,0,1]); };
const turnZ = a => { const c = Math.cos(a), s = Math.sin(a); return new Float32Array([c,s,0,0, -s,c,0,0, 0,0,1,0, 0,0,0,1]); };
const turnY = a => { const c = Math.cos(a), s = Math.sin(a); return new Float32Array([c,0,-s,0, 0,1,0,0, s,0,c,0, 0,0,0,1]); };

function rotate(q, v){
  const [w, x, y, z] = q, t = v3.sc(v3.cross([x, y, z], v), 2);
  return v3.add(v3.add(v, v3.sc(t, w)), v3.cross([x, y, z], t));
}
function carMatrix(pose, cage){
  const p = [pose.x, pose.y, pose.z], q = pose.rot;
  const at = l => toWorld(v3.add(p, rotate(q, v3.sub([-l[0], l[2], l[1] + cage.groundZ], cage.com))));
  const o = at([0, 0, 0]), X = v3.sub(at([1, 0, 0]), o), Y = v3.sub(at([0, 1, 0]), o), Z = v3.sub(at([0, 0, 1]), o);
  return new Float32Array([...X, 0, ...Y, 0, ...Z, 0, ...o, 1]);
}

const LOOSE_MESH = {bumper_f: 'dBumpF', bumper_r: 'dBumpR', mirror_l: 'dMirrorL', mirror_r: 'dMirrorR'};

function looseMatrix(p, cage, out){
  const at = l => out(v3.add(p.to, rotate(p.turn, v3.sub([-l[0], l[2], l[1] + cage.groundZ], p.from))));
  const o = at([0, 0, 0]), X = v3.sub(at([1, 0, 0]), o), Y = v3.sub(at([0, 1, 0]), o), Z = v3.sub(at([0, 0, 1]), o);
  return new Float32Array([...X, 0, ...Y, 0, ...Z, 0, ...o, 1]);
}

let revisionBase = 0;
class CarView {
  constructor(which, prefix){ this.which = which; this.prefix = prefix; this.body = null; }
  load(){
    const next = JSON.parse(simSpec(this.which));
    this.cage = JSON.parse(simCage(this.which));
    if (!this.body || this.spec.model !== next.model){
      this.spec = next; this.body = buildCar(next, this.cage, this.prefix);
      const n = this.body.map.rest.length;
      if (this.nodes) gl.deleteTexture(this.nodes.gpu.tex);
      this.nodes = {rest: new Float32Array(this.body.map.rest.flat()), dent: new Float32Array(n*3), gpu: cageTexture(n)};
    }
    this.spin = this.spec.wheels.map(() => 0); this.revision = -1; this.glassWas = [];
  }
  update(pose, dt){
    this.pose = pose; this.model = carMatrix(pose, this.cage);
    pose.wheels.forEach((q, i) => { this.spin[i] += q.spin*dt; });
    if (this.revision === pose.wreck.revision) return;
    this.revision = pose.wreck.revision;
    const now = simNodes(this.which), r = this.cage.rest, d = this.nodes.dent;
    for (let i = 0; i < r.length; i += 3){ d[i] = -(now[i] - r[i]); d[i + 1] = now[i + 2] - r[i + 2]; d[i + 2] = now[i + 1] - r[i + 1]; }
    writeCage(this.nodes);
  }
  loosePart(name){
    const p = this.pose.panels.find(q => q.name === name); if (!p) return {model: this.model, hinge: null};
    return p.fallen ? {model: looseMatrix(p, this.cage, toWorld), hinge: null} : {model: this.model, hinge: looseMatrix(p, this.cage, l => this.body.toLook(...l))};
  }
  hinge(name){
    if (name === 'bonnet'){ const own = this.pose.panels.find(q => q.name === name && !q.fallen); if (own) return looseMatrix(own, this.cage, l => this.body.toLook(...l)); }
    const i = this.cage.doors.indexOf(name), p = this.body.parts[name];
    const angle = i < 0 || !p ? 0 : this.pose.wreck.doors[i]; if (!(angle > 0.002)) return null;
    const [x, y, z] = p.pivot, turn = p.axis === 'x' ? turnX(p.sign*angle) : turnY(p.sign*angle);
    return mul(move(x, y, z), mul(turn, move(-x, -y, -z)));
  }
  pane(name){
    let i = this.cage.windows.indexOf(name);
    if (i < 0) i = this.cage.windows.indexOf(name.includes('_l') ? 'window_lf' : name.includes('_r') ? 'window_rf' : name);
    return i < 0 ? 'intact' : this.pose.wreck.glass[i];
  }
  dentAt(cell, h){
    const d = [0, 0, 0];
    this.body.map.cells[cell].forEach((k, i) => {
      const w = (i & 1 ? h[0] : 1 - h[0])*(i & 2 ? h[1] : 1 - h[1])*(i & 4 ? h[2] : 1 - h[2]);
      for (let a = 0; a < 3; a++) d[a] += this.nodes.dent[k*3 + a]*w;
    });
    return Math.hypot(...d);
  }
  wheelDraws(out, i, at, turned){
    const w = this.body.wheels[i], m = w.side > 0 ? mul(at, turnX(turned)) : mul(at, mul(turnY(Math.PI), turnX(-turned)));
    out.push({mesh: w.tyre, model: m, rec: partRecord('rubber')}); out.push({mesh: w.rim, model: m, rec: partRecord('chrome', {rou: [0.1, 0.35]})});
  }
  draws(out, cageOn, lit){
    const {body, model, nodes, pose} = this, paint = bodyRecord(); paint.wear = 0;
    if (!lit) Object.assign(paint, PARKED_PAINT);
    const skins = body.prefix, shapesB = body.shapesB.slice(), open = [];
    for (const [name, p] of Object.entries(body.parts)){ const h = this.hinge(name); if (h){ open.push([p, h]); shapesB[p.at*4] = 10 + p.id; } }
    const lid = pose.panels.find(q => q.name === 'bonnet' && q.fallen);
    if (lid && body.parts.bonnet){ const p = body.parts.bonnet; open.push([p, null, looseMatrix(lid, this.cage, toWorld)]); shapesB[p.at*4] = 10 + p.id; }
    const skin = (mask, part) => ({mask, part, shapes: body.shapes, shapesB, arch: body.arch, archIn: body.archIn});
    const parts = {interior: partRecord('interior'), trim: partRecord('trim'), chrome: partRecord('chrome'), rubber: partRecord('rubber', {dirt: 0}), body: paint};
    if (cageOn){
      const r = nodes.rest, d = nodes.dent;
      for (let i = 0; i < r.length; i += 3) out.push({mesh: 'node', model, off: [r[i] + d[i], r[i + 1] + d[i + 1], r[i + 2] + d[i + 2]], rec: NODE});
    } else {
      for (const [m, mask] of [['skinBody', 1], ['skinCab', 3]]){
        out.push({mesh: skins + m, model, cage: nodes, skin: skin(mask, 0), rec: paint});
        for (const [p, h, at] of open) out.push({mesh: skins + m, model: at || model, hinge: h, cage: nodes, skin: skin(mask, p.id), rec: paint, noShadow: !at});
      }
      const loose = Object.fromEntries(Object.entries(LOOSE_MESH).map(([name, m]) => [skins + m, name]));
      for (const e of body.extras) out.push({mesh: e.mesh, ...(loose[e.mesh] ? this.loosePart(loose[e.mesh]) : {model}), cage: nodes, rec: parts[e.rec]});
      for (const l of body.lamps){
        const base = {head: 'lampHead', tail: 'lampTail', rev: 'lampRev'}[l.kind] || 'lampInd';
        l.broken = this.dentAt(...l.cell) > 0.12;
        out.push({mesh: l.mesh, model, cage: nodes, rec: partRecord(base, {kind: 2, emis: l.broken || !lit ? [0, 0, 0] : lampEmission(l.kind), dirt: 0})});
      }
    }
    pose.wheels.forEach((q, i) => {
      if (!q.gone) this.wheelDraws(out, i, mul(model, mul(move(...body.toLook(...q.hub)), mul(turnY(-q.steer), turnZ(body.wheels[i].side*q.camber)))), this.spin[i]);
    });
    for (const l of pose.loose)
      this.wheelDraws(out, l.index, mul(move(...toWorld(l.at)), mul(turnY(-l.heading), turnZ(l.lean))), l.turned);
    if (cageOn) return;
    for (const g of body.glass){
      const s = this.pane(g.name), door = g.door === 1 ? 'door_dside_f' : g.door === 2 ? 'door_pside_f' : '';
      out.push({mesh: skins + 'skinCab', model, hinge: door ? this.hinge(door) : null, cage: nodes, glass: true, crack: s === 'destroyed' ? 2 : s === 'damaged' ? 1 : 0, seed: g.part*7.3, skin: skin(2, g.part)});
    }
  }
  shatter(vel, speed){
    const {body, cage} = this;
    this.pose.wreck.glass.forEach((g, i) => {
      if (g !== 'destroyed' || !this.glassWas[i] || this.glassWas[i] === 'destroyed') return;
      const own = body.glass.find(x => x.name === cage.windows[i]); if (!own) return;
      const a = body.shapes.slice(own.part*4, own.part*4 + 2), side = body.shapesB[own.part*4 + 1] < 0.5;
      const local = side ? [body.shapesB[own.part*4 + 2]*body.foot[0]*0.85, a[1], a[0]] : [0, a[1], own.name === 'windscreen' ? body.nose[2] - 1.6 : body.foot[2] - body.foot[1] + 0.8];
      burst(M4.xf(this.model, local).slice(0, 3), speed < 90 ? vel : [0, 0, 0], 14, 0.4, SHARD, 2.5);
    });
    this.glassWas = this.pose.wreck.glass;
  }
  footprint(){ const {model, body} = this, c = M4.xf(model, [0, 0, body.foot[2]]); return [c[0], c[2], body.foot[0], body.foot[1], Math.atan2(model[8], model[10])]; }
}

function select(name){
  simSelect(name || $('car').value);
  loadCars();
}
function loadCars(){
  mine = mine || new CarView(0, 'a_'); parked = parked || new CarView(1, 'b_');
  mine.load(); parked.load(); peak = null; bits.length = 0; marks.reset();
}
function repair(){ simRepair(); loadCars(); }
function test(name){ stick = 0; simTest(name, +$('kmh').value); loadCars(); }

const plain = (col, rough, extra) => Object.assign({kind: 0, col, met: [0, 0], rou: [rough, rough], matA: [0.5, 0.5], coat: [0, 0, 0], baseRough: -1,
  flake: [0, 0, 0, 0], film: [1, 0], spec: [0, 0, 0, 0], aniso: 0, wear: 0, dirt: 0, emis: [0, 0, 0]}, extra || {});
const CONCRETE = plain([0.32, 0.31, 0.29], 0.9), STEEL = plain([0.22, 0.23, 0.24], 0.5), RUBBER = plain([0.012, 0.012, 0.013], 0.85);
const PARKED_PAINT = {col: [0.42, 0.43, 0.44], flake: [0, 0, 0, 0]};
const SHARD = plain([0.45, 0.55, 0.55], 0.12), NODE = plain([0.9, 0.35, 0.05], 0.4);

const marks = {
  n: 0, max: 6000, mesh: null, prev: [], buf: null,
  init(){
    const v = new Float32Array(this.max*4*7), idx = new Uint32Array(this.max*6);
    for (let i = 0; i < this.max; i++) idx.set([0, 1, 2, 0, 2, 3].map(k => i*4 + k), i*6);
    const vao = gl.createVertexArray(); gl.bindVertexArray(vao);
    this.buf = gl.createBuffer(); gl.bindBuffer(gl.ARRAY_BUFFER, this.buf); gl.bufferData(gl.ARRAY_BUFFER, v, gl.DYNAMIC_DRAW);
    for (const [loc, size, off] of [[0, 3, 0], [1, 3, 12], [2, 1, 24]]){ gl.enableVertexAttribArray(loc); gl.vertexAttribPointer(loc, size, gl.FLOAT, false, 28, off); }
    const ib = gl.createBuffer(); gl.bindBuffer(gl.ELEMENT_ARRAY_BUFFER, ib); gl.bufferData(gl.ELEMENT_ARRAY_BUFFER, idx, gl.STATIC_DRAW);
    gl.bindVertexArray(null);
    MESH.marks = {vao, count: 0};
  },
  reset(){ this.n = 0; this.prev = []; MESH.marks.count = 0; },
  add(i, at, on){
    const a = this.prev[i]; if (!on){ this.prev[i] = null; return; }
    if (!a){ this.prev[i] = at; return; }
    const d = v3.sub(at, a), l = Math.hypot(d[0], d[2]); if (l < 0.12) return;
    this.prev[i] = at; if (l > 4) return;
    const s = [d[2]/l*0.10, 0, -d[0]/l*0.10], y = 0.006, out = [];
    for (const p of [v3.sub(a, s), v3.add(a, s), v3.add(at, s), v3.sub(at, s)]) out.push(p[0], y, p[2], 0, 1, 0, 0);
    gl.bindBuffer(gl.ARRAY_BUFFER, this.buf); gl.bufferSubData(gl.ARRAY_BUFFER, (this.n % this.max)*4*28, new Float32Array(out));
    this.n++; MESH.marks.count = Math.min(this.n, this.max)*6;
  }
};

function burst(at, vel, count, spread, rec, life){
  for (let i = 0; i < count && bits.length < 70; i++){
    const r = () => (Math.random() - 0.5)*2;
    bits.push({p: v3.add(at, [r()*spread, r()*spread*0.4, r()*spread]), v: v3.add(v3.sc(vel, 0.4 + 0.5*Math.random()), [r()*2, 1 + Math.random()*2, r()*2]), a: Math.random()*6, rec, life: life*(0.6 + 0.4*Math.random())});
  }
}
function moveBits(dt){
  for (let i = bits.length - 1; i >= 0; i--){
    const b = bits[i]; b.life -= dt; if (b.life <= 0){ bits.splice(i, 1); continue; }
    b.v[1] -= 9.81*dt; b.p = v3.add(b.p, v3.sc(b.v, dt)); b.a += dt*9;
    if (b.p[1] < 0.01){ b.p[1] = 0.01; b.v = [b.v[0]*0.5, Math.abs(b.v[1])*0.25, b.v[2]*0.5]; }
  }
}

function advance(now){
  const real = last ? Math.min(0.05, (now - last)/1000) : 1/60; last = now;
  const dt = $('slow').checked ? real/8 : real;
  const inp = readInput(dt);
  simCam(look, camView, false);
  const was = state;
  state = JSON.parse(simStep(inp.stick, inp.stickY, inp.gas, inp.brk, inp.hb, dt, $('assist').checked));
  mine.update(state, dt); parked.update(state.other, dt);
  V.brake = state.brake; V.throttle = state.gear < 0 ? -state.throttle : state.throttle; V.handbrake = inp.hb;
  const w = state.wreck;
  if (w.impulse > 0) peak = {impulse: Math.max(w.impulse, peak ? peak.impulse : 0), speed: Math.max(w.hitSpeed, peak ? peak.speed : 0)};
  state.wheels.forEach((q, i) => {
    const hub = mine.body.toLook(...q.hub), at = M4.xf(mine.model, [hub[0], 0, hub[2]]);
    marks.add(i, [at[0], 0, at[2]], q.contact && q.x > 0.6 && (Math.abs(q.slip) > 0.2 || Math.abs(q.slipLat) > 0.15));
  });
  const vel = was ? v3.sc(v3.sub(toWorld([state.x, state.y, state.z]), toWorld([was.x, was.y, was.z])), 1/Math.max(dt, 1e-4)) : [0, 0, 0];
  const speed = Math.hypot(...vel);
  if (w.impulse > 60 && speed > 4 && speed < 90) burst(toWorld(w.hitPoint), vel, 3, 0.05, plain([0, 0, 0], 0.5, {kind: 2, emis: [9, 3.2, 0.5]}), 0.35);
  mine.shatter(vel, speed); parked.shatter([0, 0, 0], 0);
  moveBits(dt);
  hud(w);
}

function draws(){
  const out = [], cageOn = $('cage').checked;
  mine.draws(out, cageOn, true); parked.draws(out, cageOn, false);
  if (!$('clear').checked) lot.solids.forEach((s, i) => out.push({mesh: 'solid' + i, model: s.model, rec: s.radius ? STEEL : CONCRETE}));
  for (const b of bits) out.push({mesh: 'bit', model: mul(move(...b.p), mul(turnY(b.a), turnX(b.a*1.3))), rec: b.rec, noShadow: true});
  const gx = Math.round(-state.x/20)*20, gz = Math.round(state.y/20)*20;
  out.push({mesh: 'ground', off: [gx, 0, gz], rec: plain([0, 0, 0], 0.85, {kind: 3})});
  if (MESH.marks.count) out.push({mesh: 'marks', rec: RUBBER, noShadow: true});
  return out;
}

function camera(){
  const {model, body} = mine, centre = M4.xf(model, [0, 0.6, body.foot[2]]).slice(0, 3);
  const base = {shadow: centre, shadowRadius: 9, car: model, lamp: body.nose, fov: 45, up: [0, 1, 0]};
  if ($('orbit').checked){
    const c = Math.cos(orbit.pitch), heading = Math.atan2(model[8], model[10]);
    const eye = v3.add(centre, v3.sc([Math.sin(orbit.yaw + heading)*c, Math.sin(orbit.pitch), Math.cos(orbit.yaw + heading)*c], orbit.dist));
    eye[1] = Math.max(0.15, eye[1]);
    return Object.assign(base, {eye, target: centre});
  }
  const c = state.cam, eye = toWorld(c.eye), target = toWorld(c.target);
  const f = v3.norm(v3.sub(target, eye)), r = v3.norm(v3.cross(f, [0, 1, 0])), u = v3.cross(r, f);
  return Object.assign(base, {eye, target, fov: c.fov, up: v3.sub(v3.sc(u, Math.cos(c.roll)), v3.sc(r, Math.sin(c.roll)))});
}

const lamps = () => mine.body.lamps;
const ao = () => [mine.footprint(), parked.footprint()];

function hud(w){
  const css = getComputedStyle(document.documentElement);
  $('spd').textContent = Math.round(Math.abs(state.speed)*3.6);
  $('gear').textContent = state.gear < 0 ? 'R' : state.gear;
  drawGG(css); drawTach(css);
  const states = {intact: 0, damaged: 0, destroyed: 0}; w.glass.forEach(g => states[g]++);
  const worst = Object.entries(w.parts).sort((a, b) => b[1] - a[1]).slice(0, 4).filter(p => p[1] > 0.005);
  const rows = [['cage', mine.cage.real ? 'own lattice' : 'plain box'], ['deepest dent', (w.dent*100).toFixed(1) + ' cm'],
    ['hardest hit', peak ? (peak.speed*3.6).toFixed(0) + ' km/h' : '-'], ['hardest push in a step', peak ? (peak.impulse/1000).toFixed(1) + ' kN s' : '-'],
    ['body health', w.body.toFixed(0) + ' / 1000'], ['engine damage', w.engine >= 1000 ? 'dead' : w.engine.toFixed(0) + ' / 1000'], ['parked car', (state.other.wreck.dent*100).toFixed(1) + ' cm'], ['wheels off', state.loose.length + parked.pose.loose.length], ['windows', states.intact + ' whole, ' + states.damaged + ' cracked, ' + states.destroyed + ' gone'],
    ...worst.map(([n, d]) => [n, (d*100).toFixed(0) + ' %'])];
  $('dmg').innerHTML = rows.map(r => '<tr><td>' + r[0] + '</td><td class="n">' + r[1] + '</td></tr>').join('');
}

function ready(){
  MESH.node = roundedBox(0.025, 0.025, 0.025, 0.01); MESH.bit = roundedBox(0.012, 0.004, 0.016, 0.003); MESH.ground = plane(700);
  marks.init();
  setV('flkScale', 0.06);
}

function boot(){
  lot = JSON.parse(simLot());
  lot.solids.forEach((s, i) => {
    const at = toWorld(s.at);
    if (s.radius) MESH['solid' + i] = revolve([[0, -s.height/2, 0, -1], [s.radius, -s.height/2, 1, 0], [s.radius, s.height/2, 1, 0], [s.radius, s.height/2, 0, 1], [0, s.height/2, 0, 1]], 28);
    else MESH['solid' + i] = roundedBox(s.half[0], s.half[2], s.half[1], 0.04);
    s.model = s.radius ? mul(move(...at), new Float32Array([0,1,0,0, -1,0,0,0, 0,0,1,0, 0,0,0,1])) : mul(move(...at), turnY(-s.yaw));
  });
  const models = JSON.parse(simInit()), sel = $('car');
  for (const m of models){ const o = document.createElement('option'); o.value = m.model; o.textContent = m.model + '  (' + m.cls + ')'; sel.appendChild(o); }
  let pick = hash.get('car') || 'sedan';
  if (!models.some(m => m.model === pick)) pick = models[0].model;
  sel.value = pick; sel.onchange = () => { select(); sel.blur(); };
  $('reset').onclick = () => select(); $('repair').onclick = repair;
  const show = () => { $('kmhv').textContent = $('kmh').value + ' km/h'; };
  if (hash.get('kmh')) $('kmh').value = hash.get('kmh');
  $('kmh').oninput = show; show();
  lot.tests.forEach((t, i) => { const b = document.createElement('button'); b.textContent = (i + 1) + ' ' + t; b.onclick = () => { test(t); b.blur(); }; $('tests').appendChild(b); });
  addEventListener('keydown', e => {
    if (e.target.tagName === 'SELECT' || e.target.type === 'number') return;
    keys[e.code] = true;
    const n = /^Digit([1-9])$/.exec(e.code); if (n) test(lot.tests[n[1] - 1]);
    if (e.repeat) return;
    if (e.code === 'KeyR') select(); if (e.code === 'KeyF') repair(); if (e.code === 'KeyC') camView = (camView + 1) % 3;
    if (e.code === 'KeyV') $('orbit').checked = !$('orbit').checked; if (e.code === 'KeyT') $('slow').checked = !$('slow').checked;
    if (['Space', 'ArrowUp', 'ArrowDown', 'ArrowLeft', 'ArrowRight'].includes(e.code)) e.preventDefault();
  });
  addEventListener('keyup', e => { keys[e.code] = false; });
  let drag = null;
  canvas.addEventListener('pointerdown', e => { drag = [e.clientX, e.clientY]; canvas.setPointerCapture(e.pointerId); });
  canvas.addEventListener('pointermove', e => { if (!drag) return; orbit.yaw -= (e.clientX - drag[0])*0.006; orbit.pitch = Math.max(-0.05, Math.min(1.45, orbit.pitch + (e.clientY - drag[1])*0.006)); drag = [e.clientX, e.clientY]; });
  canvas.addEventListener('pointerup', () => { drag = null; });
  canvas.addEventListener('wheel', e => { e.preventDefault(); orbit.dist = Math.max(1.5, Math.min(40, orbit.dist*Math.exp(e.deltaY*0.001))); }, {passive: false});
  simSelect(pick);
  for (const t of ['car side', 'car rear', 'wall']){
    simTest(t, 100);
    for (let i = 0; i < 45; i++) simStep(0, 0, 0, 0, false, 1/60, true);
  }
  select();
  for (const k of ['yaw', 'pitch', 'dist']) if (hash.get(k)){ orbit[k] = +hash.get(k); $('orbit').checked = true; }
  if (hash.get('clear')) $('clear').checked = true;
  if (hash.get('cage')) $('cage').checked = true;
  if (hash.get('test')) test(hash.get('test'));
  const skip = +(hash.get('skip') || (hash.get('still') ? 0.1 : 0));
  for (let i = 0; i < skip*60; i++) advance(i*1000/60 + 1);
  if (skip) last = 0;
  if (hash.get('still')){ paused = true; }
  requestAnimationFrame(tick);
}
function tick(now){
  if (!paused) advance(now);
  try { draw(now); } catch (e){ report('frame: ' + e.message); return; }
  requestAnimationFrame(tick);
}

window.LOOK_HOST = {draws, camera, lamps, ao, ready};
return {boot, get state(){ return state; }};
})();
