import * as THREE from 'three';

const VERT_PARS = `#include <common>
uniform highp sampler2D pieces;
uniform mat4 rootM, partIn;
attribute vec3 piece;
varying float vEdge, vShows;
varying vec3 vWhole;
void pieceAt(out mat3 R, out vec3 t, out bool free){
  int i = int(piece.x + 0.5); vec4 a = texelFetch(pieces, ivec2(0, i), 0), b = texelFetch(pieces, ivec2(1, i), 0), c = texelFetch(pieces, ivec2(2, i), 0);
  R = mat3(a.x, c.x, -b.x, a.y, c.y, -b.y, a.z, c.z, -b.z); t = vec3(a.w, c.w, -b.w); free = texelFetch(pieces, ivec2(3, i), 0).x > 0.5;
}`;
const VERT_NORMAL = `
mat3 pieceR; vec3 pieceT; bool pieceFree; pieceAt(pieceR, pieceT, pieceFree);
mat4 holder = pieceFree ? mat4(1.0) : rootM*partIn;
vec3 tilt = fract(sin((piece.x + 1.0)*vec3(12.9898, 78.233, 37.719))*43758.5453) - 0.5;
vec3 objectNormal = mat3(holder)*(pieceR*normalize(normal + tilt*0.07));
vEdge = piece.y; vShows = piece.z; vWhole = position;`;
const FRAG_PARS = `#include <common>
uniform float film;
varying float vEdge, vShows;
varying vec3 vWhole;
vec2 grainAt(vec2 p){ return fract(sin(vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3))))*43758.5453); }
float grains(vec2 p, float w){
  vec2 i = floor(p), f = fract(p); float a = 9.0, b = 9.0;
  for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++){ vec2 g = vec2(x, y), r = g + grainAt(i + g) - f; float d = length(r); if (d < a){ b = a; a = d; } else b = min(b, d); }
  return 1.0 - smoothstep(0.0, w, b - a);
}`;
// Light gets caught in a crack, so it shows white however thin it is. Hardened glass is full of cracks a few millimetres apart.
const TINT = `#include <map_fragment>
float px = max(length(fwidth(vWhole)), 1e-5), wall = vEdge < -0.5 ? 1.0 : 0.0;
float crack = wall > 0.5 ? 0.0 : (1.0 - smoothstep(0.0, max(0.0008, px*0.8), vEdge))*min(1.0, 0.35 + 0.0016/px)*vShows;
float craze = 0.0;
if (film < 0.5 && wall < 0.5){ vec2 g = abs(vWhole.x) > 0.6 ? vWhole.yz : vWhole.xy*vec2(1.0, 1.6); craze = mix(grains(g*85.0, 0.12 + px*85.0)*0.55, 0.30, smoothstep(0.002, 0.007, px)); }
float white = max(max(crack*(film > 0.5 ? 0.75 : 0.6), craze), wall*0.5*vShows);
vec3 tint = mix(vec3(0.010, 0.013, 0.012), vec3(0.60, 0.67, 0.65), white); float veil = mix(film > 0.5 ? 0.30 : 0.34, 0.93, white);
diffuseColor = vec4(tint, 1.0);`;
const END = `
vec3 shine = (outgoingLight - totalDiffuse)*0.75;
float rim = 0.04 + 0.96*pow(1.0 - clamp(abs(dot(normalize(vViewPosition), normal)), 0.0, 1.0), 5.0);
gl_FragColor = vec4(totalDiffuse*veil + shine, clamp(veil + rim*(1.0 - veil), 0.0, 1.0));`;

function broken(uniforms){
  const m = new THREE.MeshStandardMaterial({roughness: 0.04, metalness: 0, transparent: true, depthWrite: false, side: THREE.DoubleSide, blending: THREE.CustomBlending, blendSrc: THREE.OneFactor, blendDst: THREE.OneMinusSrcAlphaFactor});
  m.onBeforeCompile = s => {
    Object.assign(s.uniforms, uniforms);
    s.vertexShader = s.vertexShader.replace('#include <common>', VERT_PARS).replace('#include <beginnormal_vertex>', VERT_NORMAL)
      .replace('#include <begin_vertex>', 'vec3 transformed = (holder*vec4(pieceR*position + pieceT, 1.0)).xyz;');
    s.fragmentShader = s.fragmentShader.replace('#include <common>', FRAG_PARS).replace('#include <map_fragment>', TINT).replace('#include <opaque_fragment>', END);
  };
  m.customProgramCacheKey = () => 'broken-glass'; return m;
}

/// The windows of one car once they are in pieces.
export class BrokenGlass {
  constructor(scene, which, names, root, partOf){
    this.which = which; this.group = new THREE.Group(); scene.add(this.group);
    this.panes = names.map((name, i) => {
      const u = {pieces: {value: null}, rootM: {value: root}, partIn: {value: partOf(name)}, film: {value: name === 'windscreen' ? 1 : 0}}, mesh = new THREE.Mesh(new THREE.BufferGeometry(), broken(u));
      mesh.frustumCulled = false; mesh.receiveShadow = true; mesh.renderOrder = 6; this.group.add(mesh); const p = {name, i, u, mesh}; this.whole(p); return p;
    });
  }
  // An unbroken pane keeps one empty triangle, so its shader is ready before the first hit.
  whole(p){
    p.version = 0; p.revision = -1; this.shape(p, {position: new Float32Array(9), normal: new Float32Array(9).fill(1), piece: new Float32Array(9)}); this.rows(p, new Float32Array(16));
  }
  shape(p, {position, normal, piece}){
    p.mesh.geometry.dispose(); const g = p.mesh.geometry = new THREE.BufferGeometry();
    g.setAttribute('position', new THREE.BufferAttribute(position, 3)); g.setAttribute('normal', new THREE.BufferAttribute(normal, 3)); g.setAttribute('piece', new THREE.BufferAttribute(piece, 3));
  }
  rows(p, data){
    let t = p.u.pieces.value; if (!t || t.image.data.length !== data.length){ t?.dispose(); t = p.u.pieces.value = new THREE.DataTexture(new Float32Array(data.length), 4, data.length/16, THREE.RGBAFormat, THREE.FloatType); }
    t.image.data.set(data); t.needsUpdate = true;
  }
  update(state){
    for (const p of this.panes){
      const [version, revision] = state[p.i] || [0, 0];
      if (version !== p.version){ if (!version) this.whole(p); else this.shape(p, simShards(this.which, p.i)); p.version = version; }
      if (version && revision !== p.revision){ p.revision = revision; this.rows(p, simPieces(this.which, p.i)); }
    }
  }
  dispose(){ this.group.removeFromParent(); for (const p of this.panes){ p.mesh.geometry.dispose(); p.mesh.material.dispose(); p.u.pieces.value?.dispose(); } }
}
