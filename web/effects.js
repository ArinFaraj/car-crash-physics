import * as THREE from 'three';

const V = THREE.Vector3, rnd = (a, b) => a + (b - a)*Math.random(), half = () => Math.random() - 0.5;
const ball = s => new V(half(), half(), half()).normalize().multiplyScalar(s);
const UP = new V(0, 1, 0);

/// Where a car stands on the ground it keeps the sky light away.
export const OCC_PARS = 'uniform vec4 spots[2], spotAt[2];';
export const OCC = p => `
  float occ = 1.0;
  for (int i = 0; i < 2; i++){
    vec2 d = ${p}.xz - spotAt[i].xy; float c = cos(spotAt[i].z), n = sin(spotAt[i].z);
    d = vec2(c*d.x - n*d.y, n*d.x + c*d.y);
    vec2 q = abs(d) - spots[i].xy; float o = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0);
    occ *= mix(1.0, 1.0 - 0.93*exp(-pow(max(o + 0.42, 0.0)*1.9, 1.4)), spotAt[i].w);
  }
  reflectedLight.indirectDiffuse *= occ*vec3(1.13, 1.03, 0.88); reflectedLight.indirectSpecular *= occ;`;

function grounded(m, u){
  m.onBeforeCompile = s => {
    s.uniforms.spots = u.spots; s.uniforms.spotAt = u.spotAt;
    s.vertexShader = s.vertexShader.replace('#include <common>', '#include <common>\nvarying vec3 vW;').replace('#include <begin_vertex>', '#include <begin_vertex>\nvW = (modelMatrix*instanceMatrix*vec4(position, 1.0)).xyz;');
    s.fragmentShader = s.fragmentShader.replace('#include <common>', '#include <common>\nvarying vec3 vW; ' + OCC_PARS).replace('#include <aomap_fragment>', OCC('vW'));
  };
  m.customProgramCacheKey = () => 'grounded';
  return m;
}

function picture(w, h, draw){
  const c = document.createElement('canvas'); c.width = w; c.height = h; draw(c.getContext('2d'), w, h);
  const t = new THREE.CanvasTexture(c); t.anisotropy = 8; t.colorSpace = THREE.SRGBColorSpace; return t;
}
const chip = (g, x, y, r, n, flat = 0.7) => { const turn = rnd(0, 6.28); g.beginPath(); for (let i = 0; i < n; i++){ const a = turn + (i + rnd(-0.3, 0.3))/n*6.28, d = r*rnd(0.55, 1); g.lineTo(x + Math.cos(a)*d, y + Math.sin(a)*d*flat); } g.closePath(); };
const spread = (w, k = 1) => { const a = rnd(0, 6.28), d = w*0.46*Math.pow(Math.random(), 0.75)*k; return [w/2 + Math.cos(a)*d, w/2 + Math.sin(a)*d]; };

const SCATTER = {
  glass: w => picture(w, w, g => { for (let i = 0; i < 620; i++){ const [x, y] = spread(w), b = Math.random(); g.fillStyle = b > 0.8 ? 'rgba(240,252,250,.95)' : `rgba(${120 + b*70},${150 + b*70},${148 + b*70},.62)`; chip(g, x, y, rnd(0.8, 4.2), 4); g.fill(); } }),
  smash: w => picture(w, w, g => { for (let i = 0; i < 2100; i++){ const [x, y] = spread(w, Math.random() < 0.6 ? 0.55 : 1), b = Math.random(); g.fillStyle = b > 0.86 ? 'rgba(245,255,252,.95)' : `rgba(${110 + b*80},${140 + b*80},${136 + b*80},.6)`; chip(g, x, y, rnd(0.7, 3.4), 4); g.fill(); } }),
  debris: w => picture(w, w, g => { for (let i = 0; i < 150; i++){ const [x, y] = spread(w), b = rnd(14, 60); g.fillStyle = `rgb(${b},${b},${b*1.03})`; chip(g, x, y, Math.random() < 0.12 ? rnd(6, 13) : rnd(1, 5), 5); g.fill(); g.strokeStyle = 'rgba(190,190,190,.25)'; g.stroke(); } }),
  oil: w => picture(w, w, g => { for (let i = 0; i < 46; i++){ const [x, y] = spread(w, i < 26 ? 0.5 : 0.95), r = i < 26 ? rnd(w*0.05, w*0.15) : rnd(2, 9), f = g.createRadialGradient(x, y, r*0.6, x, y, r); f.addColorStop(0, 'rgba(12,10,8,.8)'); f.addColorStop(1, 'rgba(12,10,8,0)'); g.fillStyle = f; g.beginPath(); g.arc(x, y, r, 0, 7); g.fill(); } }),
};

