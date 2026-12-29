import * as THREE from 'three';
import {OCC_PARS, OCC} from './effects.js';

const SUN = new THREE.Vector3(0.4861, 0.7986, 0.3548), SKY_SCALE = 4;

export async function loadSky(scene, url, turn){
  const t = await new THREE.TextureLoader().loadAsync(url);
  t.mapping = THREE.EquirectangularReflectionMapping; t.colorSpace = THREE.SRGBColorSpace; t.anisotropy = 4;
  scene.environment = scene.background = t; scene.backgroundIntensity = SKY_SCALE;
  scene.environmentRotation.set(0, turn, 0); scene.backgroundRotation.set(0, turn, 0);
  return {texture: t, dir: SUN.clone().applyAxisAngle(new THREE.Vector3(0, 1, 0), turn), scale: SKY_SCALE};
}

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

export function makeGround(sky, turn, base){
  const L = new THREE.TextureLoader(), get = (n, c) => { const t = L.load(base + n); t.wrapS = t.wrapT = THREE.RepeatWrapping; t.anisotropy = 16; if (c) t.colorSpace = THREE.SRGBColorSpace; return t; };
  const m = new THREE.MeshStandardMaterial({roughness: 1, metalness: 0});
  const u = {
    dMap: {value: get('asphalt_04_d.webp', true)}, nMap: {value: get('asphalt_04_n.webp')}, rMap: {value: get('asphalt_04_r.webp')},
    noiseTex: {value: noiseMap()}, skyMap: {value: sky.texture}, skyTurn: {value: turn}, spots: {value: [new THREE.Vector4(), new THREE.Vector4()]}, spotAt: {value: [new THREE.Vector4(), new THREE.Vector4()]},
  };
  m.onBeforeCompile = s => {
    Object.assign(s.uniforms, u);
    s.vertexShader = s.vertexShader.replace('#include <common>', '#include <common>\nvarying vec3 vW;').replace('#include <begin_vertex>', '#include <begin_vertex>\nvW = (modelMatrix*vec4(position, 1.0)).xyz;');
    s.fragmentShader = s.fragmentShader.replace('#include <common>', `#include <common>
      varying vec3 vW;
      uniform sampler2D dMap, nMap, rMap, skyMap, noiseTex; uniform float skyTurn; ${OCC_PARS}
      float fbm(vec2 p){ return texture2D(noiseTex, p/32.0).r; }
      float line(float x, float at, float half_){ float w = fwidth(x); return 1.0 - smoothstep(half_ - w, half_ + w, abs(x - at)); }
      float gGround;`)
    .replace('#include <map_fragment>', `
      vec2 g = vec2(vW.x, -vW.z);
      vec2 a = g/2.6, b = mat2(0.8, 0.6, -0.6, 0.8)*g/4.1 + 0.31;
      float pick = smoothstep(0.38, 0.62, fbm(g*0.35));
      vec3 tar = mix(texture2D(dMap, a).rgb, texture2D(dMap, b).rgb, pick);
      tar = 0.24*pow(tar/0.24, vec3(1.45));
      float patchy = fbm(g*0.07), lane = fract((g.x + 1.85)/3.7);
      float worn = exp(-pow((abs(lane - 0.5) - 0.24)*9.0, 2.0));
      tar *= vec3(1.12, 1.02, 0.88)*(0.70 + 0.60*patchy)*(1.0 - 0.13*worn);
      float oil = exp(-pow((lane - 0.5)*7.0, 2.0))*smoothstep(0.35, 0.75, fbm(vec2(g.x*0.8, g.y*0.12)));
      tar *= 1.0 - 0.22*oil;
      float seam = max(line(mod(g.y, 18.0), 0.06, 0.018), line(mod(g.x + 1.85, 7.4), 0.0, 0.012));
      tar *= 1.0 - 0.45*seam;
      float cr = abs(fbm(g*0.55 + 3.7) - 0.5) + 0.35*abs(fbm(g*2.7) - 0.5); tar *= 1.0 - 0.38*(1.0 - smoothstep(0.004, 0.016, cr))*smoothstep(0.5, 0.62, fbm(g*0.11 + 9.0));
      tar *= 1.0 - 0.30*smoothstep(0.60, 0.70, fbm(g*0.9 + 21.0))*smoothstep(0.45, 0.65, fbm(g*0.19 + 5.0));
      float dash = step(mod(g.y, 12.0), 3.0), wipe = smoothstep(0.30, 0.52, fbm(g*2.3))*0.75 + 0.25;
      float white = 0.0;
      for (int i = -4; i <= 4; i++) white = max(white, line(g.x, 1.85 + float(i)*3.7, 0.055)*(i == 2 ? 0.0 : dash));
      float yellow = max(line(g.x, 9.10, 0.055), line(g.x, 9.40, 0.055));
      tar = mix(tar, vec3(0.80, 0.79, 0.76), white*wipe*0.9);
      tar = mix(tar, vec3(0.62, 0.40, 0.09), yellow*wipe*0.85);
      diffuseColor.rgb = tar;`)
    .replace('#include <roughnessmap_fragment>', `float roughnessFactor = clamp(0.62 + 0.38*mix(texture2D(rMap, a).g, texture2D(rMap, b).g, pick), 0.5, 1.0);`)
    .replace('#include <normal_fragment_maps>', `
      vec3 gn = mix(texture2D(nMap, a).xyz, texture2D(nMap, b).xyz, pick)*2.0 - 1.0;
      normal = normalize((viewMatrix*vec4(gn.x*0.9, gn.z, -gn.y*0.9, 0.0)).xyz);`)
    .replace('#include <aomap_fragment>', `
${OCC('vW')}`)
    .replace('#include <opaque_fragment>', `
      vec3 ray = normalize(vW - cameraPosition);
      float cs = cos(skyTurn), sn = sin(skyTurn);
      vec3 rr = vec3(cs*ray.x - sn*ray.z, ray.y, sn*ray.x + cs*ray.z);
      vec2 su = vec2(atan(rr.z, rr.x)*0.15915494 + 0.5, asin(clamp(rr.y, -1.0, 1.0))*0.31830989 + 0.5);
      float far = smoothstep(45.0, 150.0, length(vW.xz - cameraPosition.xz));
      outgoingLight = mix(outgoingLight, textureLod(skyMap, su, 0.0).rgb*4.0, far);
      #include <opaque_fragment>`);
  };
  const mesh = new THREE.Mesh(new THREE.PlaneGeometry(900, 900).rotateX(-Math.PI/2), m);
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
    const d = at.clone().sub(a.p); d.y = 0; const l = d.length(); if (l < 0.08) return;
    if (l > 4){ this.prev[i] = null; return; }
    const s = a.side || new THREE.Vector3(d.z/l*0.1, 0, -d.x/l*0.1), t = new THREE.Vector3(d.z/l*0.1, 0, -d.x/l*0.1), k = (this.n % this.max)*4, y = 0.004;
    [[a.p, s, -1, a.s], [a.p, s, 1, a.s], [at, t, 1, strength], [at, t, -1, strength]].forEach(([p, q, f, o], j) => { this.p.setXYZ(k + j, p.x + q.x*f, y, p.z + q.z*f); this.c.setY(k + j, o); });
    this.prev[i] = {p: at.clone(), s: strength, side: t}; this.n++;
    this.p.needsUpdate = this.c.needsUpdate = true; this.g.setDrawRange(0, Math.min(this.n, this.max)*6);
  }
}
