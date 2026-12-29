import * as THREE from 'three';
import {toView} from './car.js';

const V = THREE.Vector3, MAX = 900, REACH = 0.22, BAND = 0.045;
export const SCAR_PARS = `
uniform sampler2D scarTex;
vec4 scarAt(){
  vec3 n = abs(vRestN); n = pow(n/max(n.x, max(n.y, n.z)), vec3(8.0)); n /= n.x + n.y + n.z; if (vRestN.y < 0.0) n.y = 0.0;
  vec2 a = vec2((vRest.z + 2.9)/5.8, 0.0), h = vec2((vRest.x + 1.15)/2.3, clamp((vRest.y + 0.75)/2.0, 0.0, 1.0));
  return texture2D(scarTex, vec2(a.x, (vRest.x < 0.0 ? 0.0 : 0.225) + h.y*0.22))*n.x
    + texture2D(scarTex, vec2(a.x, 0.45 + clamp(h.x, 0.0, 1.0)*0.31))*n.y
    + texture2D(scarTex, vec2((vRest.z < 0.0 ? 0.0 : 0.5) + clamp(h.x, 0.0, 1.0)*0.45, 0.765 + h.y*0.22))*n.z;
}`;
const VIEWS = {
  l: p => [(p.z + 2.9)/5.8, (p.y + 0.75)/2.0*0.22, 0, 0.22], r: p => [(p.z + 2.9)/5.8, 0.225 + (p.y + 0.75)/2.0*0.22, 0.225, 0.445],
  t: p => [(p.z + 2.9)/5.8, 0.45 + (p.x + 1.15)/2.3*0.31, 0.45, 0.76],
  f: p => [(p.x + 1.15)/2.3*0.45, 0.765 + (p.y + 0.75)/2.0*0.22, 0.765, 0.985], b: p => [0.5 + (p.x + 1.15)/2.3*0.45, 0.765 + (p.y + 0.75)/2.0*0.22, 0.765, 0.985],
};
const viewOf = n => { const x = Math.abs(n.x), y = n.y, z = Math.abs(n.z); return y > x && y > z ? 't' : x > z ? (n.x < 0 ? 'l' : 'r') : n.z < 0 ? 'f' : 'b'; };

