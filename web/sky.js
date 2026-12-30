import * as THREE from 'three';

/// The picture of the sky holds a quarter of the light, so that bright clouds fit in 8 bits.
export const SKY_SCALE = 4;
export const SUN = new THREE.Vector3(-0.60, 0.62, 0.36).normalize();

const FRAG = `varying vec2 vUv; uniform vec3 sun;
float h(vec2 p){ return fract(sin(dot(p, vec2(127.1, 311.7)))*43758.5453); }
float n(vec2 p){ vec2 i = floor(p), f = fract(p); f = f*f*f*(f*(f*6.0 - 15.0) + 10.0); return mix(mix(h(i), h(i + vec2(1, 0)), f.x), mix(h(i + vec2(0, 1)), h(i + 1.0), f.x), f.y); }
const mat2 T = mat2(0.80, 0.60, -0.60, 0.80);
float fbm(vec2 p){ float s = 0.0, a = 0.5; for (int i = 0; i < 7; i++){ s += a*n(p); p = T*p*2.03 + 17.3; a *= 0.5; } return s; }
float ring(float a, float k, float seed){ return fbm(vec2(cos(a), sin(a))*k + seed); }
float cover(vec2 p){ float big = fbm(p*0.55 + 4.0), fine = fbm(p*1.9 + vec2(big*1.6)); return smoothstep(0.575, 0.74, big*0.74 + fine*0.42); }
void main(){
  float a = (vUv.x - 0.5)*6.2831853, e = (vUv.y - 0.5)*3.1415927;
  vec3 d = vec3(cos(e)*cos(a), sin(e), cos(e)*sin(a));
  float up = max(d.y, 0.0), m = max(dot(d, sun), 0.0);
  vec3 haze = vec3(0.50, 0.70, 0.95), sky = mix(haze, vec3(0.035, 0.15, 0.52), 1.0 - exp(-3.6*pow(up, 0.80)));
  sky += vec3(1.0, 0.86, 0.66)*(0.30*pow(m, 10.0) + 0.6*pow(m, 220.0)) + vec3(1.0, 0.95, 0.85)*1.6*smoothstep(0.99985, 0.99993, m);
  if (d.y > 0.01){
    vec2 p = d.xz/(d.y + 0.10)*0.85; float c = cover(p), lit = cover(p + normalize(sun.xz)*0.10);
    vec3 cloud = mix(vec3(0.56, 0.65, 0.80), vec3(1.75, 1.72, 1.66), clamp(1.0 - 0.85*lit*c + 0.15*(1.0 - c), 0.0, 1.0)) + vec3(1.0, 0.9, 0.7)*0.5*pow(m, 14.0)*(1.0 - c);
    sky = mix(sky, cloud, c*0.94*smoothstep(0.015, 0.16, d.y));
  }
  float far = 0.020 + 0.055*ring(a, 2.2, 9.0), near = 0.006 + 0.020*ring(a, 5.0, 31.0) + 0.006*ring(a, 90.0, 3.0), px = 0.0012;
  sky = mix(sky, mix(haze*0.86, vec3(0.20, 0.30, 0.34), 0.45 + 0.2*n(vec2(a*40.0, e*160.0))), smoothstep(far + px, far - px, e));
  sky = mix(sky, mix(vec3(0.055, 0.085, 0.040), haze*0.8, 0.26)*(0.75 + 0.5*n(vec2(a*260.0, e*420.0))), smoothstep(near + px, near - px, e));
  vec3 land = mix(vec3(0.115, 0.145, 0.060), haze*0.72, exp(-max(-e, 0.0)*26.0)*0.30); land = mix(land, vec3(0.17, 0.165, 0.155), smoothstep(0.12, 0.5, -e));
  sky = mix(sky, land, smoothstep(0.0005, -0.0005, e));
  gl_FragColor = vec4(sky/${SKY_SCALE.toFixed(1)}, 1.0);
}`;

/// Draws a day with some clouds once, for the background and for what the car reflects.
export function makeSky(renderer, scene, wide){
  const t = new THREE.WebGLRenderTarget(wide, wide/2, {type: THREE.UnsignedByteType, colorSpace: THREE.SRGBColorSpace, minFilter: THREE.LinearFilter, magFilter: THREE.LinearFilter, depthBuffer: false}), map = t.texture;
  map.mapping = THREE.EquirectangularReflectionMapping; map.wrapS = THREE.RepeatWrapping;
  const quad = new THREE.Mesh(new THREE.PlaneGeometry(2, 2), new THREE.ShaderMaterial({uniforms: {sun: {value: SUN}}, depthTest: false, depthWrite: false, vertexShader: 'varying vec2 vUv; void main(){ vUv = uv; gl_Position = vec4(position.xy, 0.0, 1.0); }', fragmentShader: FRAG})); quad.frustumCulled = false;
  const stage = new THREE.Scene(); stage.add(quad); renderer.setRenderTarget(t); renderer.render(stage, new THREE.Camera()); renderer.setRenderTarget(null); quad.geometry.dispose(); quad.material.dispose();
  scene.background = scene.environment = map; scene.backgroundIntensity = SKY_SCALE; return map;
}
