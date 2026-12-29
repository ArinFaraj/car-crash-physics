import * as THREE from 'three';
import {EffectComposer} from 'three/addons/postprocessing/EffectComposer.js';
import {RenderPass} from 'three/addons/postprocessing/RenderPass.js';
import {UnrealBloomPass} from 'three/addons/postprocessing/UnrealBloomPass.js';
import {ShaderPass} from 'three/addons/postprocessing/ShaderPass.js';
import {loadCar, CarView, foldPicture, toView} from './car.js';
import {loadSky, makeGround, concrete, boxGeo, Smoke, Marks} from './world.js';
import {Plates, Decals, Flecks} from './effects.js';
import {Stamps, CarScars, WallScars} from './scars.js';

const $ = id => document.getElementById(id), V = THREE.Vector3;
const hash = new URLSearchParams(location.hash.slice(1)), num = (k, d) => hash.has(k) ? +hash.get(k) : d;
const fail = e => { $('note').style.display = 'grid'; $('note').textContent = 'It broke: ' + (e.message || e); window.demoError = String(e.stack || e); };
addEventListener('error', e => fail(e.error || e.message)); addEventListener('unhandledrejection', e => fail(e.reason));

// red, green, blue, metal, roughness
const PAINTS = {red: [0.46, 0.012, 0.008, 0.25, 0.34], blue: [0.012, 0.075, 0.30, 0.55, 0.33], silver: [0.50, 0.50, 0.52, 0.85, 0.34], white: [0.62, 0.61, 0.59, 0, 0.4], black: [0.007, 0.007, 0.009, 0.3, 0.36], green: [0.018, 0.085, 0.045, 0.5, 0.34], orange: [0.72, 0.17, 0.012, 0.2, 0.36]};
// How much push (kg m/s) one piece of each kind takes.
const COST = {plates: 80, glass: 130, sparks: 60, debris: 3600, bits: 13000, oil: 9000, dust: 300};
const SUN = 2.6, SKY = 0.95, EXPOSURE = 0.74, SKY_TURN = 2.2;

const renderer = new THREE.WebGLRenderer({canvas: $('c'), antialias: false, powerPreference: 'high-performance'});
renderer.shadowMap.enabled = true; renderer.shadowMap.type = THREE.PCFShadowMap; renderer.toneMapping = THREE.NoToneMapping;
const scene = new THREE.Scene(), camera = new THREE.PerspectiveCamera(42, 1, 0.08, 1500);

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
      c = mix(vec3(l), c, 0.97);
      c *= mix(vec3(0.99, 0.985, 1.05), vec3(1.055, 0.995, 0.935), smoothstep(0.03, 0.5, l));
      vec2 q = (vUv - 0.5)*vec2(mix(1.0, aspect, 0.4), 1.0);
      c *= 1.0 - 0.60*smoothstep(0.26, 0.92, length(q));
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
  const want = fast ? 9.5 : 18.5, floor = fast ? 0.8 : 0.6;
  if (mean > want && sharp > floor){ sharp = Math.max(floor, sharp*Math.max(0.85, Math.sqrt(want*0.9/mean))); size(); }
}
function size(){
  const w = innerWidth, h = innerHeight; let r = Math.min(num('scale', devicePixelRatio), 2);
  sharp = Math.max(sharp, 0.6/Math.max(r, 1)); r *= sharp; renderer.setPixelRatio(r); renderer.setSize(w, h, false); composer.setPixelRatio(r); composer.setSize(w, h); depthRT.setSize(Math.round(w*r), Math.round(h*r)); smoke.mat.uniforms.res.value.set(w*r, h*r);
  camera.aspect = w/h; camera.updateProjectionMatrix(); grade.uniforms.aspect.value = w/h;
}

const keys = {}, orbit = {yaw: num('yaw', 0.7), pitch: num('pitch', 0.16), dist: num('dist', 6.4), on: true};
let state, mine, other, sun, ground, folds, stamps, smoke, plates, decals, flecks, marks, walls, lot, scars = [];
let model = '', paint = 'red', owed = {}, slow = false, lattice = false, last = 0, shake = 0, stick = 0, hardest = 0, aimSet = false, busy = false;
const aim = new V(), cars = {}, velocity = new V(), before = new V();

