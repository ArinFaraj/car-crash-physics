import * as THREE from 'three';
import {EffectComposer} from 'three/addons/postprocessing/EffectComposer.js';
import {RenderPass} from 'three/addons/postprocessing/RenderPass.js';
import {UnrealBloomPass} from 'three/addons/postprocessing/UnrealBloomPass.js';
import {ShaderPass} from 'three/addons/postprocessing/ShaderPass.js';
import {loadCar, CarView, foldPicture, toView, turnOf} from './car.js';
import {makeGround, concrete, boxGeo, rampMesh, barrelMesh, Smoke, Marks} from './world.js';
import {makeSky, SUN, SKY_SCALE} from './sky.js';
import {Plates, Decals, Flecks} from './effects.js';
import {Stamps, CarScars, WallScars} from './scars.js';
import {Controls} from './controls.js';
import {Recorder, read, pack, unpack} from './moment.js';
import {MODES, Arena, hud, result} from './game.js';

const $ = id => document.getElementById(id), V = THREE.Vector3;
const hash = new URLSearchParams(location.hash.slice(1)), num = (k, d) => hash.has(k) ? +hash.get(k) : d;
const fail = e => { $('note').style.display = 'grid'; $('note').textContent = 'It broke: ' + (e.message || e); window.demoError = String(e.stack || e); };
addEventListener('error', e => fail(e.error || e.message)); addEventListener('unhandledrejection', e => fail(e.reason));

// red, green, blue, metal, roughness
const PAINTS = {red: [0.46, 0.012, 0.008, 0.25, 0.34], blue: [0.012, 0.075, 0.30, 0.55, 0.33], silver: [0.50, 0.50, 0.52, 0.85, 0.34], white: [0.62, 0.61, 0.59, 0, 0.4], black: [0.007, 0.007, 0.009, 0.3, 0.36], green: [0.018, 0.085, 0.045, 0.5, 0.34], orange: [0.72, 0.17, 0.012, 0.2, 0.36]};
// How much push (kg m/s) one piece of each kind takes.
const COST = {plates: 80, glass: 130, sparks: 60, debris: 3600, bits: 13000, oil: 9000, dust: 300};
const LIGHT = 2.6, SKY = 0.95, EXPOSURE = 0.74, SLOW = 1/8;
const fingers = matchMedia('(pointer: coarse)').matches, lite = hash.has('lite') ? hash.get('lite') !== '0' : fingers;

const renderer = new THREE.WebGLRenderer({canvas: $('c'), antialias: false, powerPreference: 'high-performance'});
renderer.shadowMap.enabled = true; renderer.shadowMap.type = THREE.PCFShadowMap; renderer.toneMapping = THREE.NoToneMapping;
const scene = new THREE.Scene(), camera = new THREE.PerspectiveCamera(42, 1, 0.08, 2500);

const GRADE = {
  uniforms: {tDiffuse: {value: null}, rush: {value: 0}, tDepth: {value: null}, back: {value: new THREE.Matrix4()}, prev: {value: new THREE.Matrix4()}, carInv: {value: new THREE.Matrix4()}, carWas: {value: new THREE.Matrix4()}, blur: {value: 0}, exposure: {value: 1}, time: {value: 0}, aspect: {value: 1}},
  vertexShader: 'varying vec2 vUv; void main(){ vUv = uv; gl_Position = vec4(position.xy, 0.0, 1.0); }',
  fragmentShader: `varying vec2 vUv; uniform sampler2D tDiffuse; uniform float exposure, time, aspect, blur, rush; uniform sampler2D tDepth; uniform mat4 back, prev, carInv, carWas;
    vec3 smear(){
      vec3 c = texture2D(tDiffuse, vUv).rgb; if (blur <= 0.0) return c;
      vec4 w = back*vec4(vec3(vUv, texture2D(tDepth, vUv).r)*2.0 - 1.0, 1.0); w /= w.w;
      vec3 l = (carInv*w).xyz; bool own = all(lessThan(abs(l - vec3(0.0, 0.1, 0.0)), vec3(1.12, 0.80, 2.85)));
      vec4 q = prev*(own ? carWas*vec4(l, 1.0) : w); vec2 v = (vUv - (q.xy/q.w*0.5 + 0.5))*blur; float m = length(v); if (m < 0.0006) return c;
      v *= min(1.0, 0.045/m); float j = fract(sin(dot(gl_FragCoord.xy, vec2(12.9898, 78.233)))*43758.5453) - 0.5, sum = 1.0;
      for (int i = 0; i < 11; i++){ vec2 p = vUv + v*((float(i) + j)/10.0 - 0.5); vec4 s = back*vec4(vec3(p, textureLod(tDepth, p, 0.0).r)*2.0 - 1.0, 1.0); vec3 sl = (carInv*(s/s.w)).xyz;
        float k = own == all(lessThan(abs(sl - vec3(0.0, 0.1, 0.0)), vec3(1.12, 0.80, 2.85))) ? 1.0 : 0.02; c += textureLod(tDiffuse, p, 0.0).rgb*k; sum += k; }
      return c/sum;
    }
    vec3 curve(vec3 x){ const float A = 0.22, B = 0.30, C = 0.10, D = 0.20, E = 0.01, F = 0.30; return ((x*(A*x + C*B) + D*E)/(x*(A*x + B) + D*F)) - E/F; }
    void main(){
      vec3 c = smear()*exposure;
      c = max(curve(c*2.0)/curve(vec3(6.0)), 0.0);
      float l = dot(c, vec3(0.2126, 0.7152, 0.0722));
      c = mix(vec3(l), c, 1.08);
      c *= mix(vec3(0.99, 0.99, 1.03), vec3(1.025, 1.0, 0.965), smoothstep(0.03, 0.5, l));
      vec2 q = (vUv - 0.5)*vec2(mix(1.0, aspect, 0.4), 1.0);
      c *= 1.0 - 0.38*smoothstep(0.34, 0.98, length(q));
      c *= 1.0 - 0.75*rush*smoothstep(0.5, 2.5, length(vUv*2.0 - 1.0));
      c = mix(c*12.92, 1.055*pow(max(c, 1e-5), vec3(1.0/2.4)) - 0.055, step(0.0031308, c));
      c = mix(c, c*c*(3.0 - 2.0*c), 0.30)*0.975 + 0.012;
      c += (fract(sin(dot(vUv*vec2(1571.0, 947.0) + time, vec2(12.9898, 78.233)))*43758.5453) - 0.5)*0.012;
      gl_FragColor = vec4(c, 1.0);
    }`,
};
let composer, grade, depthRT, sharp = 1, pace = [];
function keepPace(ms){
  if (document.hidden || ms > 200){ pace.length = 0; return; }
  if (pace.push(ms) < 50) return;
  const mean = pace.reduce((a, b) => a + b)/50, fast = pace.sort((a, b) => a - b)[8] < 10; pace.length = 0;
  const want = fast ? 9.5 : 18.5, floor = lite ? 0.45 : fast ? 0.8 : 0.6;
  if (mean > want && sharp > floor){ sharp = Math.max(floor, sharp*Math.max(0.85, Math.sqrt(want*0.9/mean))); size(); }
}
function size(){
  const w = innerWidth, h = innerHeight; let r = Math.min(num('scale', devicePixelRatio), lite ? 1.75 : 2);
  sharp = Math.max(sharp, 0.6/Math.max(r, 1)); r *= sharp; renderer.setPixelRatio(r); renderer.setSize(w, h, false);
  const [vw, vh] = viewSize(); composer.setPixelRatio(r); composer.setSize(vw, vh); depthRT.setSize(Math.round(vw*r), Math.round(vh*r)); smoke.mat.uniforms.res.value.set(vw*r, vh*r);
  camera.aspect = vw/vh; camera.updateProjectionMatrix(); grade.uniforms.aspect.value = vw/vh;
}
const split = () => !!game && game.view === 'split';
// Side by side on a wide screen, one above the other on a tall one.
const viewSize = () => !split() ? [innerWidth, innerHeight] : innerWidth >= innerHeight ? [Math.floor(innerWidth/2), innerHeight] : [innerWidth, Math.floor(innerHeight/2)];

