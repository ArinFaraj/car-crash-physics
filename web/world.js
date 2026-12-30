import * as THREE from 'three';
import {OCC_PARS, OCC} from './effects.js';

/// Half the size of the tarred square and its middle, in metres to the right and ahead.
const PAD = [98, 118, 42, 82];
/// Where a lane leads up to something, and half its width.
const LANES = [[46, 2.6], [62, 2.6], [77, 2.3], [92, 2.9], [112, 3.2]];

function noiseMap(){
  const N = 1024, P = 32, data = new Uint16Array(N*N), layers = [[1, 0.5], [2, 0.27], [4, 0.15], [9, 0.08]].map(([k, w]) => ({k, w, p: P*k, v: Float32Array.from({length: P*k*P*k}, Math.random)}));
  for (let y = 0; y < N; y++) for (let x = 0; x < N; x++){
    let s = 0;
    for (const {k, w, p, v} of layers){
      const X = x*P*k/N, Y = y*P*k/N, i = Math.floor(X), j = Math.floor(Y), a = X - i, b = Y - j, f = a*a*(3 - 2*a), g = b*b*(3 - 2*b), i1 = (i + 1)%p, j1 = (j + 1)%p;
      s += w*((v[j*p + i]*(1 - f) + v[j*p + i1]*f)*(1 - g) + (v[j1*p + i]*(1 - f) + v[j1*p + i1]*f)*g);
    }
    data[y*N + x] = THREE.DataUtils.toHalfFloat(s);
  }
  const t = new THREE.DataTexture(data, N, N, THREE.RedFormat, THREE.HalfFloatType); t.wrapS = t.wrapT = THREE.RepeatWrapping; t.minFilter = t.magFilter = THREE.LinearFilter; t.needsUpdate = true; return t;
}