function input(dt){
  const gas = keys.KeyW || keys.ArrowUp ? 1 : 0, brk = keys.KeyS || keys.ArrowDown ? 1 : 0, hb = !!keys.Space;
  for (const p of navigator.getGamepads ? navigator.getGamepads() : []){
    if (!p) continue;
    const q = JSON.parse(simPad(p.axes[0] || 0, -(p.axes[1] || 0), p.buttons[6]?.value || 0, p.buttons[7]?.value || 0));
    if (q.stick || q.gas || q.brake) return {stick: q.stick, y: q.stickY, gas: q.gas, brk: q.brake, hb: hb || p.buttons[5]?.value > 0.5};
  }
  const to = (keys.KeyD || keys.ArrowRight ? 1 : 0) - (keys.KeyA || keys.ArrowLeft ? 1 : 0);
  stick += (to - stick)*Math.min(1, dt*12);
  return {stick, y: 0, gas, brk, hb};
}

function restart(){
  was.ok = false; mine.reset(); other.reset(); smoke.clear(); plates.clear(); decals.clear(); flecks.clear(); marks.clear(); for (const s of scars) s.clear(); walls.clear();
  owed = {}; aimSet = false; hardest = 0; stick = 0; before.set(NaN, 0, 0);
}
function test(name){ simTest(name, +$('kmh').value); restart(); }

async function pick(name){
  busy = true; model = name; simSelect(name);
  const cage = JSON.parse(simCage(0)), spec = JSON.parse(simSpec(0)); if (!cars[name]) cars[name] = loadCar(`cars/${name}.glb`, cage, spec);
  const loaded = await cars[name]; if (model !== name) return;
  for (const c of [mine, other]) c?.dispose(); for (const s of scars) s.dispose();
  simSelect(name); mine = new CarView(0, loaded, JSON.parse(simCage(0)), folds, PAINTS[paint]); other = new CarView(1, loaded, JSON.parse(simCage(1)), folds, PAINTS[paint === 'silver' ? 'white' : 'silver']);
  scene.add(mine.root, other.root); scars = [new CarScars(renderer, mine, stamps), new CarScars(renderer, other, stamps)];
  breakable(mine, () => velocity.clone()); breakable(other, () => new V()); for (const c of [mine, other]) c.showLattice(lattice);
  for (const b of $('cars').children) b.classList.toggle('on', b.dataset.car === name); restart(); busy = false;
}

function step(dt){
  const i = input(dt); simCam((keys.KeyE ? 1 : 0) - (keys.KeyQ ? 1 : 0), 1, false);
  state = JSON.parse(simStep(i.stick, i.y, i.gas, i.brk, i.hb, dt, true));
  mine.update(state, dt); other.update(state.other, dt); mine.lamps(true, state.brake > 0.05); other.lamps(false, false);
  const p = new V(...toView(state.x, state.y, state.z)); velocity.copy(p).sub(before).divideScalar(Math.max(dt, 1e-4)); before.copy(p); if (!(velocity.length() < 90)) velocity.set(0, 0, 0);
  effects(dt); smoke.update(dt, camera.position); plates.update(dt); decals.update(dt); flecks.update(dt);
}

const ball = s => new V(Math.random() - 0.5, Math.random() - 0.5, Math.random() - 0.5).normalize().multiplyScalar(s), r = () => Math.random() - 0.5;
const due = (k, x) => { owed[k] = (owed[k] || 0) + x; const n = Math.floor(owed[k]); owed[k] -= n; return n; };

