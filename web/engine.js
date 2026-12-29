import * as THREE from 'three';
import {RoundedBoxGeometry} from 'three/addons/geometries/RoundedBoxGeometry.js';

const V = THREE.Vector3, paint = (name, color, metalness, roughness) => { const m = new THREE.MeshStandardMaterial({color, metalness, roughness}); m.name = name; return m; };
const LOOKS = {
  cast: paint('engine_cast', 0x77797a, 0.85, 0.5), dark: paint('engine_dark', 0x111213, 0, 0.55), rubber: paint('engine_rubber', 0x090909, 0, 0.8), steel: paint('engine_steel', 0x9a9a98, 1, 0.35),
  tank: paint('engine_tank', 0xb9b8a8, 0, 0.4), yellow: paint('engine_yellow', 0xc79a12, 0, 0.45), red: paint('engine_red', 0x9c1410, 0, 0.45), fins: paint('engine_fins', 0x2a2c2d, 0.6, 0.6), rail: paint('engine_rail', 0x3c3e40, 0.5, 0.55),
};
const box = (x, y, z, w, h, d, r = 0.012, k = 2) => new RoundedBoxGeometry(w, h, d, k, Math.min(r, w/2.1, h/2.1, d/2.1)).translate(x, y, z);
const drum = (x, y, z, r, l, axis = 'y', r2 = r, n = 24) => { const g = new THREE.CylinderGeometry(r, r2, l, n, 1); if (axis === 'x') g.rotateZ(Math.PI/2); if (axis === 'z') g.rotateX(Math.PI/2); return g.translate(x, y, z); };
const hose = (r, ...points) => new THREE.TubeGeometry(new THREE.CatmullRomCurve3(points.map(p => new V(...p))), points.length*7, r, 9);