export class Stamps {
  constructor(renderer){
    this.renderer = renderer; this.n = 0; this.cam = new THREE.OrthographicCamera(0, 1, 1, 0, -1, 1); this.scene = new THREE.Scene();
    const g = new THREE.InstancedBufferGeometry(); g.setAttribute('position', new THREE.BufferAttribute(new Float32Array([0, 0, 0, 1, 0, 0, 1, 1, 0, 0, 1, 0]), 3)); g.setIndex([0, 1, 2, 0, 2, 3]);
    this.at = ['ab', 'cd', 'info', 'tint'].map(k => { const a = new THREE.InstancedBufferAttribute(new Float32Array(MAX*4), 4); g.setAttribute(k, a); return a; });
    this.mat = new THREE.ShaderMaterial({depthTest: false, depthWrite: false, transparent: true, side: THREE.DoubleSide, uniforms: {wall: {value: 0}},
      vertexShader: `attribute vec4 ab, cd, info, tint; varying vec2 st; varying vec4 vI, vT;
        void main(){ st = position.xy; vI = info; vT = tint; vec2 p = mix(mix(ab.xy, ab.zw, st.x), mix(cd.zw, cd.xy, st.x), st.y); gl_Position = vec4(p*2.0 - 1.0, 0.0, 1.0); }`,
      fragmentShader: `varying vec2 st; varying vec4 vI, vT; uniform float wall;
        float h1(float p){ return fract(sin(p*127.1 + vI.x*311.7)*43758.5453); }
        float h2(vec2 p){ return fract(sin(dot(p, vec2(127.1, 311.7)) + vI.x*17.3)*43758.5453); }
        float n1(float p){ float i = floor(p), f = fract(p); return mix(h1(i), h1(i + 1.0), f*f*(3.0 - 2.0*f)); }
        float n2(vec2 p){ vec2 i = floor(p), f = fract(p); f = f*f*(3.0 - 2.0*f); return mix(mix(h2(i), h2(i + vec2(1, 0)), f.x), mix(h2(i + vec2(0, 1)), h2(i + 1.0), f.x), f.y); }
        void main(){
          float s = vI.y, len = fract(vI.w)*10.0, wid = floor(vI.w)/1000.0, t = st.y*2.0 - 1.0, x = st.x*len, y = st.y*wid;
          float bare, dull;
          if (vI.z < 0.5){
            float ends = smoothstep(0.0, 0.18, st.x)*smoothstep(1.0, 0.82, st.x), side = 1.0 - t*t;
            float fine = n1(y*420.0)*0.62 + n1(y*170.0 + 9.0)*0.38, skip = n2(vec2(x*14.0, y*230.0));
            bare = smoothstep(1.02 - 0.50*s, 1.10 - 0.42*s, fine + 0.22*skip)*side*ends;
            dull = smoothstep(0.05, 0.9, side*(0.45 + 0.75*n1(y*60.0 + 3.0))*(0.55 + 0.6*n2(vec2(x*7.0, y*40.0))))*ends*s;
          } else {
            vec2 q = vec2(st.x*2.0 - 1.0, t); float r = 1.0 - length(q)*(0.75 + 0.5*n2(vec2(atan(q.y, q.x)*2.0 + 9.0, 1.0)));
            float grit = n2(vec2(x, y)*95.0)*0.5 + n2(vec2(x, y)*230.0)*0.3 + n2(vec2(x, y)*38.0)*0.2;
            bare = smoothstep(0.60, 0.68, grit + 0.26*s*min(r*1.6, 1.0) - 0.10)*smoothstep(0.0, 0.25, r); dull = smoothstep(0.0, 0.7, r)*(0.35 + 0.65*grit)*s;
          }
          if (wall < 0.5){ gl_FragColor = vec4(bare, dull*0.85, bare*s, 1.0); return; }
          float a = vI.z < 0.5 ? max(bare*0.85, dull*0.42)*vT.a : max(bare*0.9, dull*0.30)*vT.a;
          gl_FragColor = vec4(vT.rgb*a, a);
        }`});
    this.mesh = new THREE.Mesh(g, this.mat); this.mesh.frustumCulled = false; this.scene.add(this.mesh); this.g = g;
  }
  add(a, b, c, d, seed, strength, blot, len, wid, tint = [0, 0, 0, 1]){
    if (this.n >= MAX) return; const i = this.n++;
    this.at[0].setXYZW(i, a[0], a[1], b[0], b[1]); this.at[1].setXYZW(i, c[0], c[1], d[0], d[1]);
    this.at[2].setXYZW(i, seed, strength, blot, Math.round(wid*1000) + Math.min(0.99, len/10)); this.at[3].setXYZW(i, ...tint);
  }
  draw(target, wall){
    if (!this.n) return; const r = this.renderer, was = r.autoClear;
    for (const a of this.at) a.needsUpdate = true; this.g.instanceCount = this.n; this.n = 0;
    const m = this.mat; m.uniforms.wall.value = wall ? 1 : 0; m.blending = THREE.CustomBlending; m.blendSrc = THREE.OneFactor; m.blendDst = wall ? THREE.OneMinusSrcAlphaFactor : THREE.OneFactor; m.blendEquation = wall ? THREE.AddEquation : THREE.MaxEquation;
    r.autoClear = false; r.setRenderTarget(target); r.render(this.scene, this.cam); r.setRenderTarget(null); r.autoClear = was;
  }
}
const wipe = (r, t) => { const c = r.getClearColor(new THREE.Color()), a = r.getClearAlpha(); r.setRenderTarget(t); r.setClearColor(0, 0); r.clear(); r.setRenderTarget(null); r.setClearColor(c, a); };
const sheet = (r, w, h) => { const t = new THREE.WebGLRenderTarget(w, h, {depthBuffer: false, generateMipmaps: true, minFilter: THREE.LinearMipmapLinearFilter, magFilter: THREE.LinearFilter, anisotropy: 8}); wipe(r, t); return t; };

