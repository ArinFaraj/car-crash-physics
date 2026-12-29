import * as THREE from 'three';
import {GLTFLoader} from 'three/addons/loaders/GLTFLoader.js';
import {MeshoptDecoder} from 'three/addons/libs/meshopt_decoder.module.js';
import {SCAR_PARS} from './scars.js';

const V = THREE.Vector3;

/// The simulation has y ahead and z up, the picture has y up and -z ahead.
export const toView = (x, y, z) => [x, z, -y];
const turnOf = q => new THREE.Quaternion(q[1], q[3], -q[2], q[0]);

const PARTS = ['body', 'door_dside_f', 'door_pside_f', 'door_dside_r', 'door_pside_r', 'bonnet', 'boot', 'bumper_f', 'bumper_r', 'wing_lf', 'wing_rf', 'mirror_l', 'mirror_r', 'headlightcase_lf', 'headlightcase_rf'];
const NODES = {door_L: 'door_dside_f', door_R: 'door_pside_f', door_BL: 'door_dside_r', door_BR: 'door_pside_r', lamp_l: 'headlightcase_lf', lamp_r: 'headlightcase_rf',
  window_lf: 'door_dside_f', window_rf: 'door_pside_f', window_lr: 'door_dside_r', window_rr: 'door_pside_r'};
const HOLDER = {mirror_l: 'door_dside_f', mirror_r: 'door_pside_f'};
const WINDOWS = ['windscreen', 'windscreen_r', 'window_lf', 'window_rf', 'window_lr', 'window_rr'];
const LAMPS = 5;

const BEND = `
uniform highp sampler2D cageTex;
uniform mat4 partM[${PARTS.length}];
attribute vec4 bind;
attribute vec4 ids;
void cageAt(out vec3 move, out mat3 F){
  int c = int(bind.x + 0.5);
  vec3 u = bind.yzw, a = 1.0 - u;
  mat3 R = mat3(0.0), Q = mat3(0.0);
  move = vec3(0.0);
  for (int k = 0; k < 8; k++){
    vec3 r = texelFetch(cageTex, ivec2(k, c), 0).xyz, q = texelFetch(cageTex, ivec2(k + 8, c), 0).xyz;
    bvec3 h = bvec3((k & 4) != 0, (k & 2) != 0, (k & 1) != 0);
    vec3 w = mix(a, u, vec3(h)), s = mix(vec3(-1.0), vec3(1.0), vec3(h));
    vec3 g = vec3(s.x*w.y*w.z, w.x*s.y*w.z, w.x*w.y*s.z);
    move += (q - r)*(w.x*w.y*w.z);
    R[0] += r*g.x; R[1] += r*g.y; R[2] += r*g.z;
    Q[0] += q*g.x; Q[1] += q*g.y; Q[2] += q*g.z;
  }
  F = Q*inverse(R);
}`;
const PLACE = 'vec3 transformed = (partM[int(ids.x + 0.5)]*vec4(position + cageMove, 1.0)).xyz;';

// Squeezed metal lies closer to its dark lining than the depth picture can tell apart, so dented paint is drawn a little nearer.
const LIFT = `#include <project_vertex>
float lift = 0.03*min(1.0, 5.0*vDent)/max(1.0, length(mvPosition.xyz));
vec4 nearer = projectionMatrix*vec4(mvPosition.xyz*(1.0 - lift), 1.0);
gl_Position.z = nearer.z/nearer.w*gl_Position.w;`;

const VERT_PARS = `#include <common>
${BEND}
varying float vDent, vTurn;
varying vec3 vRest, vRestN;
flat varying ivec2 vWhat;`;
const VERT_NORMAL = `
vec3 cageMove; mat3 cageF;
cageAt(cageMove, cageF);
mat3 partR = mat3(partM[int(ids.x + 0.5)]);
float cageJ = determinant(cageF);
vec3 objectNormal = mat3(cross(cageF[1], cageF[2]), cross(cageF[2], cageF[0]), cross(cageF[0], cageF[1]))*normal;
objectNormal = partR*normalize(objectNormal + 1e-5*normal);
#ifdef USE_TANGENT
  vec3 objectTangent = partR*(cageF*tangent.xyz);
#endif
mat3 strain = transpose(cageF)*cageF - mat3(1.0);
vDent = max(abs(cageJ - 1.0), 0.45*sqrt(dot(strain[0], strain[0]) + dot(strain[1], strain[1]) + dot(strain[2], strain[2])));
vTurn = cageJ; vRest = position; vRestN = normal; vWhat = ivec2(ids.yz + 0.5);`;