export function makeGround(sky, base){
  const L = new THREE.TextureLoader(), get = (n, c) => { const t = L.load(base + n); t.wrapS = t.wrapT = THREE.RepeatWrapping; t.anisotropy = 16; if (c) t.colorSpace = THREE.SRGBColorSpace; return t; };
  const m = new THREE.MeshStandardMaterial({roughness: 1, metalness: 0});
  const u = {
    dMap: {value: get('asphalt_04_d.webp', true)}, nMap: {value: get('asphalt_04_n.webp')}, rMap: {value: get('asphalt_04_r.webp')},
    noiseTex: {value: noiseMap()}, skyMap: {value: sky}, spots: {value: [new THREE.Vector4(), new THREE.Vector4()]}, spotAt: {value: [new THREE.Vector4(), new THREE.Vector4()]},
  };
  m.onBeforeCompile = s => {
    Object.assign(s.uniforms, u);
    s.vertexShader = s.vertexShader.replace('#include <common>', '#include <common>\nvarying vec3 vW;').replace('#include <begin_vertex>', '#include <begin_vertex>\nvW = (modelMatrix*vec4(position, 1.0)).xyz;');
    s.fragmentShader = s.fragmentShader.replace('#include <common>', `#include <common>
      varying vec3 vW;
      uniform sampler2D dMap, nMap, rMap, skyMap, noiseTex; ${OCC_PARS}
      float fbm(vec2 p){ return texture2D(noiseTex, p/32.0).r; }
      float line(float x, float at, float half_){ float w = fwidth(x); return 1.0 - smoothstep(half_ - w, half_ + w, abs(x - at)); }
      float gGround, gGrass;`)
    .replace('#include <map_fragment>', `
      vec2 g = vec2(vW.x, -vW.z);
      vec2 a = g/2.6, b = mat2(0.8, 0.6, -0.6, 0.8)*g/4.1 + 0.31;
      float pick = smoothstep(0.38, 0.62, fbm(g*0.35));
      vec3 tar = mix(texture2D(dMap, a).rgb, texture2D(dMap, b).rgb, pick);
      tar = 0.24*pow(tar/0.24, vec3(1.45));
      float patchy = fbm(g*0.07), lane = fract((g.x + 1.85)/3.7);
      float worn = exp(-pow((abs(lane - 0.5) - 0.24)*9.0, 2.0));
      tar *= vec3(0.66, 0.70, 0.74)*(0.70 + 0.60*patchy)*(1.0 - 0.13*worn);
      float oil = exp(-pow((lane - 0.5)*7.0, 2.0))*smoothstep(0.35, 0.75, fbm(vec2(g.x*0.8, g.y*0.12)));
      tar *= 1.0 - 0.22*oil;
      float seam = max(line(mod(g.y, 18.0), 0.06, 0.018), line(mod(g.x + 1.85, 7.4), 0.0, 0.012));
      tar *= 1.0 - 0.45*seam;
      float cr = abs(fbm(g*0.55 + 3.7) - 0.5) + 0.35*abs(fbm(g*2.7) - 0.5); tar *= 1.0 - 0.38*(1.0 - smoothstep(0.004, 0.016, cr))*smoothstep(0.5, 0.62, fbm(g*0.11 + 9.0));
      tar *= 1.0 - 0.30*smoothstep(0.60, 0.70, fbm(g*0.9 + 21.0))*smoothstep(0.45, 0.65, fbm(g*0.19 + 5.0));
      float dash = step(mod(g.y, 12.0), 3.0), wipe = smoothstep(0.30, 0.52, fbm(g*2.3))*0.75 + 0.25;
      float white = 0.0;
      for (int i = -4; i <= 4; i++) white = max(white, line(g.x, 1.85 + float(i)*3.7, 0.055)*(i == 2 ? 0.0 : dash));
      ${LANES.map(([x, w]) => `white = max(white, line(abs(g.x - ${x.toFixed(1)}), ${w.toFixed(1)}, 0.06)*step(g.y, 52.0));`).join(' ')}
      vec2 rim = vec2(${PAD[0].toFixed(1)}, ${PAD[1].toFixed(1)}) - abs(g - vec2(${PAD[2].toFixed(1)}, ${PAD[3].toFixed(1)})); float edge = min(rim.x, rim.y);
      white = max(white, line(edge, 1.2, 0.09));
      float yellow = max(line(g.x, 9.10, 0.055), line(g.x, 9.40, 0.055));
      tar = mix(tar, vec3(0.80, 0.79, 0.76), white*wipe*0.9);
      tar = mix(tar, vec3(0.62, 0.40, 0.09), yellow*wipe*0.85);
      float blade = fbm(g*2.6), field = fbm(g*0.05 + 13.0);
      vec3 grass = mix(vec3(0.060, 0.095, 0.022), vec3(0.150, 0.155, 0.050), smoothstep(0.3, 0.7, field)*0.7 + 0.35*(blade - 0.5))*(0.55 + 0.9*blade)*(0.75 + 0.5*fbm(g*7.0));
      grass = mix(grass, vec3(0.17, 0.135, 0.085)*(0.7 + 0.6*blade), smoothstep(0.62, 0.74, fbm(g*0.23 + 40.0))*0.8);
      gGrass = smoothstep(0.10, -0.10, edge + (blade - 0.5)*0.5);
      diffuseColor.rgb = mix(tar, grass, gGrass);`)
    .replace('#include <roughnessmap_fragment>', `float roughnessFactor = mix(clamp(0.62 + 0.38*mix(texture2D(rMap, a).g, texture2D(rMap, b).g, pick), 0.5, 1.0), 1.0, gGrass);`)
    .replace('#include <normal_fragment_maps>', `
      vec3 gn = mix(texture2D(nMap, a).xyz, texture2D(nMap, b).xyz, pick)*2.0 - 1.0;
      normal = normalize((viewMatrix*vec4(gn.x*0.9, gn.z, -gn.y*0.9, 0.0)).xyz);`)
    .replace('#include <aomap_fragment>', `
${OCC('vW')}`)
    .replace('#include <opaque_fragment>', `
      vec3 ray = normalize(vW - cameraPosition);
      vec2 su = vec2(atan(ray.z, ray.x)*0.15915494 + 0.5, asin(clamp(ray.y, -1.0, -0.001))*0.31830989 + 0.5);
      float far = smoothstep(110.0, 420.0, length(vW.xz - cameraPosition.xz));
      outgoingLight = mix(outgoingLight, textureLod(skyMap, su, 0.0).rgb*4.0, far);
      #include <opaque_fragment>`);
  };
  const mesh = new THREE.Mesh(new THREE.PlaneGeometry(1600, 1600).rotateX(-Math.PI/2), m);
  mesh.receiveShadow = true; mesh.renderOrder = 0.5;
  return {mesh, u};
}