export class CarScars {
  constructor(renderer, car, stamps){
    this.r = renderer; this.car = car; this.stamps = stamps; this.map = sheet(renderer, 2048, 2048); car.u.scarTex.value = this.map.texture;
    this.points = car.model.skin; this.last = null; this.now = new Float32Array(this.points.length*3); this.old = new Float32Array(this.points.length*3); this.hits = new Uint8Array(this.points.length);
  }
  clear(){ wipe(this.r, this.map); this.last = null; this.hits.fill(0); }
  dispose(){ this.map.dispose(); }
  warm(){ for (let i = 0; i < 40; i++) this.meet(() => null, 1/60); this.last = null; this.stamps.add([0, 0], [0.01, 0], [0.01, 0.01], [0, 0.01], 0, 1, 0, 0.1, 0.1); this.stamps.draw(this.map, false); }
  meet(faces, dt, near){
    const M = this.car.root.matrix, inv = M.clone().invert(), p = new V(), n = new V(), out = []; [this.now, this.old] = [this.old, this.now];
    const e = M.elements, at = this.at ||= [0, 0, 0];
    this.points.forEach((q, i) => {
      this.car.place(q.bind, this.car.nodes, at); const [x, y, z] = at;
      p.set(e[0]*x + e[4]*y + e[8]*z + e[12], e[1]*x + e[5]*y + e[9]*z + e[13], e[2]*x + e[6]*y + e[10]*z + e[14]); this.now[i*3] = p.x; this.now[i*3 + 1] = p.y; this.now[i*3 + 2] = p.z;
      if (near && p.distanceTo(near) > 0.6) return;
      const f = faces(p, n.copy(q.normal).transformDirection(M)); if (!f) return;
      const v = this.last ? new V(p.x - this.old[i*3], p.y - this.old[i*3 + 1], p.z - this.old[i*3 + 2]).divideScalar(dt) : new V(); if (v.length() > 90) v.set(0, 0, 0);
      const push = -v.dot(f.n); v.addScaledVector(f.n, push); out.push({i, q, p: p.clone(), f, v, slide: v.length(), push});
    });
    this.last = true; const least = new Map(); for (const c of out) if (c.f.s) least.set(c.f.s, Math.min(least.get(c.f.s) ?? 9, c.f.gap));
    const met = out.filter(c => !c.f.s || c.f.gap < Math.max(least.get(c.f.s), 0) + BAND);
    for (const c of met){
      const {q, i} = c, r = Math.random, view = VIEWS[viewOf(q.normal)], slip = c.slide > 0.8;
      if (!slip && (this.hits[i] > 5 || c.push < 1.5)) continue; if (slip && r() > 0.55) continue; this.hits[i] = Math.min(250, this.hits[i] + 1);
      const d = slip ? c.v.clone().transformDirection(inv) : new V(r() - 0.5, r() - 0.5, r() - 0.5); d.addScaledVector(q.normal, -d.dot(q.normal)).normalize();
      const w = new V().crossVectors(q.normal, d).normalize(), blot = !slip, L = blot ? 0.05 + 0.16*r()*r() : Math.min(0.55, 0.10 + c.slide*0.035)*(0.5 + r()), W = blot ? L*(0.4 + 0.5*r()) : 0.008 + 0.035*r()*r();
      const o = q.rest.clone().addScaledVector(w, (r() - 0.5)*0.10).addScaledVector(d, (r() - 0.5)*0.14), at = (a, b) => view(o.clone().addScaledVector(d, a*L/2).addScaledVector(w, b*W/2)), k = [at(-1, -1), at(1, -1), at(1, 1), at(-1, 1)];
      if (k.some(e => e[1] < e[2] || e[1] > e[3] || e[0] < 0 || e[0] > 1)) continue;
      this.stamps.add(...k, r(), (blot ? 0.35 + 0.5*r() : 0.35 + 0.65*r()*Math.min(1, 0.4 + c.slide/12)), blot ? 1 : 0, L, W);
    }
    this.stamps.draw(this.map, false); return met;
  }
}