let state, mine, other, sun, ground, folds, stamps, smoke, plates, decals, flecks, marks, walls, lot, scars = [];
// The game being played, if any: its kind, how the screen is shared and whether it has ended.
let game = null, arena, scenes, propsAll = [], setup = {mode: 'derby', view: 'split'};
let model = '', paint = 'red', owed = {}, slow = false, lattice = false, last = 0, shake = 0, hardest = 0, busy = false, paused = false, late = 0, again = null, replay = null, controls, props = [], cement, seeThrough;
const cars = {}, velocity = new V(), before = new V(), tape = new Recorder();

function restart(){
  was.ok = false; arena?.clear(); mine.reset(); other.reset(); smoke.clear(); plates.clear(); decals.clear(); flecks.clear(); marks.clear(); for (const s of scars) s.clear(); walls.clear();
  owed = {}; hardest = 0; late = 0; before.set(NaN, 0, 0);
}
function begin(name, kmh){
  if (game) leaveGame();
  if (name) simTest(name, kmh); else simSelect(model);
  restart(); tape.start({car: model, paint, test: name, kmh}); again = name && {name, kmh}; hold(false);
  $('last').textContent = name ? `${first(name)} ${kmh}` : 'Reset';
}
/// A stunt first runs at the speed it is made for, after that at the speed on the slider.
function run(name){
  if (lot.stunts[name] && again?.name !== name){ $('kmh').value = lot.stunts[name]; showSpeed(); }
  begin(name, +$('kmh').value); if (document.body.classList.contains('fingers')) menu(false);
}
const first = t => t[0].toUpperCase() + t.slice(1);
const showSpeed = () => { $('kmhv').textContent = $('kmh').value + ' km/h'; };
const mend = () => { if (game) return; simRepair(); restart(); };
function hold(on){ paused = on; $('pause').classList.toggle('on', on); $('pause').querySelector('use').setAttribute('href', on ? '#i-play' : '#i-pause'); }

async function pick(name){
  busy = true; model = name; simSelect(name);
  const cage = JSON.parse(simCage(0)), spec = JSON.parse(simSpec(0)); if (!cars[name]) cars[name] = loadCar(`cars/${name}.glb`, cage, spec);
  const loaded = await cars[name]; if (model !== name) return;
  for (const c of [mine, other]) c?.dispose(); for (const s of scars) s.dispose();
  simSelect(name); mine = new CarView(0, loaded, JSON.parse(simCage(0)), folds, PAINTS[paint], scene); other = new CarView(1, loaded, JSON.parse(simCage(1)), folds, PAINTS[paint === 'silver' ? 'white' : 'silver'], scene);
  scene.add(mine.root, other.root); scars = [new CarScars(renderer, mine, stamps), new CarScars(renderer, other, stamps)];
  breakable(mine, () => velocity.clone()); breakable(other, () => new V()); for (const c of [mine, other]) c.showLattice(lattice);
  for (const b of $('cars').children) b.classList.toggle('on', b.dataset.car === name); begin(null, 0); busy = false;
}

const IDLE = {stick: 0, y: 0, gas: 0, brk: 0, hb: false};
/// Moves everything on by [dt] and the camera by [view]. The camera also turns while time stands still.
function step(dt, i = IDLE, view = dt){
  state = JSON.parse(simStep(i.stick, i.y, i.gas, i.brk, i.hb, dt, view)); if (dt > 0){
    for (const i of state.match?.respawned || []){ [mine, other][i].reset(); scars[i].clear(); }
    mine.update(state, dt); other.update(state.other, dt); mine.lamps(true, state.brake > 0.05); other.lamps(!!game, false);
    state.props.forEach((q, n) => { props[n].position.set(...toView(q[0], q[1], q[2])); props[n].quaternion.copy(turnOf(q.slice(3))); });
    const p = new V(...toView(state.x, state.y, state.z)); velocity.copy(p).sub(before).divideScalar(Math.max(dt, 1e-4)); before.copy(p); if (!(velocity.length() < 90)) velocity.set(0, 0, 0);
    effects(dt); smoke.update(dt, camera.position); plates.update(dt); decals.update(dt); flecks.update(dt);
  }
}

const ball = s => new V(Math.random() - 0.5, Math.random() - 0.5, Math.random() - 0.5).normalize().multiplyScalar(s), r = () => Math.random() - 0.5;
const due = (k, x) => { owed[k] = (owed[k] || 0) + x; const n = Math.floor(owed[k]); owed[k] -= n; return n; };