export function concrete(base){
  const L = new THREE.TextureLoader(), get = (n, c) => { const t = L.load(base + n); t.wrapS = t.wrapT = THREE.RepeatWrapping; t.anisotropy = 8; if (c) t.colorSpace = THREE.SRGBColorSpace; return t; };
  return new THREE.MeshStandardMaterial({map: get('concrete_wall_009_d.webp', true), normalMap: get('concrete_wall_009_n.webp'), roughnessMap: get('concrete_wall_009_r.webp'), roughness: 1});
}
export function boxGeo(w, h, d, tile){
  const g = new THREE.BoxGeometry(w, h, d), p = g.attributes.position, n = g.attributes.normal, uv = g.attributes.uv;
  for (let i = 0; i < p.count; i++){
    const x = p.getX(i), y = p.getY(i), z = p.getZ(i), ax = Math.abs(n.getX(i)) > 0.5, ay = Math.abs(n.getY(i)) > 0.5;
    uv.setXY(i, (ax ? z : x)/tile, (ay ? z : y)/tile);
  }
  return g;
}

/// A ramp: its top from a grid of heights, walls down to the ground, warning stripes along the sides.
export function rampMesh(s, concrete){
  const [nx, ny] = s.grid, [w, l] = s.half, at = [], lane = [], uv = [], index = [], H = (i, j) => s.heights[j*(nx + 1) + i];
  const put = (x, y, z, edge) => { at.push(x, z, -y); lane.push(edge, y); uv.push(x/3, y/3); return at.length/3 - 1; }, quad = (a, b, c, d) => index.push(a, b, c, a, c, d);
  const X = i => w*(2*i/nx - 1), Y = j => l*(2*j/ny - 1), top = [];
  for (let j = 0; j <= ny; j++) for (let i = 0; i <= nx; i++) top.push(put(X(i), Y(j), H(i, j), w - Math.abs(X(i))));
  for (let j = 0; j < ny; j++) for (let i = 0; i < nx; i++){ const k = j*(nx + 1) + i, z = Math.max(H(i, j), H(i + 1, j), H(i, j + 1), H(i + 1, j + 1)); if (z > 0.004) quad(top[k], top[k + 1], top[k + nx + 2], top[k + nx + 1]); }
  const wall = list => { let last = null; for (const [i, j] of list){ const hi = put(X(i), Y(j), H(i, j), 9), lo = put(X(i), Y(j), 0, 9); for (const k of [hi, lo]){ uv[k*2] = (X(i) + Y(j))/3; uv[k*2 + 1] = at[k*3 + 1]/3; } if (last) quad(last[1], lo, hi, last[0]); last = [hi, lo]; } };
  const along = Array.from({length: ny + 1}, (_, j) => j), across = Array.from({length: nx + 1}, (_, i) => i);
  wall(along.map(j => [nx, j])); wall(along.map(j => [0, j]).reverse()); wall(across.map(i => [i, 0])); wall(across.map(i => [i, ny]).reverse());
  let g = new THREE.BufferGeometry(); g.setAttribute('position', new THREE.Float32BufferAttribute(at, 3)); g.setAttribute('uv', new THREE.Float32BufferAttribute(uv, 2)); g.setAttribute('lane', new THREE.Float32BufferAttribute(lane, 2)); g.setIndex(index); g.computeVertexNormals();
  const m = concrete.clone(); m.onBeforeCompile = q => {
    q.vertexShader = q.vertexShader.replace('#include <common>', '#include <common>\nattribute vec2 lane; varying vec2 vLane;').replace('#include <begin_vertex>', '#include <begin_vertex>\nvLane = lane;');
    q.fragmentShader = q.fragmentShader.replace('#include <common>', '#include <common>\nvarying vec2 vLane;').replace('#include <map_fragment>', `#include <map_fragment>
      { float w = fwidth(vLane.x), band = 1.0 - smoothstep(0.24 - w, 0.24 + w, vLane.x), t = (vLane.y + vLane.x)/0.8, k = fwidth(t); float on = smoothstep(0.5 - k, 0.5 + k, abs(fract(t)*2.0 - 1.0));
        diffuseColor.rgb = mix(diffuseColor.rgb*vec3(0.62, 0.72, 0.86), mix(vec3(0.78), vec3(0.80, 0.17, 0.02), on)*(0.55 + 0.9*diffuseColor.g), band*0.92); }`);
  };
  m.customProgramCacheKey = () => 'ramp';
  const mesh = new THREE.Mesh(g, m); mesh.position.set(s.at[0], 0, -s.at[1]); mesh.rotation.y = s.yaw; return mesh;
}