// The crumple picture holds the slope of the folds in red and green and how deep a crease is in blue.
const FRAG_PARS = `#include <common>
varying float vDent, vTurn;
varying vec3 vRest, vRestN;
flat varying ivec2 vWhat;
uniform sampler2D foldTex;
uniform float paneState[${WINDOWS.length + 1}];
uniform float lampLight[${LAMPS}];
float gCrease;
${SCAR_PARS}
vec4 foldAt(vec3 p, vec3 w){
  vec3 x = texture2D(foldTex, p.zy).xyz - 0.5, y = texture2D(foldTex, p.xz + 0.31).xyz - 0.5, z = texture2D(foldTex, p.xy + 0.67).xyz - 0.5;
  return vec4(vec3(0.0, x.y, x.x)*w.x + vec3(y.x, 0.0, y.y)*w.y + vec3(z.x, z.y, 0.0)*w.z, 0.5 + dot(vec3(x.z, y.z, z.z), w));
}
vec3 crumple(vec3 n, vec3 eye){
  gCrease = 1.0;
  float big = smoothstep(0.02, 0.30, vDent), small = smoothstep(0.08, 0.60, vDent);
  if (big < 0.002) return n;
  vec3 w = pow(abs(vRestN), vec3(5.0)); w /= w.x + w.y + w.z;
  vec4 a = foldAt(vRest*1.9, w), b = foldAt(vRest*5.3 + 0.13, w);
  vec3 slope = a.xyz*big*2.6 + b.xyz*small*1.1;
  gCrease = 1.0 - 0.45*(big*a.w*a.w + 0.6*small*b.w*b.w);
  vec3 sx = dFdx(eye), sy = dFdy(eye), r1 = cross(sy, n), r2 = cross(n, sx);
  float det = dot(sx, r1), hx = dot(slope, dFdx(vRest)), hy = dot(slope, dFdy(vRest));
  return normalize(abs(det)*n - sign(det)*(hx*r1 + hy*r2));
}`;

const PANE_PARS = `
vec2 cellSeed(vec2 p){ return fract(sin(vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3))))*43758.5453); }
float cracks(vec2 p, float thin){
  vec2 i = floor(p), f = fract(p); float near = 9.0; vec2 at;
  for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++){ vec2 g = vec2(x, y), r = g + cellSeed(i + g) - f; float d = dot(r, r); if (d < near){ near = d; at = r; } }
  float edge = 9.0;
  for (int y = -2; y <= 2; y++) for (int x = -2; x <= 2; x++){ vec2 g = vec2(x, y), r = g + cellSeed(i + g) - f; if (dot(r - at, r - at) > 1e-5) edge = min(edge, dot(0.5*(at + r), normalize(r - at))); }
  float w = fwidth(p.x) + fwidth(p.y);
  return 1.0 - smoothstep(thin, thin + w*0.7, edge);
}
float gCracks = 0.0;`;
const PANE_START = `#include <map_fragment>
int pane = vWhat.x, lamp = vWhat.y;
vec3 tint = vec3(0.010, 0.013, 0.012); float veil = 0.42;
if (pane > 0){
  if (paneState[pane] > 1.5) discard;
  veil = pane == 1 ? 0.30 : 0.55;
  if (paneState[pane] > 0.5){
    vec2 g = abs(vRestN.x) > 0.7 ? vRest.zy : vRest.xy*vec2(1.0, 1.7);
    vec2 hit = pane == 1 ? vec2(0.32, 0.9) : vec2(0.0, 0.8);
    float away = length(g - hit);
    float web = max(cracks(g*vec2(9.0), 0.012), cracks(g*vec2(23.0) + 4.0, 0.03)*smoothstep(0.75, 0.15, away));
    gCracks = web; veil = mix(veil, 0.92, web*0.75); tint = mix(tint, vec3(0.55, 0.60, 0.60), web); veil += 0.12*smoothstep(0.7, 0.1, away);
  }
} else if (lamp > 0){
  if (lampLight[lamp] < 0.0) discard;
  tint = lamp > 2 ? vec3(0.30, 0.004, 0.006) : vec3(0.35); veil = lamp > 2 ? 0.55 : 0.04;
}
diffuseColor = vec4(tint, 1.0);`;
const PANE_END = `
vec3 shine = (outgoingLight - totalDiffuse)*(pane > 0 ? 0.75 : 1.0);
float rim = 0.04 + 0.96*pow(1.0 - clamp(dot(normalize(vViewPosition), normal), 0.0, 1.0), 5.0);
gl_FragColor = vec4(totalDiffuse*veil + shine, clamp(veil + rim*(1.0 - veil), 0.0, 1.0));`;

// Paint wears down to primer and metal, plastic only gets pale.
const WORN = `#include <color_fragment>
vec4 scar = scarAt();
diffuseColor.rgb = mix(diffuseColor.rgb, diffuseColor.rgb*0.72 + vec3(0.08, 0.072, 0.064), scar.g*0.8);
diffuseColor.rgb = mix(diffuseColor.rgb, WORN_TO, scar.r*0.85);
float bare = max(scar.r, scar.g*0.7);
bool inside = COATED && gl_FrontFacing != (vTurn > 0.0);
if (inside){ diffuseColor.rgb = vec3(0.014); bare = 1.0; }`;