function effects(dt){
  const w = state.wreck, fast = velocity.length(); hardest = Math.max(hardest, w.hitSpeed);
  state.wheels.forEach((q, i) => {
    const hub = new V(...toView(...q.touch)); hub.y += 0.004;
    const slip = q.contact && !q.gone && q.x > 0.6 ? Math.min(1, Math.max(Math.abs(q.slip)*1.6, Math.abs(q.slipLat)*2.2)) : 0;
    marks.add(i, hub, slip > 0.22 && fast > 0.8 ? Math.min(0.62, slip*0.75) : 0);
    if (slip > 0.35 && Math.random() < dt*30*slip*Math.min(1, fast/4)) smoke.add(hub.clone().add(new V(r()*0.3, 0.1, r()*0.3)), velocity.clone().multiplyScalar(0.22).add(new V(r(), 0.5, r())), 0.20, 0.9, 1.0 + Math.random()*1.2, 0.24*slip);
  });
  if (game) second(dt);
  const hit = new V(...toView(...w.hitPoint));
  if (w.impulse > 250) crash(hit, velocity, w.impulse, onStone(hit));
  else if (w.impulse > 40 && fast > 4) flecks.sparks(hit, velocity, due('sparks', Math.min(5, w.impulse/40)), 3);
  if (w.impulse > 20){
    const e = mine.root.matrix.elements, close = lot.blocks.filter(s => { const at = toView(...s.at); return Math.hypot(at[0] - e[12], at[2] - e[14]) < (s.radius || Math.hypot(s.half[0], s.half[1])) + 4; });
    walls.mark(scars[0].meet(p => { for (const s of close){ const f = walls.face(s, p); if (f) return f; } return null; }, dt), dt, mine.paint);
  } else scars[0].last = null;
  const o = state.other.wreck;
  if (o.impulse > 20 && centreOf(mine).distanceTo(centreOf(other)) < 6.5){
    const h = new V(...toView(...o.hitPoint)), mid = c => new V(0, 0, 0).applyMatrix4(c.root.matrix), toward = mid(other).sub(mid(mine)).setY(0).normalize();
    for (const [k, way] of [[0, -1], [1, 1]]){ const n = toward.clone().multiplyScalar(way); scars[k].meet((p, q) => q.dot(n) < -0.3 ? {n} : null, dt, h); }
  } else scars[1].last = null;
  for (const [car, q, v] of [[mine, state, velocity], [other, state.other, new V()]]){
    const e = q.wreck.engine; if (e < 180 || Math.random() > dt*Math.min(26, 5 + e/30)) continue;
    const at = new V(r()*1.1, 0.25, -1.75 + r()*0.5); at.add(car.shiftAt(at)).applyMatrix4(car.root.matrix);
    smoke.add(at, v.clone().multiplyScalar(0.5).add(new V(r()*0.4, 1.1 + Math.random()*0.7, r()*0.4)), 0.09, 0.42, 1.1 + Math.random()*1.1, 0.17, 0.05);
  }
  shake *= Math.exp(-6*dt);
}

// What only the car of the second player leaves behind: tyre marks and the bits of its own crashes.
const lastOther = new V(NaN, 0, 0), otherVel = new V();
function second(dt){
  const o = state.other, p = new V(...toView(o.x, o.y, o.z)); otherVel.copy(p).sub(lastOther).divideScalar(Math.max(dt, 1e-4)); lastOther.copy(p); if (!(otherVel.length() < 90)) otherVel.set(0, 0, 0);
  o.wheels.forEach((q, i) => {
    const at = new V(...toView(...q.touch)); at.y += 0.004;
    const slip = q.contact && !q.gone && q.x > 0.6 ? Math.min(1, Math.max(Math.abs(q.slip)*1.6, Math.abs(q.slipLat)*2.2)) : 0;
    marks.add(i + 4, at, slip > 0.22 && otherVel.length() > 0.8 ? Math.min(0.62, slip*0.75) : 0);
  });
  const hit = new V(...toView(...o.wreck.hitPoint)); if (o.wreck.impulse > 250) crash(hit, otherVel, o.wreck.impulse, onStone(hit));
  for (const e of state.match.events){
    if (e.kind !== 'mine' && e.kind !== 'tnt') continue;
    const at = new V(...toView(...e.at)); at.y += 0.4; flecks.sparks(at, new V(), e.kind === 'tnt' ? 90 : 45, 11);
    for (let i = 0; i < (e.kind === 'tnt' ? 22 : 10); i++){ const c = ball(1 + 2*Math.random()); c.y = Math.abs(c.y); smoke.add(at.clone().add(c.clone().multiplyScalar(0.3)), c.multiplyScalar(2), 0.3, 1.8, 0.8 + Math.random(), 0.7, Math.random() < 0.5 ? 0.1 : 0.9); }
    shake = 1;
  }
}