// Red and green hold which way a facet looks, blue how bright its edge is.
function shardSheet(corners){
  const t = picture(256, 256, g => {
    for (let k = 0; k < 4; k++){
      g.save(); g.translate(k % 2*128 + 64, (k >> 1)*128 + 64);
      const p = Array.from({length: corners + k % 2}, (_, i) => { const a = (i + rnd(-0.25, 0.25))/(corners + k % 2)*6.28; return [Math.cos(a)*rnd(40, 58), Math.sin(a)*rnd(40, 58)]; }), at = [rnd(-14, 14), rnd(-14, 14)];
      p.forEach((a, i) => { const b = p[(i + 1) % p.length], m = Math.atan2(a[1] + b[1], a[0] + b[0]); g.fillStyle = `rgb(${128 + 80*Math.cos(m)},${128 + 80*Math.sin(m)},${rnd(30, 120)})`; g.beginPath(); g.moveTo(...at); g.lineTo(...a); g.lineTo(...b); g.closePath(); g.fill(); g.strokeStyle = 'rgb(128,128,235)'; g.lineWidth = 3; g.beginPath(); g.moveTo(...a); g.lineTo(...b); g.stroke(); });
      g.restore();
    }
  });
  t.colorSpace = THREE.NoColorSpace; t.flipY = false; return t;
}

// A torn piece of trim: an uneven outline, folded once or twice.
function scrap(){
  const n = 7, out = [], fold = rnd(0.1, 0.5), way = rnd(0, 6.28), at = (x, z) => { const d = x*Math.cos(way) + z*Math.sin(way); return [x, Math.max(0, d)*fold + Math.max(0, -d - 0.05)*fold*0.5, z]; };
  const ring = Array.from({length: n}, (_, i) => { const a = i/n*6.28; return at(Math.cos(a)*rnd(0.05, 0.13), Math.sin(a)*rnd(0.02, 0.07)); }), mid = at(0, 0);
  for (let i = 0; i < n; i++) out.push(...mid, ...ring[(i + 1) % n], ...ring[i]);
  const g = new THREE.BufferGeometry(); g.setAttribute('position', new THREE.BufferAttribute(new Float32Array(out), 3)); g.computeVertexNormals(); return g;
}