function bent(source, uniforms, kind){
  const m = source.clone(); if (kind !== 'glass') m.side = THREE.DoubleSide; // a cell can fold through itself, its skin then shows its back
  m.onBeforeCompile = s => {
    Object.assign(s.uniforms, uniforms);
    s.vertexShader = s.vertexShader.replace('#include <common>', VERT_PARS).replace('#include <beginnormal_vertex>', VERT_NORMAL).replace('#include <begin_vertex>', PLACE);
    if (kind === 'paint') s.vertexShader = s.vertexShader.replace('#include <project_vertex>', LIFT);
    let f = s.fragmentShader.replace('#include <common>', FRAG_PARS + (kind === 'glass' ? PANE_PARS : ''));
    f = f.replace('#include <normal_fragment_maps>', '#include <normal_fragment_maps>\nnormal = crumple(normal, -vViewPosition);')
      .replace('#include <clearcoat_normal_fragment_begin>', '#ifdef USE_CLEARCOAT\n  vec3 clearcoatNormal = crumple(nonPerturbedNormal, -vViewPosition);\n#endif')
      .replace('#include <aomap_fragment>', '#include <aomap_fragment>\nreflectedLight.indirectDiffuse *= gCrease; reflectedLight.indirectSpecular *= mix(1.0, gCrease, 0.6);');
    if (kind === 'glass') f = f.replace('#include <map_fragment>', PANE_START).replace('#include <opaque_fragment>', PANE_END);
    if (kind === 'light') f = f.replace('#include <emissivemap_fragment>', '#include <emissivemap_fragment>\ntotalEmissiveRadiance *= vWhat.y > 0 ? max(lampLight[vWhat.y], 0.0) : 0.3;');
    if (kind === 'paint' || kind === 'plain'){
      f = f.replace('#include <color_fragment>', WORN.replace('COATED', kind === 'paint').replace('WORN_TO', kind === 'paint' ? 'mix(vec3(0.33, 0.325, 0.31), vec3(0.22), smoothstep(0.25, 0.45, dot(diffuse, vec3(0.2126, 0.7152, 0.0722))))' : 'vec3(0.17)'))
        .replace('#include <roughnessmap_fragment>', '#include <roughnessmap_fragment>\nroughnessFactor = mix(roughnessFactor, 0.6, bare);')
        .replace('#include <metalnessmap_fragment>', '#include <metalnessmap_fragment>\nif (inside) metalnessFactor = 0.0;')
        .replace('#include <lights_physical_fragment>', '#include <lights_physical_fragment>\n#ifdef USE_CLEARCOAT\n  material.clearcoat *= 1.0 - 0.9*bare;\n#endif');
    }
    s.fragmentShader = f;
  };
  m.customProgramCacheKey = () => 'bent-' + kind;
  return m;
}

function shadowOf(uniforms){
  const m = new THREE.MeshDepthMaterial({side: THREE.DoubleSide});
  m.onBeforeCompile = s => {
    Object.assign(s.uniforms, uniforms);
    s.vertexShader = s.vertexShader.replace('#include <common>', '#include <common>\n' + BEND).replace('#include <begin_vertex>', 'vec3 cageMove; mat3 cageF; cageAt(cageMove, cageF);\n' + PLACE);
  };
  m.customProgramCacheKey = () => 'bent-shadow';
  return m;
}

// Triangle waves with whole-numbered directions repeat at the edge of the picture and meet in sharp folds.
export function foldPicture(N = 512){
  let seed = 7; const rnd = () => (seed = (seed*16807) % 2147483647)/2147483647;
  const waves = Array.from({length: 15}, (_, i) => { const k = 1 + i/4.2, a = rnd()*Math.PI*2; return {x: Math.round(Math.cos(a)*k) || (i % 2), y: Math.round(Math.sin(a)*k) || 1, at: rnd(), h: 1/(1.2 + k)}; });
  const h = new Float32Array(N*N), wrap = v => (v + N) % N;
  for (let y = 0; y < N; y++) for (let x = 0; x < N; x++){
    const u = x/N + 0.035*Math.sin(2*Math.PI*(2*y/N + 0.2)) + 0.02*Math.sin(2*Math.PI*(3*x/N + y/N)), v = y/N + 0.035*Math.sin(2*Math.PI*(2*x/N + 0.7));
    let s = 0; for (const w of waves){ const t = w.x*u + w.y*v + w.at; s += w.h*Math.abs((t - Math.floor(t))*2 - 1); } h[y*N + x] = s;
  }
  const out = new Uint8Array(N*N*4), at = (x, y) => h[wrap(y)*N + wrap(x)], byte = v => Math.max(0, Math.min(255, Math.round(v*255)));
  for (let y = 0; y < N; y++) for (let x = 0; x < N; x++){
    const i = (y*N + x)*4, dx = (at(x + 1, y) - at(x - 1, y))*N/2, dy = (at(x, y + 1) - at(x, y - 1))*N/2;
    const fold = at(x + 2, y) + at(x - 2, y) + at(x, y + 2) + at(x, y - 2) - 4*at(x, y);
    out[i] = byte(0.5 + dx*0.045); out[i + 1] = byte(0.5 + dy*0.045); out[i + 2] = byte(Math.max(0, fold)*N*0.018); out[i + 3] = 255;
  }
  const t = new THREE.DataTexture(out, N, N, THREE.RGBAFormat); t.wrapS = t.wrapT = THREE.RepeatWrapping; t.magFilter = THREE.LinearFilter; t.minFilter = THREE.LinearMipmapLinearFilter; t.generateMipmaps = true; t.anisotropy = 8; t.needsUpdate = true;
  return t;
}