const onStone = p => lot.blocks.some(s => { const at = toView(...s.at); return !s.radius && s.mesh.visible && Math.hypot(p.x - at[0], p.z - at[2]) < Math.hypot(s.half[0], s.half[1]) + 0.8; });
function block(p, v, pad = 0.03){
  for (const s of lot.blocks){
    const at = toView(...s.at); if (!s.mesh.visible || p.y > at[1] + (s.radius ? s.height/2 : s.half[2])) continue;
    const dx = p.x - at[0], dz = p.z - at[2], c = Math.cos(s.yaw || 0), n = Math.sin(s.yaw || 0); let nx, nz, deep;
    if (s.radius){ const l = Math.hypot(dx, dz) || 1; deep = s.radius + pad - l; nx = dx/l; nz = dz/l; }
    else {
      const x = c*dx - n*dz, z = n*dx + c*dz, ex = s.half[0] + pad - Math.abs(x), ez = s.half[1] + pad - Math.abs(z);
      deep = Math.min(ex, ez); const lx = ex < ez ? Math.sign(x) || 1 : 0, lz = ex < ez ? 0 : Math.sign(z) || 1; nx = c*lx + n*lz; nz = -n*lx + c*lz;
    }
    if (deep <= 0) continue;
    p.x += nx*deep; p.z += nz*deep; const f = v.x*nx + v.z*nz; if (f < 0){ v.x -= 1.45*f*nx; v.z -= 1.45*f*nz; }
  }
}
function crash(hit, v, impulse, stone){
  const near = s => hit.clone().add(new V(r()*s, r()*0.45, r()*s)), carry = f => v.clone().multiplyScalar(f*Math.random()), hard = Math.min(1, impulse/6000), done = owed.total = (owed.total || 0) + impulse;
  for (let i = due('plates', Math.min(16, impulse/COST.plates)); i > 0; i--) plates.add(near(0.7), carry(0.25).add(new V(r()*4, 0.3 + Math.random()*2.6, r()*4)));
  flecks.bang(hit, v, due('glass', Math.min(16, impulse/COST.glass)));
  flecks.sparks(hit, v, due('sparks', Math.min(40, impulse/COST.sparks)), 7);
  for (let i = due('debris', Math.min(1, impulse/COST.debris)); i > 0; i--) decals.drop('debris', near(1.3), carry(0.5).add(new V(r()*1.6, 0, r()*1.6)));
  for (let i = due('bits', Math.min(1, impulse/COST.bits)); i > 0; i--) decals.drop('glass', near(1.5), carry(0.6).add(new V(r()*2, 0, r()*2)));
  if (done > COST.oil && !owed.oil){ owed.oil = 1; decals.drop('oil', new V(r()*0.4, 0.1, -1.5).applyMatrix4(mine.root.matrix), carry(0.3)); }
  for (let i = due('dust', Math.min(7, impulse/COST.dust)); i > 0; i--){
    const d = stone ? 1 : 0.55, c = ball(0.5 + 0.7*Math.random()); c.y = Math.abs(c.y)*0.6;
    smoke.add(hit.clone().add(c), carry(0.2).addScaledVector(c, 1.6 + 1.6*Math.random()).add(new V(0, 0.4, 0)), 0.16 + 0.16*Math.random(), stone ? 1.5 : 0.9, 1 + Math.random(), (stone ? 0.75 : 0.62)*(0.6 + 0.4*hard), Math.random() < 0.45 ? d : 0.15);
  }
  shake = Math.min(1, shake + impulse/9000);
}
function breakable(car, speed){
  let owed = 0;
  car.onFall = list => {
    for (const [x, y, z, a, b, c, i, j, k, area, film] of list){
      const p = new V(...toView(x, y, z)), v = new V(...toView(a, b, c)); flecks.crumbs(p, v, new V(...toView(i, j, k)), area*(film ? 0.3 : 1));
      owed += area*(film ? 0.8 : 2.2); if (owed > 1){ owed--; decals.drop('glass', p, v); }
    }
  };
  car.onLens = (lamp, p) => { const v = speed(); flecks.lens(p, v, lamp > 2 ? [0.9, 0.05, 0.05] : [0.85, 0.87, 0.9]); if (lamp < 3) decals.drop('glass', p, v.multiplyScalar(0.4)); };
}

// Whether a wall stands between two points.
function between(wall, a, b){
  const inv = wall.matrixWorld.clone().invert(), p = a.clone().applyMatrix4(inv), q = b.clone().applyMatrix4(inv), h = wall.userData.half; let lo = 0, hi = 1;
  for (const k of ['x', 'y', 'z']){
    const d = q[k] - p[k], w = h[k] + 0.2; if (Math.abs(d) < 1e-6){ if (Math.abs(p[k]) > w) return false; continue; }
    const u = (-w - p[k])/d, v = (w - p[k])/d; lo = Math.max(lo, Math.min(u, v)); hi = Math.min(hi, Math.max(u, v));
  }
  return lo < hi;
}
function look(c = state.cam, who = mine){
  const from = new V(...toView(...c.pivot)), ahead = new V(...toView(...c.target)); camera.position.set(...toView(...c.eye)); ahead.sub(camera.position);
  camera.position.y = Math.max(c.floor + 0.22, camera.position.y);
  for (const w of lot.blocks) if (!w.radius) w.mesh.material = between(w.mesh, from, camera.position) ? seeThrough : cement;
  // A camera outside the arena looks through the wall it is behind.
  if (game) for (const w of lot.blocks) if (!w.radius){
    const [x, y] = w.at, out = Math.abs(x) > 30 ? Math.sign(x)*(camera.position.x - x) > -2 : (y < 20 ? -camera.position.z - y < 2 : y > 60 && -camera.position.z - y > -2);
    if (out && Math.max(w.half[0], w.half[1]) > 20) w.mesh.material = seeThrough;
  }
  if (shake > 0.01 && !paused){ const t = performance.now()/1000; camera.position.x += Math.sin(t*61)*0.025*shake; camera.position.y += Math.sin(t*77)*0.02*shake; }
  camera.up.set(0, 1, 0); camera.lookAt(ahead.add(camera.position)); camera.rotateZ(-c.roll);
  // A tall narrow screen would cut the car off on both sides.
  const tall = Math.tan(num('fov', c.fov)*Math.PI/360), wide = Math.tan(21*Math.PI/180)/camera.aspect; camera.fov = 2*Math.atan(Math.min(1.05, Math.max(tall, wide)))*180/Math.PI;
  camera.updateProjectionMatrix(); camera.updateMatrixWorld();
  light(centreOf(who).setY(0), 8);
}
// Shadows are drawn only around the place the camera is on.
function light(near, half){
  const s = sun.shadow.camera; if (s.right !== half){ Object.assign(s, {left: -half, right: half, top: half, bottom: -half}); s.updateProjectionMatrix(); }
  sun.target.position.copy(near); sun.position.copy(near).addScaledVector(sun.userData.dir, 60); sun.target.updateMatrixWorld();
  [mine, other].forEach((v, i) => { const e = v.root.matrix.elements; ground.u.spots.value[i].set(0.84, 2.2, 0, 0); ground.u.spotAt.value[i].set(centreOf(v).x, centreOf(v).z, Math.atan2(e[8], e[10]), Math.max(0, e[5])); });
}
const centreOf = c => new V(0, 0, 0).applyMatrix4(c.root.matrix);