export class Plates {
  constructor(scene, u, block, max = 90){
    this.max = max; this.block = block; this.o = new THREE.Object3D();
    this.kinds = Array.from({length: 6}, () => {
      const m = new THREE.InstancedMesh(scrap(), grounded(new THREE.MeshStandardMaterial({metalness: 0.3, roughness: 0.5, side: THREE.DoubleSide}), u), max);
      m.count = 0; m.frustumCulled = false; m.castShadow = m.receiveShadow = true; m.instanceColor = new THREE.InstancedBufferAttribute(new Float32Array(max*3), 3); scene.add(m);
      return {mesh: m, list: [], dirty: true};
    });
  }
  add(p, v, size = rnd(0.25, 1)){
    const k = this.kinds[Math.floor(Math.random()*this.kinds.length)], flat = new THREE.Quaternion().setFromAxisAngle(new V(half(), 0, half()).normalize(), rnd(0, 0.16));
    flat.multiply(new THREE.Quaternion().setFromAxisAngle(UP, rnd(0, 6.28))); if (k.list.length >= this.max) k.list.shift();
    const dark = Math.random() < 0.8 ? rnd(0.02, 0.07) : rnd(0.3, 0.6);
    k.list.push({p: p.clone(), v: v.clone(), size, q: new THREE.Quaternion().random(), flat, spin: ball(rnd(4, 31)), tone: [dark, dark, dark*1.03], still: false}); k.dirty = true;
  }
  clear(){ for (const k of this.kinds){ k.list.length = 0; k.dirty = true; } }
  update(dt){
    const turn = new THREE.Quaternion();
    for (const k of this.kinds){
      let moved = k.dirty; k.dirty = false;
      k.list.forEach((b, i) => {
        if (!b.still){
          moved = true; b.v.y -= 9.8*dt; b.v.multiplyScalar(Math.exp(-0.5*dt)); b.p.addScaledVector(b.v, dt); this.block(b.p, b.v);
          const w = b.spin.length(); if (w > 0.01) b.q.premultiply(turn.setFromAxisAngle(b.spin.clone().divideScalar(w), w*dt));
          const floor = 0.006, low = b.p.y - floor; if (low < 0.05 && b.v.y < 0.6) b.q.slerp(b.flat, 1 - Math.exp(-16*dt));
          if (low < 0){
            b.p.y = floor; b.v.y = Math.abs(b.v.y)*rnd(0.12, 0.34); const f = Math.exp(-(b.v.y > 0.3 ? 3 : 7)*dt)*(b.v.y > 0.3 ? 0.72 : 1); b.v.x *= f; b.v.z *= f; b.spin.multiplyScalar(0.55);
            if (b.v.length() < 0.18 && b.q.angleTo(b.flat) < 0.06){ b.still = true; b.q.copy(b.flat); }
          }
        }
        if (moved){ this.o.position.copy(b.p); this.o.quaternion.copy(b.q); this.o.scale.setScalar(b.size); this.o.updateMatrix(); k.mesh.setMatrixAt(i, this.o.matrix); k.mesh.instanceColor.setXYZ(i, ...b.tone); }
      });
      k.mesh.count = k.list.length; if (moved){ k.mesh.instanceMatrix.needsUpdate = true; k.mesh.instanceColor.needsUpdate = true; }
    }
  }
}

const DECALS = {oil: [1, 1.1, 2.0, 0.22], smash: [2, 1.6, 2.6, 0.25], debris: [2, 0.9, 1.5, 0.75], glass: [2, 0.8, 1.3, 0.25]};
export class Decals {
  constructor(scene, u, block, max = 48){
    this.max = max; this.block = block; this.sets = {}; this.wait = []; this.o = new THREE.Object3D(); let order = 2;
    for (const [k, [variants, , , rough]] of Object.entries(DECALS)){
      this.sets[k] = Array.from({length: variants}, () => {
        const m = grounded(new THREE.MeshStandardMaterial({map: SCATTER[k](512), roughness: rough, metalness: 0, transparent: true, depthWrite: false, polygonOffset: true, polygonOffsetFactor: -3 - order, polygonOffsetUnits: -3 - order}), u);
        const mesh = new THREE.InstancedMesh(new THREE.PlaneGeometry(1, 1).rotateX(-Math.PI/2), m, max); mesh.count = 0; mesh.frustumCulled = false; mesh.receiveShadow = true; mesh.renderOrder = order; scene.add(mesh); return {mesh, n: 0};
      });
      order++;
    }
  }
  drop(kind, p, v, up = p.y){
    const t = (v.y + Math.sqrt(Math.max(0, v.y*v.y + 2*9.8*Math.max(0, up))))/9.8, q = new V(p.x + v.x*t, 0.1, p.z + v.z*t);
    this.block(q, new V(), DECALS[kind][2]*0.42); this.wait.push({kind, x: q.x, z: q.z, t});
  }
  put(kind, x, z){
    const s = this.sets[kind][Math.floor(Math.random()*this.sets[kind].length)], [, a, b] = DECALS[kind], i = s.n % this.max;
    this.o.position.set(x, 0.005, z); this.o.rotation.set(0, rnd(0, 6.28), 0); this.o.scale.setScalar(rnd(a, b)); this.o.updateMatrix(); s.mesh.setMatrixAt(i, this.o.matrix);
    s.n++; s.mesh.count = Math.min(s.n, this.max); s.mesh.instanceMatrix.needsUpdate = true;
  }
  update(dt){ this.wait = this.wait.filter(w => (w.t -= dt) > 0 || (this.put(w.kind, w.x, w.z), false)); }
  clear(){ this.wait.length = 0; for (const k of Object.values(this.sets)) for (const s of k){ s.n = 0; s.mesh.count = 0; } }
}