const WIDE = 10, TALL = 1.7;
export class WallScars {
  constructor(renderer, scene, stamps){ this.r = renderer; this.scene = scene; this.stamps = stamps; this.sheets = []; }
  clear(){ for (const s of this.sheets){ this.scene.remove(s.mesh); s.map.dispose(); s.mesh.geometry.dispose(); s.mesh.material.dispose(); } this.sheets.length = 0; }
  face(s, p){
    const at = s.where ||= toView(...s.at), dx = p.x - at[0], dz = p.z - at[2];
    if (s.radius){ const l = Math.hypot(dx, dz) || 1; return l - s.radius < REACH ? {gap: l - s.radius, s, side: 4, n: new V(dx/l, 0, dz/l), along: Math.atan2(dx, dz)*s.radius} : null; }
    if (p.y > at[1] + s.half[2] + 0.02) return null;
    const c = Math.cos(s.yaw || 0), n = Math.sin(s.yaw || 0), x = c*dx - n*dz, z = n*dx + c*dz, ex = s.half[0] - Math.abs(x), ez = s.half[1] - Math.abs(z);
    if (ex < -REACH || ez < -REACH) return null; const onX = ex < ez, g = onX ? Math.sign(x) : Math.sign(z), lx = onX ? g : 0, lz = onX ? 0 : g;
    if (Math.min(ex, ez) > 0.3) return null;
    return {gap: -Math.min(ex, ez), s, side: onX ? (g > 0 ? 0 : 1) : (g > 0 ? 2 : 3), n: new V(c*lx + n*lz, 0, -n*lx + c*lz), along: onX ? z : x};
  }
  sheetFor(f){
    let k = this.sheets.find(q => q.s === f.s && q.side === f.side && Math.abs(f.along - q.mid) < q.wide/2 - 0.2); if (k) return k; if (this.sheets.length > 7) return null;
    const s = f.s, half = s.radius ? Math.PI*s.radius : f.side < 2 ? s.half[1] : s.half[0], wide = Math.min(WIDE, half*2), mid = s.radius ? 0 : Math.max(-half + wide/2, Math.min(half - wide/2, f.along)), map = sheet(this.r, s.radius ? 512 : 2048, 384);
    const m = new THREE.MeshStandardMaterial({map: map.texture, transparent: true, depthWrite: false, roughness: 0.85, metalness: 0, polygonOffset: true, polygonOffsetFactor: -3, polygonOffsetUnits: -3});
    m.blending = THREE.CustomBlending; m.blendSrc = THREE.OneFactor; m.blendDst = THREE.OneMinusSrcAlphaFactor;
    const g = s.radius ? new THREE.CylinderGeometry(s.radius + 0.003, s.radius + 0.003, TALL, 28, 1, true, -Math.PI) : new THREE.PlaneGeometry(wide, Math.min(TALL, s.half[2]*2)), mesh = new THREE.Mesh(g, m), at = toView(...s.at);
    const tall = s.radius ? TALL : Math.min(TALL, s.half[2]*2), base = s.radius ? 0 : at[1] - s.half[2];
    if (s.radius) mesh.position.set(at[0], TALL/2, at[2]);
    else {
      const onX = f.side < 2, g2 = f.side % 2 ? -1 : 1, c = Math.cos(s.yaw || 0), n = Math.sin(s.yaw || 0), lx = onX ? g2*(s.half[0] + 0.003) : mid, lz = onX ? mid : g2*(s.half[1] + 0.003);
      mesh.position.set(at[0] + c*lx + n*lz, base + tall/2, at[2] - n*lx + c*lz); mesh.rotation.y = Math.atan2(f.n.x, f.n.z);
    }
    mesh.receiveShadow = true; mesh.renderOrder = 1; mesh.visible = s.mesh.visible; this.scene.add(mesh);
    k = {s, side: f.side, mid, wide, tall, base, map, mesh, flip: f.side === 0 || f.side === 3 ? -1 : 1}; this.sheets.push(k); return k;
  }
  warm(solids){ for (const s of [solids.find(s => !s.radius), solids.find(s => s.radius)]){ const k = this.sheetFor({s, side: s.radius ? 4 : 2, n: new V(0, 0, 1), along: 0}); k.mesh.frustumCulled = false; this.stamps.add([0, 0], [0.01, 0], [0.01, 0.01], [0, 0.01], 0, 1, 0, 0.1, 0.1); this.stamps.draw(k.map, true); } }
  mark(contacts, dt, paint){
    const by = new Map(), r = Math.random;
    for (const c of contacts){
      const k = this.sheetFor(c.f); if (!k) continue; const slip = c.slide > 0.8; if (!slip && c.push < 1.5) continue;
      if (!by.has(k)) by.set(k, []); by.get(k).push([c, slip]);
    }
    for (const [k, list] of by){
      for (const [c, slip] of list){
        for (let more = slip ? 1 : 1 + Math.min(3, Math.floor(c.push/7)); more > 0; more--){ const seed = (c.i*0.618) % 1, T = new V(0, 1, 0).cross(c.f.n), va = c.v.dot(T), vy = c.v.y, l = Math.hypot(va, vy) || 1;
        const u = k.s.radius ? c.f.along : (c.f.along - k.mid)*k.flip, y = c.p.y - k.base, map = (a, b) => [a/k.wide + 0.5, b/k.tall];
        let dx, dy, L, W, blot = 0; if (slip){ dx = va/l; dy = vy/l; L = c.slide*dt*1.5 + 0.05; W = 0.015 + 0.06*seed*seed; } else { const a = r()*6.3; dx = Math.cos(a); dy = Math.sin(a); L = 0.10 + Math.min(0.42, 0.012*c.push + 0.10)*r(); W = L*(0.35 + 0.5*r()); blot = 1; }
        const cx = u - (slip ? dx*L*0.35 : (r() - 0.5)*0.26), cy = y - (slip ? dy*L*0.35 : (r() - 0.5)*0.22), at = (a, b) => map(cx + dx*a*L/2 - dy*b*W/2, cy + dy*a*L/2 + dx*b*W/2);
        const kind = (c.i*0.377) % 1, dark = kind < 0.38, chip = blot ? r() < 0.5 : kind > 0.86, tint = chip ? [0.62, 0.60, 0.55, 0.85] : dark ? [0.018, 0.017, 0.017, blot ? 0.55 : 0.75] : [...paint, blot ? 0.6 : 0.9];
        this.stamps.add(at(-1, -1), at(1, -1), at(1, 1), at(-1, 1), slip ? seed : r(), 0.45 + 0.5*(slip ? seed : r()), blot, L, W, tint); }
      }
      this.stamps.draw(k.map, true);
    }
  }
}