// One camera that keeps both cars in the picture.
const both = {at: null, far: 0};
function lookBoth(dt){
  const a = centreOf(mine), b = centreOf(other), mid = a.clone().add(b).multiplyScalar(0.5).setY(0);
  camera.fov = 42; camera.updateProjectionMatrix();
  const tan = Math.tan(21*Math.PI/180), far = Math.max(22, (Math.abs(a.x - b.x)/2 + 6)/(tan*camera.aspect), (Math.abs(a.z - b.z)/2 + 5)/tan*1.05);
  if (!both.at){ both.at = mid.clone(); both.far = far; }
  const k = 1 - Math.exp(-4*dt); both.at.lerp(mid, k); both.far += (far - both.far)*k;
  camera.position.set(both.at.x, both.far*0.84, both.at.z + both.far*0.54); camera.up.set(0, 1, 0); camera.lookAt(both.at);
  if (shake > 0.01 && !paused){ const t = performance.now()/1000; camera.position.x += Math.sin(t*61)*0.08*shake; }
  camera.updateMatrixWorld(); light(both.at.clone(), Math.min(34, Math.max(10, a.distanceTo(b)/2 + 8)));
  for (const w of lot.blocks) if (!w.radius) w.mesh.material = cement;
}
function picture(now, dt){
  if (!game){ look(); return draw(now); }
  if (game.view === 'shared'){ lookBoth(dt); return draw(now); }
  const [w, h] = viewSize(), wide = innerWidth >= innerHeight;
  renderer.setScissorTest(true);
  [[state.cam, mine], [state.cam2, other]].forEach(([c, who], i) => {
    const x = wide ? i*w : 0, y = wide ? 0 : (1 - i)*h; renderer.setViewport(x, y, w, h); renderer.setScissor(x, y, w, h);
    look(c, who); draw(now);
  });
  renderer.setScissorTest(false); renderer.setViewport(0, 0, innerWidth, innerHeight);
}

const hidden = [], swapped = [], flat = new THREE.MeshBasicMaterial({colorWrite: false}), was = {vp: new THREE.Matrix4(), car: new THREE.Matrix4(), ok: false};
function draw(now){
  grade.uniforms.time.value = (now/1000) % 7;
  const driving = velocity.length() > 2 && !paused;
  if (smoke.list.length || driving && !lite){
    smoke.mesh.visible = false; scene.traverse(o => { if (!o.isMesh || !o.visible) return; if (o.material.transparent){ o.visible = false; hidden.push(o); } else { swapped.push([o, o.material]); o.material = o.customDepthMaterial || (o.isInstancedMesh ? o.material : flat); } });
    const bg = scene.background, sh = renderer.shadowMap.autoUpdate; scene.background = null; renderer.shadowMap.autoUpdate = false;
    renderer.setRenderTarget(depthRT); renderer.clear(); renderer.render(scene, camera); renderer.setRenderTarget(null);
    scene.background = bg; renderer.shadowMap.autoUpdate = sh; for (const o of hidden) o.visible = true; for (const [o, m] of swapped) o.material = m; hidden.length = swapped.length = 0; smoke.mesh.visible = true;
    smoke.mat.uniforms.near.value = camera.near; smoke.mat.uniforms.far.value = camera.far;
  }
  const g = grade.uniforms, vp = new THREE.Matrix4().multiplyMatrices(camera.projectionMatrix, camera.matrixWorldInverse);
  g.tDepth.value = depthRT.depthTexture; g.back.value.copy(vp).invert(); g.carInv.value.copy(mine.root.matrix).invert(); g.prev.value.copy(was.vp); g.carWas.value.copy(was.car);
  g.blur.value = driving && was.ok && !lite && !game ? 0.5 : 0; g.rush.value = game || state.cam.watching ? 0 : state.cam.vignette;
  composer.render();
  was.vp.copy(vp); was.car.copy(mine.root.matrix); was.ok = !paused;
}
function tell(){
  const w = state.wreck, whole = w.glass.filter(g => g === 'intact').length, off = state.panels.filter(p => p.fallen).length + state.loose.length;
  $('spd').textContent = Math.round(Math.abs(state.speed)*3.6); $('gear').textContent = 'km/h, ' + (state.gear < 0 ? 'reverse' : 'gear ' + state.gear); if (!document.body.classList.contains('menu')) return;
  const rows = [['Deepest dent', (w.dent*100).toFixed(0) + ' cm'], ['Hardest hit', (hardest*3.6).toFixed(0) + ' km/h'], ['Windows whole', whole + ' of ' + w.glass.length], ['Parts lost', off], ['Engine', w.engine >= 1000 ? 'dead' : Math.round(100 - w.engine/10) + ' %']];
  $('told').innerHTML = rows.map(([a, b]) => `<dt>${a}</dt><dd>${b}</dd>`).join('');
}
function frame(now){
  requestAnimationFrame(frame); if (busy) return;
  if (last) keepPace(now - last);
  const real = last ? Math.min(0.1, (now - last)/1000) : 1/60; last = now;
  for (let p = 0; p < 2; p++) for (const n of controls.presses(real, p)) padButton(n, p); if (busy) return;
  const c = controls.camera(real); simCam(c.yaw, c.pitch, c.zoom, c.held);
  let ms = 0, i = IDLE, wants;
  if (game){ const two = controls.drive(real, 1); wants = controls.drive(real, 0); simInput2(two.stick, two.y, two.gas, two.brk, two.hb); }
  else wants = controls.drive(real);
  if (paused && !replay && !game && (wants.gas || wants.brk)) hold(false);
  if (!paused){
    late += real*1000*(slow ? SLOW : 1); if (late > 66) late = 33;
    if (replay) ({ms, i} = nextOf(replay)); else { ms = Math.min(33, Math.floor(late), Math.max(5, Math.round(BUDGET/cost))); if (ms){ late -= ms; i = game ? wants : tape.take(ms, wants); } }
  }
  const since = performance.now(); step(ms/1000, i, real);
  // On a slow machine a hard crash runs in slow motion instead of in jumps.
  if (ms > 4){ const took = (performance.now() - since)/ms; cost += (took - cost)*(took > cost ? 0.5 : 0.15); }
  if (game) follow(now);
  picture(now, real); tell();
}