function effects(dt){
  const w = state.wreck, fast = velocity.length(); hardest = Math.max(hardest, w.hitSpeed);
  state.wheels.forEach((q, i) => {
    const hub = new V(...toView(...q.hub)).applyMatrix4(mine.root.matrix); hub.y = 0.02;
    const slip = q.contact && !q.gone && q.x > 0.6 ? Math.min(1, Math.max(Math.abs(q.slip)*1.6, Math.abs(q.slipLat)*2.2)) : 0;
    marks.add(i, hub, slip > 0.22 && fast > 0.8 ? Math.min(0.62, slip*0.75) : 0);
    if (slip > 0.35 && Math.random() < dt*30*slip*Math.min(1, fast/4)) smoke.add(hub.clone().add(new V(r()*0.3, 0.1, r()*0.3)), velocity.clone().multiplyScalar(0.22).add(new V(r(), 0.5, r())), 0.20, 0.9, 1.0 + Math.random()*1.2, 0.24*slip);
  });
  const hit = new V(...toView(...w.hitPoint));
  if (w.impulse > 250) crash(hit, velocity, w.impulse, onStone(hit));
  else if (w.impulse > 40 && fast > 4) flecks.sparks(hit, velocity, due('sparks', Math.min(5, w.impulse/40)), 3);
  if (w.impulse > 20){
    const e = mine.root.matrix.elements, close = lot.solids.filter(s => { const at = toView(...s.at); return Math.hypot(at[0] - e[12], at[2] - e[14]) < (s.radius || Math.hypot(s.half[0], s.half[1])) + 4; });
    walls.mark(scars[0].meet(p => { for (const s of close){ const f = walls.face(s, p); if (f) return f; } return null; }, dt), dt, mine.paint);
  } else scars[0].last = null;
  const o = state.other.wreck;
  if (o.impulse > 20){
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

const onStone = p => lot.solids.some(s => { const at = toView(...s.at); return !s.radius && s.mesh.visible && Math.hypot(p.x - at[0], p.z - at[2]) < Math.hypot(s.half[0], s.half[1]) + 0.8; });
function block(p, v, pad = 0.03){
  for (const s of lot.solids){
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
  car.onShatter = pane => {
    const v = speed(), mid = pane.points[pane.points.length >> 1]; flecks.pane(pane.points, pane.normal, v, pane.area);
    decals.drop('smash', mid, v.clone().multiplyScalar(0.3).addScaledVector(pane.normal, 0.8 + Math.random())); if (pane.area > 0.5) decals.drop('glass', mid, v.multiplyScalar(0.45).addScaledVector(pane.normal, 1.2));
  };
  car.onLens = (lamp, p) => { const v = speed(); flecks.lens(p, v, lamp > 2 ? [0.9, 0.05, 0.05] : [0.85, 0.87, 0.9]); if (lamp < 3) decals.drop('glass', p, v.multiplyScalar(0.4)); };
}

const gapTo = [];
function readWalls(){
  gapTo.length = 0;
  for (const s of lot.solids) if (s.mesh.visible) gapTo.push({inv: s.mesh.matrixWorld.clone().invert(), half: s.radius ? new V(s.radius, s.height/2, s.radius) : new V(s.half[0], s.half[2], s.half[1]), thin: !!s.radius});
  if (other.root.visible) gapTo.push({inv: other.root.matrix.clone().invert(), half: new V(1, 0.75, 2.75), thin: false});
}
// How far a line from a to b gets before it comes within pad of a wall, 0 to 1.
function clear(a, b, pad){
  let far = 1;
  for (const w of gapTo){
    const p = a.clone().applyMatrix4(w.inv), q = b.clone().applyMatrix4(w.inv); let lo = 0, hi = 1;
    if (w.thin){ if (Math.hypot(q.x, q.z) < w.half.x + pad) far = Math.min(far, 0.9); continue; }
    for (const k of ['x', 'y', 'z']){
      const h = w.half[k] + pad, d = q[k] - p[k];
      if (Math.abs(d) < 1e-6){ if (Math.abs(p[k]) > h) hi = -1; continue; }
      const u = (-h - p[k])/d, v = (h - p[k])/d; lo = Math.max(lo, Math.min(u, v)); hi = Math.min(hi, Math.max(u, v));
    }
    if (lo < hi && lo > 0) far = Math.min(far, lo);
  }
  return far;
}
let sidestep = 0, reach = 1;
function look(dt){
  const c = state.cam, centre = new V(0, 0.02, 0).applyMatrix4(mine.root.matrix);
  readWalls();
  if (orbit.on){
    const first = !aimSet; if (first){ aim.copy(centre); aimSet = true; } else aim.lerp(centre, 1 - Math.exp(-14*dt));
    const f = new V(0, 0, -1).transformDirection(mine.root.matrix), heading = Math.atan2(f.x, f.z), k = Math.cos(orbit.pitch);
    const eye = turn => { const a = orbit.yaw + heading + turn; return new V(aim.x + Math.sin(a)*k*orbit.dist, Math.max(0.16, aim.y + Math.sin(orbit.pitch)*orbit.dist), aim.z + Math.cos(a)*k*orbit.dist); };
    let want = 0, best = 0;
    for (let i = 0; i <= 50 && best < 1; i++) for (const side of [1, -1]){ const t = side*i*Math.PI/50, free = clear(aim, eye(t), 0.5); if (free > best){ best = free; want = t; } }
    sidestep = first ? want : sidestep + Math.atan2(Math.sin(want - sidestep), Math.cos(want - sidestep))*(1 - Math.exp(-5*dt));
    camera.position.copy(eye(sidestep)); camera.fov = num('fov', 38);
  } else camera.position.set(...toView(...c.eye));
  camera.up.set(0, 1, 0); const from = orbit.on ? aim : centre, open = clear(from, camera.position, 0.3);
  reach = open < reach ? open : reach + (open - reach)*(1 - Math.exp(-4*dt)); if (reach < 0.999) camera.position.lerpVectors(from, camera.position, reach);
  if (orbit.on) camera.lookAt(aim.x, aim.y - 0.05, aim.z); else { camera.lookAt(new V(...toView(...c.target))); camera.rotateZ(-c.roll); camera.fov = c.fov; }
  if (shake > 0.01){ const t = performance.now()/1000; camera.position.x += Math.sin(t*61)*0.025*shake; camera.position.y += Math.sin(t*77)*0.02*shake; }
  camera.updateProjectionMatrix(); camera.updateMatrixWorld();
  const near = centre.clone().setY(0); sun.target.position.copy(near); sun.position.copy(near).addScaledVector(sun.userData.dir, 40); sun.target.updateMatrixWorld();
  [mine, other].forEach((v, i) => { const e = v.root.matrix.elements; ground.u.spots.value[i].set(0.84, 2.2, 0, 0); ground.u.spotAt.value[i].set(centreOf(v).x, centreOf(v).z, Math.atan2(e[8], e[10]), Math.max(0, e[5])); });
}
const centreOf = c => new V(0, 0, 0).applyMatrix4(c.root.matrix);

const hidden = [], swapped = [], flat = new THREE.MeshBasicMaterial({colorWrite: false}), was = {vp: new THREE.Matrix4(), car: new THREE.Matrix4(), ok: false}; let paused = false;
function draw(now){
  grade.uniforms.time.value = (now/1000) % 7;
  const driving = velocity.length() > 2 && !paused;
  if (smoke.list.length || driving){
    smoke.mesh.visible = false; scene.traverse(o => { if (!o.isMesh || !o.visible) return; if (o.material.transparent){ o.visible = false; hidden.push(o); } else { swapped.push([o, o.material]); o.material = o.customDepthMaterial || (o.isInstancedMesh ? o.material : flat); } });
    const bg = scene.background, sh = renderer.shadowMap.autoUpdate; scene.background = null; renderer.shadowMap.autoUpdate = false;
    renderer.setRenderTarget(depthRT); renderer.clear(); renderer.render(scene, camera); renderer.setRenderTarget(null);
    scene.background = bg; renderer.shadowMap.autoUpdate = sh; for (const o of hidden) o.visible = true; for (const [o, m] of swapped) o.material = m; hidden.length = swapped.length = 0; smoke.mesh.visible = true;
    smoke.mat.uniforms.near.value = camera.near; smoke.mat.uniforms.far.value = camera.far;
  }
  const g = grade.uniforms, vp = new THREE.Matrix4().multiplyMatrices(camera.projectionMatrix, camera.matrixWorldInverse);
  g.tDepth.value = depthRT.depthTexture; g.back.value.copy(vp).invert(); g.carInv.value.copy(mine.root.matrix).invert(); g.prev.value.copy(was.vp); g.carWas.value.copy(was.car);
  g.blur.value = driving && was.ok ? 0.5 : 0; g.rush.value = orbit.on ? 0 : state.cam.vignette;
  composer.render();
  was.vp.copy(vp); was.car.copy(mine.root.matrix); was.ok = !paused;
}
function tell(){
  const w = state.wreck, whole = w.glass.filter(g => g === 'intact').length, off = state.panels.filter(p => p.fallen).length + state.loose.length;
  $('spd').textContent = Math.round(Math.abs(state.speed)*3.6); $('gear').textContent = 'km/h, gear ' + (state.gear < 0 ? 'R' : state.gear);
  const rows = [['Deepest dent', (w.dent*100).toFixed(0) + ' cm'], ['Hardest hit', (hardest*3.6).toFixed(0) + ' km/h'], ['Windows whole', whole + ' of ' + w.glass.length], ['Parts lost', off], ['Engine', w.engine >= 1000 ? 'dead' : Math.round(100 - w.engine/10) + ' %']];
  $('told').innerHTML = rows.map(([a, b]) => `<dt>${a}</dt><dd>${b}</dd>`).join('');
}
function frame(now){
  requestAnimationFrame(frame); if (busy) return;
  if (last) keepPace(now - last);
  const real = last ? Math.min(0.1, (now - last)/1000) : 1/60; last = now;
  step(slow ? real/8 : real); look(real); draw(now); tell();
}

async function boot(){
  if (!window.simIsReady) await new Promise(done => { window.simReady = done; });
  const sky = await loadSky(scene, 'sky/wide_street_01.webp', SKY_TURN); scene.environmentIntensity = SKY*sky.scale;
  sun = new THREE.DirectionalLight(new THREE.Color(1.0, 0.90, 0.76), SUN*Math.PI); sun.userData.dir = sky.dir;
  sun.castShadow = true; sun.shadow.mapSize.set(4096, 4096); sun.shadow.bias = -0.0004; sun.shadow.normalBias = 0.012;
  Object.assign(sun.shadow.camera, {left: -8, right: 8, top: 8, bottom: -8, near: 1, far: 90}); scene.add(sun, sun.target);
  ground = makeGround(sky, SKY_TURN, 'tex/'); scene.add(ground.mesh); folds = foldPicture();

  const names = JSON.parse(simInit()).map(m => m.model); lot = JSON.parse(simLot());
  const cement = concrete('tex/'), steel = new THREE.MeshStandardMaterial({color: 0x8b8d8c, metalness: 0.8, roughness: 0.45});
  for (const s of lot.solids){
    const m = s.radius ? new THREE.Mesh(new THREE.CylinderGeometry(s.radius, s.radius, s.height, 28), steel) : new THREE.Mesh(boxGeo(s.half[0]*2, s.half[2]*2, s.half[1]*2, 3), cement);
    m.position.set(...toView(...s.at)); if (s.yaw) m.rotation.y = s.yaw; m.castShadow = m.receiveShadow = true; m.visible = !hash.has('clear'); scene.add(m); s.mesh = m;
  }
  smoke = new Smoke(scene, sky.dir); smoke.mat.uniforms.light.value.setRGB(1.25, 1.18, 1.08); smoke.mat.uniforms.shade.value.setRGB(0.55, 0.58, 0.64);
  plates = new Plates(scene, ground.u, block); decals = new Decals(scene, ground.u, block); flecks = new Flecks(scene, sky.dir); marks = new Marks(scene); stamps = new Stamps(renderer); walls = new WallScars(renderer, scene, stamps);

  depthRT = new THREE.WebGLRenderTarget(4, 4, {type: THREE.UnsignedByteType}); depthRT.depthTexture = new THREE.DepthTexture(4, 4, THREE.UnsignedIntType); smoke.mat.uniforms.depth.value = depthRT.depthTexture;
  composer = new EffectComposer(renderer, new THREE.WebGLRenderTarget(4, 4, {type: THREE.HalfFloatType, samples: 4})); composer.addPass(new RenderPass(scene, camera));
  const bloom = new UnrealBloomPass(new THREE.Vector2(4, 4), 0.10, 0.75, 1.0), full = bloom.setSize.bind(bloom); bloom.setSize = (w, h) => full(w/2, h/2); composer.addPass(bloom);
  grade = new ShaderPass(GRADE); grade.uniforms.exposure.value = EXPOSURE; composer.addPass(grade); addEventListener('resize', size); size();

  if (PAINTS[hash.get('paint')]) paint = hash.get('paint'); if (hash.has('kmh')) $('kmh').value = hash.get('kmh'); lattice = hash.has('lattice'); orbit.on = !hash.has('chase'); if (hash.has('bare')) document.body.classList.add('bare');
  ui(names); await pick(names.includes(hash.get('car')) ? hash.get('car') : names[0]);
  // All shaders build side by side, one after the other they take twice as long.
  step(1/60); look(1/60); renderer.setRenderTarget(composer.renderTarget1); const built = renderer.compileAsync(scene, camera); renderer.setRenderTarget(null); await built;
  if (hash.has('still')) return still();
  // One hidden crash of each kind while loading: the first real one then finds its code and its shaders ready.
  walls.warm(lot.solids); for (const k of scars) k.warm();
  for (const [name, speed] of [['wall', 110], ['car side', 90]]){ simTest(name, speed); restart(); for (let i = 0; i < 30; i++){ step(1/60); look(1/60); if (i % 10 === 9){ draw(i); await new Promise(done => setTimeout(done)); } } }
  simSelect(model); restart(); shake = 0; if (hash.has('test')) test(hash.get('test'));
  $('note').style.display = 'none'; window.demoReady = true; requestAnimationFrame(frame);
}
/// #still&test=wall&skip=2 stops the picture two seconds after the start of a test.
async function still(){
  $('note').style.display = 'none'; if (hash.has('test')) test(hash.get('test'));
  for (let i = 0; i < num('skip', 0)*60; i++) step(1/60); step(1/60); look(1); paused = true;
  for (let n = 0; n < 12; n++){ look(1); draw(n); tell(); await new Promise(done => setTimeout(done, 60)); } window.demoReady = true;
}

function ui(names){
  const show = $('kmh').oninput = () => { $('kmhv').textContent = $('kmh').value + ' km/h'; }; show();
  const button = (to, text, act) => { const b = document.createElement('button'); b.textContent = text; b.onclick = () => { if (!busy) act(b); b.blur(); }; $(to).append(b); return b; };
  for (const n of names) button('cars', n[0].toUpperCase() + n.slice(1), () => pick(n)).dataset.car = n;
  for (const t of lot.tests) button('tests', t, () => test(t));
  for (const [k, c] of Object.entries(PAINTS)){ const b = button('paint', '', () => { paint = k; mine.setPaint(c); }); b.style.background = '#' + new THREE.Color(c[0], c[1], c[2]).getHexString(); b.title = b.ariaLabel = k; }
  const act = {KeyF: () => { simRepair(); restart(); }, KeyR: () => { simSelect(model); restart(); }, KeyT: () => { slow = !slow; $('slow').classList.toggle('on', slow); }, KeyV: () => { orbit.on = !orbit.on; aimSet = false; }, KeyH: () => document.body.classList.toggle('bare'),
    KeyL: () => { lattice = !lattice; $('lattice').classList.toggle('on', lattice); mine.showLattice(lattice); other.showLattice(lattice); }};
  $('lattice').classList.toggle('on', lattice);
  for (const [id, k] of [['repair', 'KeyF'], ['reset', 'KeyR'], ['slow', 'KeyT'], ['lattice', 'KeyL']]) $(id).onclick = () => { act[k](); $(id).blur(); };
  addEventListener('keydown', e => {
    keys[e.code] = true; if (e.repeat || busy) return; act[e.code]?.();
    const n = /^Digit([1-9])$/.exec(e.code); if (n && lot.tests[n[1] - 1]) test(lot.tests[n[1] - 1]);
    if (/^(Space|Arrow)/.test(e.code)) e.preventDefault();
    if (/^(KeyW|KeyS|ArrowUp|ArrowDown)$/.test(e.code)) orbit.on = false;
  });
  addEventListener('keyup', e => { keys[e.code] = false; }); addEventListener('blur', () => { for (const k in keys) keys[k] = false; });
  let drag = null; const c = $('c');
  c.addEventListener('pointerdown', e => { drag = [e.clientX, e.clientY]; c.setPointerCapture(e.pointerId); if (!orbit.on){ orbit.on = true; aimSet = false; } });
  c.addEventListener('pointermove', e => { if (!drag) return; orbit.yaw -= (e.clientX - drag[0])*0.006; orbit.pitch = Math.max(-0.02, Math.min(1.45, orbit.pitch + (e.clientY - drag[1])*0.006)); drag = [e.clientX, e.clientY]; });
  c.addEventListener('pointerup', () => { drag = null; });
  c.addEventListener('wheel', e => { e.preventDefault(); orbit.dist = Math.max(1.4, Math.min(30, orbit.dist*Math.exp(e.deltaY*0.001))); }, {passive: false});
}
window.demo = {get mine(){ return mine; }, get other(){ return other; }, get state(){ return state; }, scene, renderer, test};
boot().catch(fail);