// Finds the cell a point rests in and where inside it, by Newton steps on the eight corners.
class Binder {
  constructor(rest, cells){
    this.last = 0;
    this.cells = cells.map(c => {
      const p = c.flatMap(n => [rest[n*3], rest[n*3 + 1], rest[n*3 + 2]]), lo = [9, 9, 9], hi = [-9, -9, -9];
      for (let k = 0; k < 24; k++){ lo[k % 3] = Math.min(lo[k % 3], p[k]); hi[k % 3] = Math.max(hi[k % 3], p[k]); }
      return {p, lo, hi};
    });
  }
  solve(c, x, y, z){
    const p = this.cells[c].p; let u = 0.5, v = 0.5, w = 0.5;
    for (let n = 0; n < 7; n++){
      const f = [-x, -y, -z], J = [0, 0, 0, 0, 0, 0, 0, 0, 0];
      for (let k = 0; k < 8; k++){
        const a = k & 4 ? u : 1 - u, b = k & 2 ? v : 1 - v, d = k & 1 ? w : 1 - w, ga = (k & 4 ? 1 : -1)*b*d, gb = (k & 2 ? 1 : -1)*a*d, gd = (k & 1 ? 1 : -1)*a*b, s = a*b*d;
        for (let i = 0; i < 3; i++){ const q = p[k*3 + i]; f[i] += q*s; J[i*3] += q*ga; J[i*3 + 1] += q*gb; J[i*3 + 2] += q*gd; }
      }
      const [a, b, c1, d, e, g, h, i, j] = J, A = e*j - g*i, B = g*h - d*j, C = d*i - e*h, det = a*A + b*B + c1*C; if (Math.abs(det) < 1e-9) break;
      const du = (f[0]*A + f[1]*(c1*i - b*j) + f[2]*(b*g - c1*e))/det, dv = (f[0]*B + f[1]*(a*j - c1*h) + f[2]*(c1*d - a*g))/det, dw = (f[0]*C + f[1]*(b*h - a*i) + f[2]*(a*e - b*d))/det;
      u = Math.max(-1, Math.min(2, u - du)); v = Math.max(-1, Math.min(2, v - dv)); w = Math.max(-1, Math.min(2, w - dw));
      if (Math.abs(du) + Math.abs(dv) + Math.abs(dw) < 1e-5) break;
    }
    return [c, u, v, w, Math.max(-u, u - 1, -v, v - 1, -w, w - 1, 0)];
  }
  find(x, y, z){
    let best = this.solve(this.last, x, y, z); if (best[4] < 1e-4) return best;
    for (const pad of [0.02, 0.4]){
      this.cells.forEach((c, i) => {
        if (best[4] < 1e-4 || i === this.last || x < c.lo[0] - pad || y < c.lo[1] - pad || z < c.lo[2] - pad || x > c.hi[0] + pad || y > c.hi[1] + pad || z > c.hi[2] + pad) return;
        const t = this.solve(i, x, y, z); if (t[4] < best[4]) best = t;
      });
      if (best[4] < 0.02) break;
    }
    this.last = best[0]; return best;
  }
}

const loader = new GLTFLoader().setMeshoptDecoder(MeshoptDecoder);

function lampOf(material, part, z){
  if (part === 'headlightcase_lf') return 1; if (part === 'headlightcase_rf') return 2;
  return /taillight|^light/.test(material) && z > 1 ? 3 : 0;
}