// The score, the things lying around and the end of a game.
function follow(now){
  const m = state.match; if (!m) return;
  arena.update(m, [centreOf(mine), centreOf(other)], now/1000); hud(m);
  if (m.winner !== undefined && !game.over){
    game.over = true; const [title, line] = result(m); setTimeout(() => { if (game?.over) card(title, line, false); }, 1200);
  }
}

// The card shown while a game is paused or over.
function card(title, line, resume){
  $('endt').textContent = title; $('endl').textContent = line; $('resume').hidden = !resume; $('end').hidden = false; chosen = 0;
}
function pauseGame(on){ if (!game || game.over) return; hold(on); if (on) card('Paused', MODES[game.mode].name, true); else $('end').hidden = true; }
function scene_(isArena){
  lot = scenes[isArena ? 1 : 0]; scenes.forEach((s, i) => { for (const b of s.solids) b.mesh.visible = i === +isArena && !hash.has('clear'); });
  propsAll.forEach((p, i) => { p.visible = i < lot.props.length; }); props = propsAll;
}
function startGame(mode, view){
  if (replay) leave();
  setup = {mode, view}; scene_(true); game = {mode, view, over: false}; again = null; hold(false); menu(false);
  simMatch(mode, 1 + Math.floor(Math.random()*1e6)); restart(); both.at = null; lastOther.set(NaN, 0, 0); other.setPaint(PAINTS[paint === 'blue' ? 'orange' : 'blue']);
  document.body.classList.add('playing'); document.body.classList.toggle('split', view === 'split'); $('start').hidden = $('end').hidden = true; size(); step(1/60);
}
function leaveGame(){
  if (!game) return; game = null; document.body.classList.remove('playing', 'split'); $('end').hidden = true; scene_(false); hold(false);
  other.setPaint(PAINTS[paint === 'silver' ? 'white' : 'silver']); size();
}
function toFree(){ leaveGame(); $('start').hidden = true; begin(null, 0); menu(!fingers && innerWidth > 760); }
function toStart(){ if (replay) leave(); if (game) leaveGame(); menu(false); begin(null, 0); $('start').hidden = false; chosen = 0; mark(); }
function mark(){
  for (const b of $('modes').children) b.classList.toggle('on', b.dataset.mode === setup.mode);
  for (const b of $('views').children) b.classList.toggle('on', b.dataset.view === setup.view);
  for (const b of $('startcars').children) b.classList.toggle('on', b.dataset.car === model);
  $('viewrow').hidden = setup.mode === 'free'; $('how').hidden = setup.mode === 'free';
}

// A replay runs on the frames it was driven in.
function nextOf(r){
  if (r.at >= r.frames.length){ hold(true); return {ms: 0, i: IDLE}; }
  if (late < r.frames[r.at][0]) return {ms: 0, i: IDLE};
  const i = pop(r); late -= i.ms; return {ms: i.ms, i};
}
function pop(r){ if (r.at && read(r.frames[r.at - 1]).repair) mend(); return read(r.frames[r.at++]); }
const TAIL = 5000, BUDGET = 26;
let cost = 0.2;
async function play(){
  busy = true; $('note').textContent = 'Loading the replay...'; $('note').style.display = 'grid'; const r = replay, a = r.about; begin(a.test, a.kmh); r.at = 0;
  let left = r.frames.reduce((s, f) => s + f[0], 0), since = performance.now();
  while (left > TAIL && r.at < r.frames.length){
    const i = pop(r); step(i.ms/1000, i); left -= i.ms;
    if (performance.now() - since > 60){ await new Promise(done => setTimeout(done)); since = performance.now(); }
  }
  if (!state) step(0); simFace(...a.cam); step(0, IDLE, 1/60); $('note').style.display = 'none'; last = 0; late = 0; busy = false;
}
async function openMoment(text){
  replay = await unpack(text); replay.at = 0; const a = replay.about; if (PAINTS[a.paint]) paint = a.paint; await pick(a.car); document.body.classList.add('replaying');
  $('what').textContent = `Replay: ${a.car}, ${a.test ? `${a.test} ${a.kmh} km/h` : 'free drive'}`; $('replay').hidden = false; menu(false); await play();
}
function leave(){ replay = null; $('replay').hidden = true; document.body.classList.remove('replaying'); history.replaceState(null, '', location.pathname); hold(false); }
async function save(){
  if (replay) return toast('This already is a replay. Its link is in the address bar.');
  if (tape.full) return toast('Too long to save. Press Reset and do it again.'); if (!tape.frames.length) return toast('Nothing has happened yet.');
  const url = `${location.origin}${location.pathname}#moment=${await pack({...tape.about, cam: JSON.parse(simView())}, tape.frames)}`, text = `Link copied. It replays the last ${Math.max(1, Math.round(Math.min(tape.seconds, TAIL/1000)))} s.`; window.lastMoment = url;
  if (fingers && navigator.share) return navigator.share({title: document.title, url}).catch(() => {});
  try { await navigator.clipboard.writeText(url); toast(text); } catch { prompt('Copy this link', url); }
}
let toasting = 0;
function toast(text){ $('toast').textContent = text; $('toast').classList.add('on'); clearTimeout(toasting); toasting = setTimeout(() => $('toast').classList.remove('on'), 4000); }

const whole = () => document.fullscreenElement || document.webkitFullscreenElement;
function fullScreen(){
  const d = document, e = d.documentElement; if (whole()) return (d.exitFullscreen || d.webkitExitFullscreen).call(d);
  const ask = e.requestFullscreen || e.webkitRequestFullscreen; if (!ask) return toast('This browser has no full screen. On an iPhone tap Share, then Add to Home Screen, and open it from there.');
  Promise.resolve(ask.call(e, {navigationUI: 'hide'})).catch(() => toast('The browser did not allow full screen.'));
}
function menu(on){ document.body.classList.toggle('menu', on); $('open').setAttribute('aria-expanded', on); }