export function barrelMesh(kind){
  const line = [[0, -0.44], [0.27, -0.44], [0.29, -0.43], [0.29, -0.17], [0.302, -0.155], [0.29, -0.14], [0.29, 0.14], [0.302, 0.155], [0.29, 0.17], [0.29, 0.43], [0.285, 0.44], [0.27, 0.44], [0.265, 0.415], [0, 0.415]];
  const g = new THREE.LatheGeometry(line.map(([x, y]) => new THREE.Vector2(x, y)), 28), hue = [0xb3200e, 0x0d4a96, 0xd98a08][kind % 3], p = g.attributes.position, c = [], a = new THREE.Color(hue), b = new THREE.Color(0xc9c6bd);
  for (let i = 0; i < p.count; i++) (Math.abs(p.getY(i)) < 0.145 ? b : a).toArray(c, i*3);
  g.setAttribute('color', new THREE.Float32BufferAttribute(c, 3)); return new THREE.Mesh(g, new THREE.MeshStandardMaterial({vertexColors: true, roughness: 0.42, metalness: 0.15}));
}

export class Smoke {
  constructor(scene, sun, max = 260){
    this.max = max; this.list = []; this.next = 0;
    const g = new THREE.InstancedBufferGeometry(); g.setAttribute('position', new THREE.BufferAttribute(new Float32Array([-1, -1, 0, 1, -1, 0, 1, 1, 0, -1, 1, 0]), 3)); g.setIndex([0, 1, 2, 0, 2, 3]);
    this.a = new THREE.InstancedBufferAttribute(new Float32Array(max*4), 4); this.b = new THREE.InstancedBufferAttribute(new Float32Array(max*4), 4);
    g.setAttribute('at', this.a); g.setAttribute('look', this.b); g.instanceCount = 0;
    this.mat = new THREE.ShaderMaterial({transparent: true, depthWrite: false, depthTest: false, uniforms: {sun: {value: sun}, light: {value: new THREE.Color(1, 1, 1)}, shade: {value: new THREE.Color(0.4, 0.45, 0.5)}, depth: {value: null}, res: {value: new THREE.Vector2(1, 1)}, near: {value: 0.1}, far: {value: 1000}},
      vertexShader: `attribute vec4 at, look; varying vec2 q; varying vec4 vL; varying vec3 vS; varying float vZ, vR; uniform vec3 sun;
        void main(){ vR = at.w; q = position.xy; vL = look; float c = cos(look.x), s = sin(look.x); vec4 p = viewMatrix*vec4(at.xyz, 1.0); p.xy += mat2(c, s, -s, c)*position.xy*at.w; vS = mat3(viewMatrix)*sun; vec2 w = vS.xy; vS.xy = vec2(c*w.x + s*w.y, -s*w.x + c*w.y); vZ = -p.z; gl_Position = projectionMatrix*p; }`,
      fragmentShader: `varying vec2 q; varying vec4 vL; varying vec3 vS; varying float vZ, vR; uniform vec3 light, shade; uniform sampler2D depth; uniform vec2 res; uniform float near, far;
        float h(vec2 p){ return fract(sin(dot(p, vec2(12.9898, 78.233)))*43758.5453); }
        float n(vec2 p){ vec2 i = floor(p), f = fract(p); f = f*f*(3.0 - 2.0*f); return mix(mix(h(i), h(i + vec2(1, 0)), f.x), mix(h(i + vec2(0, 1)), h(i + 1.0), f.x), f.y); }
        float f(vec2 p){ return n(p)*0.5 + n(p*2.03)*0.25 + n(p*4.1)*0.15 + n(p*8.3)*0.1; }
        void main(){ float r = length(q), d = f(q*1.7 + vL.z*17.0); float a = smoothstep(1.0, 0.2, r + (d - 0.5)*1.5)*smoothstep(0.28, 0.66, d + 0.22*(1.0 - r));
          vec3 N = normalize(vec3(q + (d - 0.5)*0.8, 0.75)); float l = 0.5 + 0.5*dot(N, normalize(vS));
          float z = texture2D(depth, gl_FragCoord.xy/res).r*2.0 - 1.0; float dz = 2.0*near*far/(far + near - z*(far - near));
          a *= smoothstep(-0.35, 0.65, (dz - vZ)/vR)*smoothstep(0.3, 1.6, vZ);
          gl_FragColor = vec4(mix(shade, light, l)*mix(vec3(1.0), vec3(0.62, 0.55, 0.47), vL.w), a*vL.y);  }`});
    this.mesh = new THREE.Mesh(g, this.mat); this.mesh.frustumCulled = false; this.mesh.renderOrder = 9; scene.add(this.mesh);
  }
  add(p, v, size, grow, life, alpha, dust = 0){
    const e = {p: p.clone(), v: v.clone(), size, grow, life, age: 0, alpha, dust, turn: Math.random()*6.28, w: (Math.random() - 0.5)*0.8, seed: Math.random()};
    if (this.list.length < this.max) this.list.push(e); else { this.list[this.next] = e; this.next = (this.next + 1) % this.max; }
  }
  clear(){ this.list.length = 0; }
  update(dt, eye){
    this.list = this.list.filter(e => (e.age += dt) < e.life); this.next = 0;
    for (const e of this.list){ e.v.multiplyScalar(Math.exp(-2.2*dt)); e.v.y += 0.35*dt; e.v.x += 0.5*dt; e.p.addScaledVector(e.v, dt); e.size += e.grow*dt*Math.exp(-e.age*0.8); e.turn += e.w*dt; }
    this.list.sort((a, b) => b.p.distanceToSquared(eye) - a.p.distanceToSquared(eye));
    this.list.forEach((e, i) => {
      const k = e.age/e.life; this.a.setXYZW(i, e.p.x, Math.max(e.p.y, e.size*0.35), e.p.z, e.size); this.b.setXYZW(i, e.turn, e.alpha*Math.min(1, e.age*9)*(1 - k)*(1 - k), e.seed, e.dust);
    });
    this.a.needsUpdate = this.b.needsUpdate = true; this.mesh.geometry.instanceCount = this.list.length;
  }
}