/// Loads a car and ties every point of it to the lattice [cage] of the simulation.
export async function loadCar(url, cage, spec){
  const {scene, parser} = await loader.loadAsync(url); scene.updateMatrixWorld(true);
  const ends = spec.wheels.map(w => w[1]), middle = (Math.max(...ends) + Math.min(...ends))/2;
  const seat = new THREE.Matrix4().makeRotationY(Math.PI).setPosition(0, cage.groundZ, -middle), binder = new Binder(cage.rest, cage.cells);
  const groups = new Map(), wheels = {}, pivots = {}, panes = {}, skin = [], p = new V(), n = new V(), boxes = {};
  const known = n => n in NODES || PARTS.includes(n) || WINDOWS.includes(n) || /^(wheel|caliper)_F[LR]$/.test(n) || n === 'steering_wheel';
  const nodeOf = o => { for (; o; o = o.parent){ const name = parser.json.nodes[parser.associations.get(o)?.nodes]?.name; if (name && known(name)) return {name, matrixWorld: o.matrixWorld}; } };
  const meshes = []; scene.traverse(o => { if (o.isMesh) meshes.push([o, nodeOf(o)]); });
  for (const [mesh, node] of meshes) if (node) (boxes[node.name] ||= new THREE.Box3()).expandByObject(mesh, true);
  const rear = boxes.windscreen_r?.getCenter(new V()), tailgate = rear && boxes.boot && boxes.boot.containsPoint(rear);
  for (const [mesh, node] of meshes){
    if (!node) continue;
    const g = mesh.geometry, count = g.attributes.position.count, name = node.name, normalM = new THREE.Matrix3();
    const position = new Float32Array(count*3), normal = new Float32Array(count*3), copy = k => { const a = g.attributes[k], o = new Float32Array(count*2); if (a) for (let i = 0; i < count; i++){ o[i*2] = a.getX(i); o[i*2 + 1] = a.getY(i); } return o; };
    if (/^(wheel|caliper)/.test(name)){
      const at = boxes['wheel_' + name.slice(-2)].getCenter(new V()), M = new THREE.Matrix4().makeRotationY(Math.PI).multiply(new THREE.Matrix4().makeTranslation(-at.x, -at.y, -at.z)).multiply(mesh.matrixWorld);
      const own = g.clone(); own.setAttribute('position', new THREE.BufferAttribute(position, 3)); own.setAttribute('normal', new THREE.BufferAttribute(normal, 3)); normalM.getNormalMatrix(M);
      for (let i = 0; i < count; i++){ p.fromBufferAttribute(g.attributes.position, i).applyMatrix4(M).toArray(position, i*3); n.fromBufferAttribute(g.attributes.normal, i).applyMatrix3(normalM).normalize().toArray(normal, i*3); }
      (wheels[name] ||= []).push([own, mesh.material]); continue;
    }
    const part = NODES[name] || (name === 'windscreen_r' && tailgate ? 'boot' : PARTS.includes(name) ? name : 'body'), pane = WINDOWS.indexOf(name) + 1, M = seat.clone().multiply(mesh.matrixWorld);
    if (!pivots[part] && NODES[name] !== undefined && !pane || name === 'bonnet' || name === 'boot') pivots[part] ||= new V().setFromMatrixPosition(seat.clone().multiply(node.matrixWorld));
    normalM.getNormalMatrix(M);
    for (let i = 0; i < count; i++){ p.fromBufferAttribute(g.attributes.position, i).applyMatrix4(M).toArray(position, i*3); n.fromBufferAttribute(g.attributes.normal, i).applyMatrix3(normalM).normalize().toArray(normal, i*3); }
    const piece = split({position, normal, uv: copy('uv'), uv1: copy('uv1'), index: g.index.array, count}, 0.09), k = PARTS.indexOf(part);
    piece.bind = new Float32Array(piece.count*4); piece.ids = new Uint8Array(piece.count*4);
    for (let i = 0; i < piece.count; i++){
      const [x, y, z] = piece.position.subarray(i*3, i*3 + 3), lamp = lampOf(mesh.material.name, part, z);
      piece.bind.set(binder.find(x, -z, y).slice(0, 4), i*4); piece.ids.set([k, pane, lamp === 3 && x > 0 ? 4 : lamp, 0], i*4);
    }
    if (!groups.has(mesh.material)) groups.set(mesh.material, []); groups.get(mesh.material).push(piece);
    if (pane && mesh.material.name.startsWith('glass')) (panes[pane] ||= []).push(piece);
    if (mesh.material.name === 'paint') skin.push(...sample(piece, 150, true));
  }
  const parts = [...groups].map(([material, list]) => ({material, geometry: join(list)}));
  const lenses = {}; for (const {material, geometry} of parts) if (/^glass_(head|tail)light/.test(material.name)) for (let l = 1; l < LAMPS; l++) (lenses[l] ||= []).push(...sampleWhere(geometry, l));
  return {parts, wheels, pivots, skin, panes: Object.fromEntries(Object.entries(panes).map(([k, l]) => [k, paneOf(l)])), lenses, middle};
}

// Cuts every edge longer than [most] in half until none is left. A flat door drawn with two triangles could not bend.
function split(piece, most){
  const at = {position: 3, normal: 3, uv: 2, uv1: 2}, data = Object.fromEntries(Object.keys(at).map(k => [k, Array.from(piece[k])])); let index = Array.from(piece.index);
  const P = data.position, long = (a, b) => Math.hypot(P[a*3] - P[b*3], P[a*3 + 1] - P[b*3 + 1], P[a*3 + 2] - P[b*3 + 2]) > most;
  for (let round = 0; round < 6; round++){
    const halves = new Map(), out = []; let count = P.length/3;
    const half = (a, b) => {
      if (!long(a, b)) return -1; const key = Math.min(a, b)*2**24 + Math.max(a, b); if (halves.has(key)) return halves.get(key);
      for (const [k, s] of Object.entries(at)) for (let i = 0; i < s; i++) data[k].push((data[k][a*s + i] + data[k][b*s + i])/2);
      halves.set(key, count); return count++;
    };
    for (let t = 0; t < index.length; t += 3){
      let [a, b, c] = [index[t], index[t + 1], index[t + 2]], [x, y, z] = [half(a, b), half(b, c), half(c, a)]; const cut = (x >= 0) + (y >= 0) + (z >= 0);
      if (cut === 0){ out.push(a, b, c); continue; }
      if (cut === 3){ out.push(a, x, z, x, b, y, z, y, c, x, y, z); continue; }
      while (cut === 1 ? x < 0 : z >= 0) [a, b, c, x, y, z] = [b, c, a, y, z, x];
      if (cut === 1) out.push(a, x, c, x, b, c); else out.push(x, b, y, a, x, y, a, y, c);
    }
    index = out; if (!halves.size) break;
  }
  const N = data.normal; for (let i = 0; i < N.length; i += 3){ const l = Math.hypot(N[i], N[i + 1], N[i + 2]) || 1; N[i] /= l; N[i + 1] /= l; N[i + 2] /= l; }
  return {...Object.fromEntries(Object.entries(data).map(([k, v]) => [k, new Float32Array(v)])), index: new Uint32Array(index), count: P.length/3};
}