const SHARD = 0, CUBE = 1, CHUNK = 2, SPECK = 3, SPARK = 4;
export class Flecks {
  constructor(scene, sun, max = 2600){
    this.max = max; this.list = [];
    const g = new THREE.InstancedBufferGeometry(); g.setAttribute('position', new THREE.BufferAttribute(new Float32Array([-1, -1, 0, 1, -1, 0, 1, 1, 0, -1, 1, 0]), 3)); g.setIndex([0, 1, 2, 0, 2, 3]);
    this.at = new THREE.InstancedBufferAttribute(new Float32Array(max*4), 4); this.how = new THREE.InstancedBufferAttribute(new Float32Array(max*4), 4); this.ink = new THREE.InstancedBufferAttribute(new Float32Array(max*4), 4); this.go = new THREE.InstancedBufferAttribute(new Float32Array(max*3), 3);
    g.setAttribute('at', this.at); g.setAttribute('how', this.how); g.setAttribute('ink', this.ink); g.setAttribute('go', this.go); g.instanceCount = 0;
    this.mat = new THREE.ShaderMaterial({transparent: true, depthWrite: false, side: THREE.DoubleSide, blending: THREE.CustomBlending, blendSrc: THREE.OneFactor, blendDst: THREE.OneMinusSrcAlphaFactor,
      uniforms: {shard: {value: shardSheet(3)}, cube: {value: shardSheet(4)}, chunk: {value: shardSheet(5)}, sun: {value: sun}},
      vertexShader: `attribute vec4 at, how, ink; attribute vec3 go; varying vec2 vT; varying vec2 q; varying vec4 vI; varying float vK; varying vec3 vS; varying vec2 vR; varying float vA; uniform vec3 sun;
        void main(){ vK = how.w; vI = ink; q = position.xy; float c = cos(how.y), s = sin(how.y); vec4 p = viewMatrix*vec4(at.xyz, 1.0); vec2 e = position.xy*vec2(at.w, how.x)*0.5;
          if (vK > 2.5){ vec3 d = mat3(viewMatrix)*go; float l = length(d.xy) + 1e-5; vec2 a = d.xy/l; p.xyz += d*(vK > 3.5 ? 0.0075 : 0.0018)*position.y; p.xy += vec2(-a.y, a.x)*position.x*at.w*0.5 + a*position.y*at.w*0.5; }
          else p.xy += mat2(c, s, -s, c)*e;
          vR = vec2(c, s); vA = how.z; float t = floor(fract(how.z*0.15915)*4.0); vT = (vec2(mod(t, 2.0), floor(t/2.0)) + position.xy*vec2(0.5, -0.5) + 0.5)*0.5; vS = mat3(viewMatrix)*sun; gl_Position = projectionMatrix*p; }`,
      fragmentShader: `varying vec2 vT; varying vec2 q; varying vec4 vI; varying float vK, vA; varying vec3 vS; varying vec2 vR; uniform sampler2D shard, cube, chunk;
        void main(){
          if (vK > 3.5){ float f = (1.0 - abs(q.x))*(1.0 - q.y*q.y); gl_FragColor = vec4(vI.rgb*f*vI.a, 0.0); return; }
          if (vK > 2.5){ float s = fract(vA*7.31); vec2 k = q*vec2(1.0, 0.75 + 0.5*s); if (abs(k.x)*(1.1 + s*0.5) + abs(k.y + k.x*(s - 0.5)) > 0.95) discard; gl_FragColor = vec4(vI.rgb*vI.a, 0.75*min(vI.a, 1.0)); return; }
          vec4 t = vK < 0.5 ? texture2D(shard, vT) : vK < 1.5 ? texture2D(cube, vT) : texture2D(chunk, vT); if (t.a < 0.4) discard;
          vec2 n2 = t.xy*2.0 - 1.0; n2.y = -n2.y; vec3 n = vec3(vR.x*n2.x - vR.y*n2.y, vR.y*n2.x + vR.x*n2.y, sqrt(max(0.0, 1.0 - dot(n2, n2))));
          float l = max(dot(n, vS), 0.0), gl = pow(max(dot(reflect(-vS, n), vec3(0.0, 0.0, 1.0)), 0.0), 24.0), sky = 0.55 + 0.45*n.y;
          vec3 c = vI.rgb*(0.30*sky + 0.55*l)*(0.55 + 0.9*t.b) + vI.rgb*t.b*(0.5*sky + 1.3*l) + gl*vec3(4.0, 3.7, 3.2);
          float a = clamp(0.30 + 0.75*t.b + gl, 0.0, 1.0)*vI.a; gl_FragColor = vec4(c*vI.a, a); }`});
    this.mesh = new THREE.Mesh(g, this.mat); this.mesh.frustumCulled = false; this.mesh.renderOrder = 8; scene.add(this.mesh);
  }
  add(e){ if (this.list.length < this.max) this.list.push(Object.assign({age: 0, a: rnd(0, 6.28), tile: rnd(0, 6.28), spin: 0, drag: 1, g: 9.8, floor: 0.01}, e)); }
  clear(){ this.list.length = 0; }
  update(dt){
    this.list = this.list.filter(e => (e.age += dt) < e.life);
    this.list.forEach((e, i) => {
      e.v.multiplyScalar(Math.exp(-e.drag*dt)); e.v.y -= e.g*dt; e.p.addScaledVector(e.v, dt); e.a += e.spin*dt;
      if (e.p.y < e.floor){ e.p.y = e.floor; if (e.kind === SPARK){ e.v.y *= -0.45; e.v.x *= 0.7; e.v.z *= 0.7; } else { e.v.y = Math.abs(e.v.y)*0.25; e.v.x *= 0.5; e.v.z *= 0.5; e.spin *= 0.4; e.life = Math.min(e.life, e.age + 0.5); } }
      const k = e.age/e.life, fade = e.kind === SPARK ? 1 - k*k : Math.min(1, (1 - k)*5), glint = e.kind === SPECK ? 0.55 + 1.5*Math.max(0, Math.sin(e.a*1.7 + e.tile*9))**6 : 1;
      this.at.setXYZW(i, e.p.x, e.p.y, e.p.z, e.w); this.how.setXYZW(i, e.h, e.a, e.tile, e.kind); this.ink.setXYZW(i, e.c[0]*glint, e.c[1]*glint, e.c[2]*glint, fade); this.go.setXYZ(i, e.v.x, e.v.y, e.v.z);
    });
    for (const a of [this.at, this.how, this.ink, this.go]) a.needsUpdate = true; this.mesh.geometry.instanceCount = this.list.length;
  }
  pane(points, normal, v, area){
    const k = Math.min(1.6, Math.max(0.35, area/0.9)), at = () => points[Math.floor(Math.random()*points.length)].clone().add(ball(0.05));
    const fly = s => v.clone().multiplyScalar(rnd(0.35, 0.95)).add(ball(s)).addScaledVector(normal, s*rnd(-0.1, 0.5));
    const put = (n, f) => { for (let i = 0; i < n*k; i++) this.add(f()); };
    put(300, () => { const s = rnd(0.006, 0.016); return {kind: SPECK, p: at(), v: fly(rnd(0.6, 4.5)), w: s, h: s, life: rnd(0.35, 1.1), g: rnd(4, 11), drag: rnd(0.8, 2), spin: rnd(-31, 31), c: [0.95, 1.12, 1.06]}; });
    put(80, () => { const s = rnd(0.008, 0.022); return {kind: SPECK, p: at(), v: fly(rnd(0, 5)), w: s, h: s*rnd(0.4, 1), life: rnd(0.3, 0.8), g: rnd(6, 16), drag: rnd(0.7, 1), spin: rnd(-31, 31), c: [1.0, 1.1, 1.06]}; });
    put(22, () => { const s = rnd(0.012, 0.028); return {kind: CUBE, p: at(), v: fly(rnd(0.6, 4)), w: s, h: s, life: rnd(0.8, 1.8), g: rnd(10, 12), drag: 0.6, spin: rnd(-9, 15), c: [0.864, 0.926, 0.97]}; });
    put(26, () => ({kind: SHARD, p: at(), v: fly(rnd(0.3, 4)), w: rnd(0.008, 0.049), h: rnd(0.005, 0.019), life: rnd(1.0, 2.0), g: 10, spin: rnd(-24, 24), c: [0.859, 1.0, 0.91]}));
    put(16, () => ({kind: SHARD, p: at(), v: fly(rnd(0, 1.05)), w: rnd(0.025, 0.067), h: rnd(0.004, 0.031), life: rnd(2, 3), g: rnd(18, 24), spin: rnd(-24, 24), c: [1, 1, 1]}));
  }
  bang(p, v, n){
    const fly = () => v.clone().multiplyScalar(rnd(0, 0.7)).add(ball(rnd(0.5, 4))).add(new V(0, rnd(0, 2.2), 0)), at = () => p.clone().add(new V(half()*0.6, half()*0.35, half()*0.6));
    for (let i = 0; i < n; i++){
      const s = rnd(0.010, 0.050); this.add({kind: CUBE, p: at(), v: fly(), w: s, h: s, life: rnd(1, 2.5), g: rnd(7.6, 9.8), drag: rnd(0.25, 1), spin: rnd(-9, 15), c: [0.4, 0.561, 0.506]});
      if (i % 2) { const t = rnd(0.005, 0.10); this.add({kind: CHUNK, p: at(), v: fly(), w: t, h: t, life: rnd(1, 2.5), g: rnd(6.7, 9.8), drag: rnd(0.25, 1), spin: rnd(-31, 31), c: [0.4, 0.561, 0.506]}); }
    }
  }
  sparks(p, v, n, speed = 4){
    for (let i = 0; i < n; i++) this.add({kind: SPARK, p: p.clone().add(ball(rnd(0.15, 0.6))), v: v.clone().multiplyScalar(rnd(-0.25, 0.7)).add(ball(rnd(0.5, speed))).add(new V(0, rnd(0, 1.6), 0)), w: rnd(0.005, 0.009), h: 0.02, life: rnd(0.14, 0.5), drag: 0.8, c: Math.random() < 0.3 ? [19, 9.5, 3.4] : [15, 4.4, 0.8]});
  }
  lens(p, v, tint){
    for (let i = 0; i < 26; i++) this.add({kind: i < 12 ? CHUNK : CUBE, p: p.clone().add(ball(0.10)), v: v.clone().multiplyScalar(rnd(0.2, 0.8)).add(ball(rnd(0.43, 1.22) + (i < 12 ? 0 : 2))), w: i < 12 ? rnd(0.04, 0.10) : rnd(0.02, 0.045), h: i < 12 ? rnd(0.04, 0.10) : rnd(0.02, 0.045), life: i < 12 ? rnd(2, 3) : rnd(0.4, 1), g: rnd(6.8, 9.8), drag: rnd(0.9, 1.6), spin: rnd(-20, 20), c: tint});
  }
}