export class Marks {
  constructor(scene, max = 5000){
    this.max = max; this.n = 0; this.prev = [];
    const g = this.g = new THREE.BufferGeometry(), idx = new Uint32Array(max*6);
    this.p = new THREE.BufferAttribute(new Float32Array(max*12), 3); this.c = new THREE.BufferAttribute(new Float32Array(max*12), 3);
    for (let i = 0; i < max; i++) idx.set([0, 1, 2, 0, 2, 3].map(k => i*4 + k), i*6);
    this.c.array.forEach((_, i) => { this.c.array[i] = [0, 0, 1][i % 3]; });
    for (let i = 0; i < max*4; i++) this.c.array[i*3] = [0, 1, 1, 0][i % 4];
    g.setAttribute('position', this.p); g.setAttribute('info', this.c); g.setIndex(new THREE.BufferAttribute(idx, 1)); g.setDrawRange(0, 0);
    const m = new THREE.ShaderMaterial({transparent: true, depthWrite: false, polygonOffset: true, polygonOffsetFactor: -2, polygonOffsetUnits: -2,
      vertexShader: 'attribute vec3 info; varying vec3 v; varying vec3 w; void main(){ v = info; w = position; gl_Position = projectionMatrix*viewMatrix*vec4(position, 1.0); }',
      fragmentShader: `varying vec3 v; varying vec3 w; float h(vec2 p){ return fract(sin(dot(p, vec2(12.9898, 78.233)))*43758.5453); }
        void main(){ float e = smoothstep(0.0, 0.18, v.x)*smoothstep(1.0, 0.82, v.x); float rib = 0.75 + 0.25*sin(v.x*28.0); gl_FragColor = vec4(vec3(0.012), e*rib*v.y*(0.75 + 0.25*h(floor(w.xz*90.0)))); }`});
    this.mesh = new THREE.Mesh(g, m); this.mesh.frustumCulled = false; this.mesh.renderOrder = 1; scene.add(this.mesh);
  }
  clear(){ this.n = 0; this.prev = []; this.g.setDrawRange(0, 0); }
  add(i, at, strength){
    const a = this.prev[i]; if (!(strength > 0)){ this.prev[i] = null; return; }
    if (!a){ this.prev[i] = {p: at.clone(), s: 0}; return; }
    const d = at.clone().sub(a.p), l = Math.hypot(d.x, d.z); if (l < 0.08) return;
    if (l > 4){ this.prev[i] = null; return; }
    const s = a.side || new THREE.Vector3(d.z/l*0.1, 0, -d.x/l*0.1), t = new THREE.Vector3(d.z/l*0.1, 0, -d.x/l*0.1), k = (this.n % this.max)*4;
    [[a.p, s, -1, a.s], [a.p, s, 1, a.s], [at, t, 1, strength], [at, t, -1, strength]].forEach(([p, q, f, o], j) => { this.p.setXYZ(k + j, p.x + q.x*f, p.y + 0.004, p.z + q.z*f); this.c.setY(k + j, o); });
    this.prev[i] = {p: at.clone(), s: strength, side: t}; this.n++;
    this.p.needsUpdate = this.c.needsUpdate = true; this.g.setDrawRange(0, Math.min(this.n, this.max)*6);
  }
}