function join(list){
  const g = new THREE.BufferGeometry(), all = list.reduce((a, l) => a + l.count, 0), size = {position: 3, normal: 3, uv: 2, uv1: 2, bind: 4, ids: 4};
  for (const [k, s] of Object.entries(size)){ const a = new (k === 'ids' ? Uint8Array : Float32Array)(all*s); let at = 0; for (const l of list){ a.set(l[k], at); at += l[k].length; } g.setAttribute(k, new THREE.BufferAttribute(a, s)); }
  const index = new Uint32Array(list.reduce((a, l) => a + l.index.length, 0)); let at = 0, base = 0;
  for (const l of list){ for (let i = 0; i < l.index.length; i++) index[at + i] = l.index[i] + base; at += l.index.length; base += l.count; }
  g.setIndex(new THREE.BufferAttribute(index, 1)); return g;
}

function sample(piece, perArea, outside){
  const {position: P, normal: N, bind, index} = piece, at = i => new V(P[i*3], P[i*3 + 1], P[i*3 + 2]), out = []; let owed = 0;
  for (let t = 0; t < index.length; t += 3){
    const [a, b, c] = [index[t], index[t + 1], index[t + 2]], A = at(a), B = at(b), C = at(c), area = B.clone().sub(A).cross(C.clone().sub(A)).length()/2;
    for (owed += area*perArea; owed > 1; owed--){
      let u = Math.random(), v = Math.random(); if (u + v > 1){ u = 1 - u; v = 1 - v; } const w = 1 - u - v, normal = new V(N[a*3], N[a*3 + 1], N[a*3 + 2]), rest = A.clone().multiplyScalar(w).addScaledVector(B, u).addScaledVector(C, v);
      if (outside && (normal.y < -0.5 || rest.x*normal.x + rest.z*0.45*normal.z + (rest.y + 0.2)*normal.y <= 0)) continue;
      const same = bind[a*4] === bind[b*4] && bind[a*4] === bind[c*4];
      out.push({rest, normal, area, bind: same ? [bind[a*4], ...[1, 2, 3].map(k => bind[a*4 + k]*w + bind[b*4 + k]*u + bind[c*4 + k]*v)] : Array.from(bind.slice(a*4, a*4 + 4))});
    }
  }
  return out;
}
function paneOf(list){
  let area = 0; const face = new V(), e = new V(), f = new V(), points = [];
  for (const l of list){
    const at = i => new V(l.position[i*3], l.position[i*3 + 1], l.position[i*3 + 2]);
    for (let t = 0; t < l.index.length; t += 3){ const A = at(l.index[t]); e.copy(at(l.index[t + 1])).sub(A); f.copy(at(l.index[t + 2])).sub(A); const c = e.clone().cross(f); area += c.length()/2; face.add(c); }
    points.push(...sample(l, 160, false).map(s => s.bind));
  }
  return {points, area, normal: face.normalize()};
}
function sampleWhere(g, lamp){
  const {ids, bind} = g.attributes, all = []; for (let i = 0; i < ids.count; i++) if (ids.array[i*4 + 2] === lamp) all.push(i);
  return all.filter((_, i) => i % Math.max(1, Math.floor(all.length/7)) === 0).map(i => Array.from(bind.array.slice(i*4, i*4 + 4)));
}