/// The key each gamepad button stands for: X again, Y repair, LB slow, Back reset, Start menu,
/// right stick camera back, d-pad up pause and down lattice.
const PAD_KEYS = {2: 'Enter', 3: 'KeyF', 4: 'KeyT', 8: 'KeyR', 9: 'KeyM', 11: 'KeyC', 12: 'KeyP', 13: 'KeyL'};
let act = {}, chosen = 0;
const layer = () => !$('start').hidden ? $('start') : !$('end').hidden ? $('end') : $('menu');
const choices = () => [...layer().querySelectorAll('button, input')].filter(e => e.offsetParent);
function choose(to){
  const all = choices(); chosen = (to + all.length) % all.length; all[chosen].focus(); all[chosen].scrollIntoView({block: 'nearest'});
}
function speed(by){ $('kmh').value = +$('kmh').value + by; showSpeed(); }
function padButton(n, player){
  document.body.classList.add('padded');
  if (game && $('end').hidden){
    if (n === 9) pauseGame(true); else if (n === 3) simAsk(player);
    return;
  }
  const covered = !$('start').hidden || !$('end').hidden;
  if (covered || document.body.classList.contains('menu')){
    const e = choices()[chosen], on = document.activeElement === e, side = n === 14 ? -1 : n === 15 ? 1 : 0;
    if (n === 1) return !$('end').hidden ? pauseGame(false) : menu(false);
    if (covered && n === 9) return !$('end').hidden ? pauseGame(false) : $('play').click();
    if (side && on && e.type === 'range') return speed(10*side);
    if (n >= 12) return choose(on ? chosen + (n === 12 || n === 14 ? -1 : 1) : chosen);
    if (n === 0){ if (!on) return choose(chosen); e.click(); if (!busy && (document.body.classList.contains('menu') || !$('start').hidden)) choose(chosen); return; }
    if (covered) return;
  }
  if (n === 14 || n === 15){ speed(n === 14 ? -10 : 10); return toast($('kmhv').textContent); }
  act[PAD_KEYS[n]]?.();
}

async function boot(){
  if (!window.simIsReady) await new Promise(done => { window.simReady = done; });
  const sky = makeSky(renderer, scene, lite ? 2048 : 4096); scene.environmentIntensity = SKY*SKY_SCALE;
  sun = new THREE.DirectionalLight(new THREE.Color(1.0, 0.91, 0.78), LIGHT*Math.PI); sun.userData.dir = SUN;
  sun.castShadow = true; sun.shadow.mapSize.setScalar(lite ? 2048 : 4096); sun.shadow.bias = -0.0004; sun.shadow.normalBias = 0.012;
  Object.assign(sun.shadow.camera, {left: -8, right: 8, top: 8, bottom: -8, near: 1, far: 130}); scene.add(sun, sun.target);
  ground = makeGround(sky, 'tex/'); scene.add(ground.mesh); folds = foldPicture();

  const names = JSON.parse(simInit()).map(m => m.model); scenes = [JSON.parse(simLot(false)), JSON.parse(simLot(true))];
  cement = concrete('tex/'); seeThrough = cement.clone(); Object.assign(seeThrough, {transparent: true, opacity: 0.16, depthWrite: false});
  const steel = new THREE.MeshStandardMaterial({color: 0x8b8d8c, metalness: 0.8, roughness: 0.45});
  for (const one of scenes){
    one.blocks = one.solids.filter(s => !s.grid);
    for (const s of one.solids){
      if (s.grid){ const m = rampMesh(s, cement); m.castShadow = m.receiveShadow = true; scene.add(m); s.mesh = m; continue; }
      const m = s.radius ? new THREE.Mesh(new THREE.CylinderGeometry(s.radius, s.radius, s.height, 28), steel) : new THREE.Mesh(boxGeo(s.half[0]*2, s.half[2]*2, s.half[1]*2, 3), cement);
      m.position.set(...toView(...s.at)); if (s.yaw) m.rotation.y = s.yaw; m.castShadow = m.receiveShadow = true; scene.add(m); s.mesh = m; if (!s.radius) m.userData.half = new V(s.half[0], s.half[2], s.half[1]);
    }
  }
  propsAll = Array.from({length: Math.max(...scenes.map(s => s.props.length))}, (_, i) => { const m = barrelMesh(i); m.castShadow = m.receiveShadow = true; scene.add(m); return m; });
  scene_(false); arena = new Arena(scene);
  smoke = new Smoke(scene, SUN); smoke.mat.uniforms.light.value.setRGB(1.25, 1.18, 1.08); smoke.mat.uniforms.shade.value.setRGB(0.55, 0.58, 0.64);
  plates = new Plates(scene, ground.u, block); decals = new Decals(scene, ground.u, block); flecks = new Flecks(scene, SUN); marks = new Marks(scene); stamps = new Stamps(renderer); walls = new WallScars(renderer, scene, stamps);

  depthRT = new THREE.WebGLRenderTarget(4, 4, {type: THREE.UnsignedByteType}); depthRT.depthTexture = new THREE.DepthTexture(4, 4, THREE.UnsignedIntType); smoke.mat.uniforms.depth.value = depthRT.depthTexture;
  composer = new EffectComposer(renderer, new THREE.WebGLRenderTarget(4, 4, {type: THREE.HalfFloatType, samples: lite ? 2 : 4})); composer.addPass(new RenderPass(scene, camera));
  const bloom = new UnrealBloomPass(new THREE.Vector2(4, 4), 0.10, 0.75, 1.0), full = bloom.setSize.bind(bloom); bloom.setSize = (w, h) => full(w/2, h/2); if (!lite) composer.addPass(bloom);
  grade = new ShaderPass(GRADE); grade.uniforms.exposure.value = EXPOSURE; composer.addPass(grade); addEventListener('resize', size); size();

  if (PAINTS[hash.get('paint')]) paint = hash.get('paint'); if (hash.has('kmh')) $('kmh').value = hash.get('kmh'); lattice = hash.has('lattice'); if (hash.has('bare')) document.body.classList.add('bare');
  ui(names); await pick(names.includes(hash.get('car')) ? hash.get('car') : names[0]);
  // All shaders build side by side, one after the other they take twice as long.
  step(1/60); look(); renderer.setRenderTarget(composer.renderTarget1); const built = renderer.compileAsync(scene, camera); renderer.setRenderTarget(null); await built;
  if (hash.has('still')) return still();
  // One hidden crash of each kind while loading: the first real one then finds its code and its shaders ready.
  walls.warm(lot.blocks); for (const k of scars) k.warm();
  for (const [name, speed] of [['wall', 110], ['car side', 90]]){ simTest(name, speed); restart(); for (let i = 0; i < 30; i++){ step(1/60); look(); if (i % 10 === 9){ draw(i); await new Promise(done => setTimeout(done)); } } }
  simSelect(model); restart(); shake = 0; if (hash.has('moment')) await openMoment(hash.get('moment')); else begin(hash.get('test'), +$('kmh').value);
  $('note').style.display = 'none'; window.demoReady = true; requestAnimationFrame(frame);
  if (!['test', 'moment', 'car', 'kmh'].some(k => hash.has(k))) toStart();
}
/// #still&test=wall&skip=2 stops the picture two seconds after the start of a test.
async function still(){
  $('note').style.display = 'none'; begin(hash.get('test'), +$('kmh').value);
  if (hash.has('yaw') || hash.has('pitch') || hash.has('zoom')) simLook(num('yaw', 0.9), num('pitch', 0.16), num('zoom', 1));
  for (let i = 0; i < num('skip', 0)*60; i++) step(1/60); step(1/60); look(); hold(true);
  for (let n = 0; n < 12; n++){ look(); draw(n); tell(); await new Promise(done => setTimeout(done, 60)); } window.demoReady = true;
}