/// What fills the space under the bonnet, in the frame of the picture. The engine is stiff, the rest bends with the body.
/// [lid] tells how high the bonnet is at a place, [wide] is half the width of the car, [front] its nose.
export function engineBay({middle: [mx, my, mz], half: [hx, hy, hz], lid, wide, front, axle}){
  const out = [], add = (look, stiff, ...list) => { for (const g of list) out.push({material: LOOKS[look], geometry: g.index ? g : g, stiff}); };
  const x = mx, z = -my, top = Math.min(lid(0, z - 0.2), lid(0, z + 0.2)) - 0.07, y = Math.min(mz + hz, top) - hz;
  add('cast', true, box(x, y - 0.10, z, hx*1.7, hz*1.3, hy*1.3, 0.03), box(x, y + 0.10, z + 0.01, hx*1.8, 0.09, hy*1.0, 0.02), drum(x + hx*0.72, y - 0.02, z - hy*0.85, 0.075, 0.13, 'x'));
  add('dark', true, box(x, y + hz - 0.075, z, hx*1.62, 0.085, hy*1.15, 0.035, 4), ...[-1, 0, 1].map(k => box(x + k*hx*0.42, y + hz - 0.028, z, 0.03, 0.02, hy*0.95, 0.008)), box(x - hx*0.75, y - 0.04, z + hy*0.8, 0.16, 0.18, 0.14, 0.03));
  add('steel', true, ...[0, 1, 2, 3].map(k => drum(x - hx*0.93 + k*0.004, y + 0.09 - k*0.075, z - hy*0.55 + (k % 2)*0.16, 0.055 - k*0.005, 0.03, 'x')), ...[0, 1, 2, 3].map(k => hose(0.019, [x + (k - 1.5)*hx*0.42, y + 0.09, z + hy*0.5], [x + (k - 1.5)*hx*0.42, y + 0.05, z + hy*0.95], [x + (k - 1.5)*hx*0.34, y - 0.12, z + hy*1.05])));
  add('yellow', true, drum(x + hx*0.45, y + hz - 0.02, z + hy*0.15, 0.03, 0.03));
  add('rubber', true, hose(0.012, [x - hx*0.95, y + 0.14, z - hy*0.55], [x - hx*0.97, y + 0.05, z - hy*0.1], [x - hx*0.97, y - 0.13, z + hy*0.2], [x - hx*0.96, y - 0.02, z - hy*0.75], [x - hx*0.95, y + 0.14, z - hy*0.55]));
  const cold = front + 0.27, tall = Math.min(0.42, lid(0, cold) - 0.08 - (y - hz)), low = lid(0, cold) - 0.08 - tall/2;
  add('fins', false, box(0, low, cold, wide*1.05, tall*0.92, 0.035, 0.004), ...Array.from({length: 9}, (_, k) => box(0, low + (k - 4)*tall*0.1, cold - 0.02, wide*1.02, 0.006, 0.012, 0.001, 1)));
  add('dark', false, box(0, low + tall/2, cold, wide*1.12, 0.05, 0.06), box(-wide*0.55, low, cold, 0.05, tall, 0.06), box(wide*0.55, low, cold, 0.05, tall, 0.06), new THREE.TorusGeometry(tall*0.4, 0.014, 8, 40).translate(-wide*0.25, low, cold + 0.05), new THREE.TorusGeometry(tall*0.4, 0.014, 8, 40).translate(wide*0.25, low, cold + 0.05),
    ...[-1, 1].flatMap(s => Array.from({length: 7}, (_, k) => box(0, tall*0.2, 0, 0.05, tall*0.38, 0.006, 0.002, 1).rotateZ(k*Math.PI*2/7).translate(s*wide*0.25, low, cold + 0.045))));
  const side = wide*0.62, back = z + hy + 0.05;
  for (const s of [-1, 1]){
    const h = lid(s*side, axle) - 0.10; add('rail', false, drum(s*side, h - 0.16, axle, 0.085, 0.32, 'y', 0.12), box(s*wide*0.52, my*0 + y - hz*0.9, (front + 0.2 + back)/2, 0.07, 0.11, Math.abs(back - front) - 0.2, 0.01)); add('steel', false, drum(s*side, h + 0.005, axle, 0.022, 0.03), ...[0, 1, 2].map(k => drum(s*side + Math.cos(k*2.1)*0.055, h + 0.004, axle + Math.sin(k*2.1)*0.055, 0.009, 0.02, 'y', 0.009, 6)));
  }
  const bx = -wide*0.6, bz = Math.min(back, axle + 0.36), bh = lid(bx, bz) - 0.09;
  add('dark', false, box(bx, bh - 0.09, bz, 0.17, 0.18, 0.25, 0.01), box(-bx*0.98, lid(-bx, z - hy - 0.12) - 0.16, z - hy - 0.12, 0.2, 0.16, 0.2, 0.03)); add('red', false, drum(bx - 0.04, bh + 0.008, bz - 0.08, 0.013, 0.025)); add('steel', false, drum(bx + 0.04, bh + 0.008, bz + 0.08, 0.013, 0.025));
  add('tank', false, box(-bx, lid(-bx, back) - 0.17, back, 0.15, 0.15, 0.17, 0.04, 3)); add('yellow', false, drum(-bx, lid(-bx, back) - 0.08, back, 0.03, 0.035));
  add('rubber', false, hose(0.024, [wide*0.3, low + tall*0.4, cold + 0.02], [wide*0.32, low + tall*0.35, z - hy*0.9], [x + hx*0.6, y + 0.1, z - hy*0.5]), hose(0.03, [-bx*0.9, lid(-bx, z - hy) - 0.12, z - hy - 0.05], [wide*0.4, y + 0.12, z - 0.02], [x + hx*0.7, y + 0.1, z + hy*0.4]), hose(0.008, [bx - 0.04, bh + 0.02, bz - 0.08], [bx + 0.18, bh + 0.02, bz - 0.12], [x - hx*0.7, y + 0.12, z]), hose(0.009, [-wide*0.55, y + 0.06, back + 0.06], [0, y + 0.13, back + 0.08], [wide*0.55, y + 0.06, back + 0.05]));
  return out;
}