export class CarView {
  constructor(which, model, cage, folds, paint){
    this.which = which; this.model = model; this.cage = cage;
    this.nodes = new Float32Array(cage.rest); this.table = new Float32Array(cage.cells.length*16*4);
    this.tex = new THREE.DataTexture(this.table, 16, cage.cells.length, THREE.RGBAFormat, THREE.FloatType);
    this.partM = PARTS.map(() => new THREE.Matrix4());
    this.u = {cageTex: {value: this.tex}, partM: {value: this.partM}, foldTex: {value: folds}, scarTex: {value: null}, paneState: {value: new Float32Array(WINDOWS.length + 1)}, lampLight: {value: new Float32Array(LAMPS)}};
    this.root = new THREE.Group(); this.root.matrixAutoUpdate = false;
    this.materials = []; const shadow = shadowOf(this.u), glasses = [];
    for (const {material, geometry} of model.parts){
      const kind = material.name.startsWith('glass') ? 'glass' : material.name.startsWith('light') ? 'light' : material.name === 'paint' ? 'paint' : 'plain';
      if (kind === 'glass'){
        if (!glasses.length) glasses.push(new THREE.MeshStandardMaterial({roughness: 0.03, metalness: 0, transparent: true, depthWrite: false, blending: THREE.CustomBlending, blendSrc: THREE.OneFactor, blendDst: THREE.OneMinusSrcAlphaFactor}));
        material.userData.pane = glasses[0];
      }
      const m = bent(material.userData.pane || material, this.u, kind); if (kind === 'paint') this.coat = m; this.materials.push(m);
      const mesh = new THREE.Mesh(geometry, m); mesh.frustumCulled = false; mesh.castShadow = kind !== 'glass'; mesh.receiveShadow = true; mesh.customDepthMaterial = shadow; mesh.renderOrder = kind === 'glass' ? 5 : 0; this.root.add(mesh);
    }
    this.setPaint(paint);
    this.wheels = [0, 1, 2, 3].map(() => { const w = {group: new THREE.Group(), spin: new THREE.Group(), still: new THREE.Group(), turned: 0}; w.group.matrixAutoUpdate = w.spin.matrixAutoUpdate = false; w.group.add(w.spin, w.still); this.root.add(w.group); return w; });
  }
  setPaint([r, g, b, metal, rough]){ this.paint = [r, g, b]; if (!this.coat) return; this.coat.color.setRGB(r, g, b); this.coat.metalness = metal; this.coat.roughness = rough; }
  dispose(){ this.root.removeFromParent(); this.tex.dispose(); this.lattice?.geometry.dispose(); for (const m of this.materials) m.dispose(); }
  reset(){
    this.revision = -1; this.fresh = true; this.u.paneState.value.fill(0); this.broken = {};
    for (const w of this.wheels) w.turned = Math.random()*6;
  }
  showLattice(on){
    if (!this.lattice){
      this.lattice = new THREE.LineSegments(new THREE.BufferGeometry(), new THREE.LineBasicMaterial({color: 0x7fe3ff, transparent: true, opacity: 0.9, depthTest: false})); this.lattice.frustumCulled = false; this.lattice.renderOrder = 9; this.root.add(this.lattice);
      const seen = new Set(); this.edges = [];
      for (const c of this.cage.cells) for (let k = 0; k < 8; k++) for (const bit of [1, 2, 4]){ if (k & bit) continue; const a = c[k], b = c[k | bit], key = Math.min(a, b)*4096 + Math.max(a, b); if (!seen.has(key)){ seen.add(key); this.edges.push(a, b); } }
    }
    this.lattice.visible = on; this.revision = -1;
  }
  refresh(){
    const x = this.nodes, r = this.cage.rest, t = this.table; x.set(simNodes(this.which));
    this.cage.cells.forEach((cell, c) => { for (let k = 0; k < 8; k++){ const n = cell[k]*3, a = (c*16 + k)*4, b = a + 32; t[a] = r[n]; t[a + 1] = r[n + 2]; t[a + 2] = -r[n + 1]; t[b] = x[n]; t[b + 1] = x[n + 2]; t[b + 2] = -x[n + 1]; } });
    this.tex.needsUpdate = true;
    if (this.lattice?.visible){ const p = new Float32Array(this.edges.length*3); this.edges.forEach((n, i) => p.set(toView(x[n*3], x[n*3 + 1], x[n*3 + 2]), i*3)); this.lattice.geometry.setAttribute('position', new THREE.BufferAttribute(p, 3)); }
  }
  place(b, nodes = this.nodes, out = [0, 0, 0]){
    const cell = this.cage.cells[b[0]]; let x = 0, y = 0, z = 0;
    for (let k = 0; k < 8; k++){ const f = (k & 4 ? b[1] : 1 - b[1])*(k & 2 ? b[2] : 1 - b[2])*(k & 1 ? b[3] : 1 - b[3]), n = cell[k]*3; x += nodes[n]*f; y += nodes[n + 1]*f; z += nodes[n + 2]*f; }
    out[0] = x; out[1] = z; out[2] = -y; return out;
  }
  squeezed(b){
    const cell = this.cage.cells[b[0]], u = b.slice(1), at = new THREE.Matrix3(), was = new THREE.Matrix3(); at.elements.fill(0); was.elements.fill(0);
    for (let k = 0; k < 8; k++){
      const h = [k & 4, k & 2, k & 1], w = h.map((v, i) => v ? u[i] : 1 - u[i]), g = [(h[0] ? 1 : -1)*w[1]*w[2], w[0]*(h[1] ? 1 : -1)*w[2], w[0]*w[1]*(h[2] ? 1 : -1)], n = cell[k]*3;
      for (let j = 0; j < 3; j++) for (let i = 0; i < 3; i++){ at.elements[j*3 + i] += this.nodes[n + i]*g[j]; was.elements[j*3 + i] += this.cage.rest[n + i]*g[j]; }
    }
    return Math.abs(at.determinant()/was.determinant() - 1);
  }
  shiftAt(p){
    const o = new V(), r = this.cage.rest, x = this.nodes; let sum = 0;
    for (let n = 0; n < r.length; n += 3){ const w = 1/(0.02 + (r[n] - p.x)**2 + (r[n + 2] - p.y)**2 + (r[n + 1] + p.z)**2)**2; o.x += w*(x[n] - r[n]); o.y += w*(x[n + 2] - r[n + 2]); o.z -= w*(x[n + 1] - r[n + 1]); sum += w; }
    return o.divideScalar(sum);
  }
  update(pose, dt){
    this.pose = pose; const w = pose.wreck, q = turnOf(pose.rot), com = new V(...toView(...this.cage.com)).applyQuaternion(q);
    this.root.matrix.compose(new V(...toView(pose.x, pose.y, pose.z)).sub(com), q, new V(1, 1, 1)); this.root.updateMatrixWorld(true);
    const moved = this.revision !== w.revision; if (moved){ this.revision = w.revision; this.refresh(); }
    const inv = this.root.matrix.clone().invert();
    PARTS.forEach((name, i) => {
      const M = this.partM[i].identity(), loose = pose.panels.find(p => p.name === name);
      if (loose){
        const r = turnOf(loose.turn), T = new V(...toView(...loose.to)).sub(new V(...toView(...loose.from)).applyQuaternion(r)); M.compose(T, r, new V(1, 1, 1)); if (loose.fallen) M.premultiply(inv); return;
      }
      const d = this.cage.doors.indexOf(name), angle = d < 0 ? 0 : w.doors[d], hinge = this.model.pivots[name]; if (!(Math.abs(angle) > 0.002) || !hinge) return;
      const lid = name === 'bonnet' || name === 'boot', sign = name === 'bonnet' ? 1 : name === 'boot' ? -1 : name.includes('dside') ? 1 : -1, at = hinge.clone().add(this.shiftAt(hinge));
      M.makeRotationAxis(lid ? new V(1, 0, 0) : new V(0, 1, 0), sign*angle); const o = at.clone().applyMatrix4(M); M.setPosition(at.sub(o));
    });
    for (const [name, holder] of Object.entries(HOLDER)) if (!pose.panels.some(p => p.name === name)) this.partM[PARTS.indexOf(name)].copy(this.partM[PARTS.indexOf(holder)]);
    pose.wheels.forEach((k, i) => {
      const W = this.wheels[i], left = k.hub[0] < 0; this.fit(W, left); W.turned += k.spin*dt; W.group.visible = !k.gone; if (k.gone) return;
      W.group.matrix.makeTranslation(...toView(...k.hub)).multiply(new THREE.Matrix4().makeRotationY(-k.steer)).multiply(new THREE.Matrix4().makeRotationZ((left ? -1 : 1)*k.camber)); W.spin.matrix.makeRotationX(-W.turned); W.group.matrixWorldNeedsUpdate = true;
    });
    for (const l of pose.loose){
      const W = this.wheels[l.index]; W.group.visible = true;
      W.group.matrix.makeTranslation(...toView(...l.at)).multiply(new THREE.Matrix4().makeRotationY(-l.heading)).multiply(new THREE.Matrix4().makeRotationZ(-l.lean)).premultiply(inv); W.spin.matrix.makeRotationX(-l.turned); W.group.matrixWorldNeedsUpdate = true;
    }
    this.breaks(w, moved); this.fresh = false;
  }
  fit(W, left){
    if (W.spin.children.length) return; const end = left ? 'L' : 'R';
    for (const [name, to] of [['wheel_F' + end, W.spin], ['caliper_F' + end, W.still]]) for (const [g, m] of this.model.wheels[name] || []){ const mesh = new THREE.Mesh(g, m); mesh.castShadow = mesh.receiveShadow = true; mesh.frustumCulled = false; to.add(mesh); }
  }
  breaks(w, moved){
    WINDOWS.forEach((name, i) => {
      const k = this.cage.windows.indexOf(name), s = k < 0 ? 'intact' : w.glass[k], now = s === 'destroyed' ? 2 : s === 'damaged' ? 1 : 0, pane = this.model.panes[i + 1], state = this.u.paneState.value;
      if (now === 2 && state[i + 1] < 2 && pane && !this.fresh) this.onShatter?.({points: pane.points.map(b => this.toWorld(b)), area: pane.area, normal: pane.normal.clone().transformDirection(this.root.matrix)});
      state[i + 1] = now;
    });
    if (moved) for (const [lamp, points] of Object.entries(this.model.lenses)) if (!this.broken[lamp] && points.some(b => this.squeezed(b) > 0.14)){ this.broken[lamp] = true; if (!this.fresh) this.onLens?.(+lamp, this.toWorld(points[0])); }
  }
  toWorld(b){ return new V(...this.place(b)).applyMatrix4(this.root.matrix); }
  lamps(front, brake){ for (let i = 1; i < LAMPS; i++) this.u.lampLight.value[i] = this.broken[i] ? -1 : i > 2 ? (brake ? 2.2 : front ? 0.35 : 0.06) : front ? 0.5 : 0.04; }
}