function ui(names){
  $('kmh').oninput = showSpeed; showSpeed();
  const button = (to, text, act) => { const b = document.createElement('button'); b.textContent = text; b.onclick = () => { if (!busy) act(b); b.blur(); }; $(to).append(b); return b; };
  for (const n of names) button('cars', first(n), () => { if (replay) leave(); pick(n); }).dataset.car = n;
  for (const t of lot.tests) button('tests', first(t), () => { if (replay) leave(); run(t); });
  for (const t of Object.keys(lot.stunts)) button('stunts', first(t), () => { if (replay) leave(); run(t); });
  const dabs = Object.entries(PAINTS).map(([k, c]) => { const b = button('paint', '', () => { paint = k; mine.setPaint(c); mark(); }); b.style.background = '#' + new THREE.Color(c[0], c[1], c[2]).getHexString(); b.title = b.ariaLabel = k; b.dataset.paint = k; return b; }), mark = () => dabs.forEach(b => b.classList.toggle('on', b.dataset.paint === paint)); mark();
  const repeat = () => { if (replay) return play().then(() => hold(false)); if (again) begin(again.name, +$('kmh').value); else begin(null, 0); };
  const slower = () => { slow = !slow; for (const id of ['slow', 'reslow']) $(id).classList.toggle('on', slow); };
  for (const [id, m] of Object.entries(MODES)) button('modes', '', () => { setup.mode = id; mark(); }).dataset.mode = id;
  for (const b of $('modes').children){ const m = MODES[b.dataset.mode]; b.innerHTML = `<b>${m.name}</b><small>${m.text}</small>`; }
  for (const [id, name] of [['split', 'Split screen'], ['shared', 'One screen']]) button('views', name, () => { setup.view = id; mark(); }).dataset.view = id;
  for (const n of names) button('startcars', first(n), () => pick(n).then(mark)).dataset.car = n;
  $('play').onclick = () => { if (busy) return; if (setup.mode === 'free') toFree(); else startGame(setup.mode, setup.view); $('play').blur(); };
  $('resume').onclick = () => pauseGame(false); $('rematch').onclick = () => { if (!busy) startGame(game.mode, game.view); $('rematch').blur(); };
  $('tostart').onclick = () => { if (!busy) toStart(); }; $('home').onclick = () => { if (!busy) toStart(); $('home').blur(); };
  act = {KeyF: () => { if (replay) return; mend(); tape.repaired(); }, KeyR: () => { if (replay) leave(); begin(null, 0); }, KeyT: slower, KeyC: () => simBehind(), KeyH: () => document.body.classList.toggle('bare'), KeyP: () => hold(!paused), KeyM: () => menu(!document.body.classList.contains('menu')), Enter: repeat, Escape: () => menu(false),
    KeyL: () => { lattice = !lattice; $('lattice').classList.toggle('on', lattice); mine.showLattice(lattice); other.showLattice(lattice); step(0); }};
  $('lattice').classList.toggle('on', lattice);
  for (const [id, k] of [['repair', 'KeyF'], ['reset', 'KeyR'], ['slow', 'KeyT'], ['lattice', 'KeyL'], ['pause', 'KeyP'], ['open', 'KeyM'], ['shut', 'Escape'], ['again', 'Enter'], ['rerun', 'Enter'], ['reslow', 'KeyT']]) $(id).onclick = () => { if (!busy) act[k](); $(id).blur(); };
  for (const [id, f] of [['in', 1/1.35], ['out', 1.35]]) $(id).onclick = () => { controls.zoom *= f; $(id).blur(); };
  $('save').onclick = () => { save(); $('save').blur(); }; $('full').onclick = () => { fullScreen(); $('full').blur(); }; $('leave').onclick = leave;
  for (const n of ['fullscreenchange', 'webkitfullscreenchange']) document.addEventListener(n, () => $('full').querySelector('use').setAttribute('href', whole() ? '#i-small' : '#i-full'));
  if (matchMedia('(display-mode: fullscreen), (display-mode: standalone)').matches && !whole()) $('full').hidden = true;
  controls = new Controls($('c'), code => {
    if (busy || !$('start').hidden) return;
    if (game){
      if (code === 'Escape' || code === 'KeyM' || code === 'KeyP') pauseGame(!paused);
      else if (code === 'KeyF') simAsk(0); else if (code === 'Period') simAsk(1);
      return;
    }
    act[code]?.(); const n = /^Digit([1-9])$/.exec(code); if (n && !replay) run(lot.tests[n[1] - 1]);
  }, () => { document.body.classList.remove('padded'); if (!document.body.classList.contains('fingers')){ document.body.classList.add('fingers'); } });
  $('c').addEventListener('pointerdown', () => { if (document.body.classList.contains('fingers')) menu(false); });
  addEventListener('pointerdown', () => document.body.classList.remove('padded'));
  document.body.classList.toggle('fingers', fingers); menu(!fingers && innerWidth > 760);
}
window.demo = {startGame, toStart, get game(){ return game; }, get mine(){ return mine; }, get other(){ return other; }, get state(){ return state; }, get tape(){ return tape; }, get replay(){ return replay; }, scene, renderer, camera, run, begin, save, menu};
boot().catch(fail);
