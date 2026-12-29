'use strict';

const CAR_SHAPES = {
  muscle:  {belt: 0.69, cowl: 0.62, screen: 0.72, back: -0.62, rearGlass: 1.05, nose: 0.56, tail: 0.66, roofW: 0.70, chrome: true, doors: 1, spokes: 5},
  sedan:   {belt: 0.64, cowl: 0.50, screen: 0.80, back: -0.42, rearGlass: 0.72, nose: 0.50, tail: 0.63, roofW: 0.74, chrome: true, doors: 2, spokes: 10},
  sports:  {belt: 0.66, cowl: 0.42, screen: 0.90, back: -0.55, rearGlass: 0.95, nose: 0.46, tail: 0.68, roofW: 0.68, doors: 1, spokes: 7},
  super:   {belt: 0.62, cowl: 0.18, screen: 1.00, back: -0.60, rearGlass: 1.10, nose: 0.40, tail: 0.68, roofW: 0.62, doors: 1, spokes: 10},
  compact: {belt: 0.61, cowl: 0.38, screen: 0.72, back: -0.50, rearGlass: 0.35, nose: 0.50, tail: 0.60, roofW: 0.78, doors: 1, spokes: 7},
  suv:     {belt: 0.60, cowl: 0.50, screen: 0.62, back: -0.78, rearGlass: 0.25, nose: 0.52, tail: 0.58, roofW: 0.80, doors: 2, spokes: 6},
  van:     {belt: 0.52, cowl: 0.05, screen: 0.60, back: -0.95, rearGlass: 0.12, nose: 0.42, tail: 0.50, roofW: 0.86, doors: 1, spokes: 6}
};
const CAR_SHAPE_OF = {sport: 'sports', coupe: 'sports', sport_classic: 'muscle', off_road: 'suv', pickup: 'suv', military: 'suv', emergency: 'sedan'};

function curve(points){
  const p = points.slice().sort((a, b) => a[0] - b[0]).filter((q, i, all) => i === 0 || q[0] - all[i - 1][0] > 1e-6), n = p.length;
  const slope = p.map((_, i) => {
    if (i === 0 || i === n - 1) return 0;
    const a = (p[i][1] - p[i - 1][1])/(p[i][0] - p[i - 1][0]), b = (p[i + 1][1] - p[i][1])/(p[i + 1][0] - p[i][0]);
    return a*b <= 0 ? 0 : 2*a*b/(a + b);
  });
  return x => {
    if (x <= p[0][0]) return p[0][1];
    if (x >= p[n - 1][0]) return p[n - 1][1];
    let i = 0; while (x > p[i + 1][0]) i++;
    const h = p[i + 1][0] - p[i][0], t = (x - p[i][0])/h, t2 = t*t, t3 = t2*t;
    return (2*t3 - 3*t2 + 1)*p[i][1] + (t3 - 2*t2 + t)*h*slope[i] + (3*t2 - 2*t3)*p[i + 1][1] + (t3 - t2)*h*slope[i + 1];
  };
}

const unit = t => Math.max(0, Math.min(1, t));
function resample(line, count){
  const at = [0];
  for (let i = 1; i < line.length; i++) at.push(at[i - 1] + Math.hypot(line[i][0] - line[i - 1][0], line[i][1] - line[i - 1][1]));
  const total = at[at.length - 1] || 1, out = [];
  for (let k = 0, i = 0; k < count; k++){
    const want = total*k/(count - 1);
    while (i < line.length - 2 && at[i + 1] < want) i++;
    const t = Math.max(0, Math.min(1, (want - at[i])/Math.max(at[i + 1] - at[i], 1e-9)));
    out.push([line[i][0] + (line[i + 1][0] - line[i][0])*t, line[i][1] + (line[i + 1][1] - line[i][1])*t]);
  }
  return out;
}

class CageMap {
  constructor(cage, toLook){
    this.rest = []; for (let i = 0; i < cage.rest.length; i += 3) this.rest.push(toLook(cage.rest[i], cage.rest[i + 1], cage.rest[i + 2]));
    this.cells = cage.cells;
    this.mid = cage.cells.map(c => c.reduce((s, k) => v3.add(s, v3.sc(this.rest[k], 1/8)), [0, 0, 0]));
  }
  local(c, p){
    const q = this.cells[c].map(k => this.rest[k]), h = [0.5, 0.5, 0.5];
    for (let it = 0; it < 6; it++){
      const f = [-p[0], -p[1], -p[2]], J = [[0, 0, 0], [0, 0, 0], [0, 0, 0]];
      for (let k = 0; k < 8; k++){
        const s = [k & 1, k >> 1 & 1, k >> 2 & 1], w = s.map((b, i) => b ? h[i] : 1 - h[i]);
        for (let a = 0; a < 3; a++){
          f[a] += q[k][a]*w[0]*w[1]*w[2];
          for (let i = 0; i < 3; i++) J[i][a] += q[k][a]*(s[i] ? 1 : -1)*w[(i + 1) % 3]*w[(i + 2) % 3];
        }
      }
      const c12 = v3.cross(J[1], J[2]), det = v3.dot(J[0], c12); if (Math.abs(det) < 1e-9) break;
      h[0] -= v3.dot(f, c12)/det; h[1] -= v3.dot(f, v3.cross(J[2], J[0]))/det; h[2] -= v3.dot(f, v3.cross(J[0], J[1]))/det;
      for (let i = 0; i < 3; i++) h[i] = Math.max(-1, Math.min(2, h[i]));
    }
    return h;
  }
  find(p){
    const near = this.mid.map((m, i) => [Math.hypot(m[0] - p[0], m[1] - p[1], m[2] - p[2]), i]).sort((a, b) => a[0] - b[0]);
    let best = null, bad = 1e9;
    for (let k = 0; k < 6 && k < near.length; k++){
      const h = this.local(near[k][1], p), out = h.reduce((s, x) => s + Math.max(0, -x, x - 1), 0);
      if (out < bad - 1e-6){ bad = out; best = [near[k][1], h]; if (out < 1e-6) break; }
    }
    return best;
  }
  skin(pos, extra){
    const n = pos.length/3, out = new Float32Array(n*15);
    for (let i = 0; i < n; i++){
      const [c, h] = this.find([pos[i*3], pos[i*3 + 1], pos[i*3 + 2]]);
      for (let k = 0; k < 8; k++) out[i*15 + k] = this.cells[c][k];
      for (let k = 0; k < 3; k++) out[i*15 + 8 + k] = Math.max(-0.35, Math.min(1.35, h[k]));
      out[i*15 + 11] = 1;
      if (extra) out[i*15 + 12] = extra[i];
    }
    return out;
  }
}

function sheet(rows, extraRows){
  const nu = rows[0].length, pos = [], idx = [], extra = extraRows ? extraRows.flat() : null;
  for (const row of rows) for (const p of row) pos.push(p[0], p[1], p[2]);
  for (let j = 0; j < rows.length - 1; j++) for (let i = 0; i < nu - 1; i++){ const a = j*nu + i, b = a + 1, c = a + nu, d = c + 1; idx.push(a, b, d, a, d, c); }
  const nrm = new Array(pos.length).fill(0);
  for (let t = 0; t < idx.length; t += 3){
    const v = [0, 1, 2].map(k => idx[t + k]*3), P = v.map(o => [pos[o], pos[o + 1], pos[o + 2]]);
    const c = v3.cross(v3.sub(P[1], P[0]), v3.sub(P[2], P[0]));
    for (const o of v) for (let k = 0; k < 3; k++) nrm[o + k] += c[k];
  }
  for (let j = 0; j < rows.length; j++){
    const a = j*nu*3, b = (j*nu + nu - 1)*3;
    if (Math.hypot(pos[a] - pos[b], pos[a + 1] - pos[b + 1], pos[a + 2] - pos[b + 2]) < 1e-6) for (let k = 0; k < 3; k++){ const s = nrm[a + k] + nrm[b + k]; nrm[a + k] = nrm[b + k] = s; }
  }
  for (let i = 0; i < nrm.length; i += 3){ const n = v3.norm([nrm[i], nrm[i + 1], nrm[i + 2]]); nrm[i] = n[0]; nrm[i + 1] = n[1]; nrm[i + 2] = n[2]; }
  return {pos, nrm, idx, extra};
}

function shell(half, top, bottom, crown){
  const line = [], n = 5, mid = (top + bottom)/2, hh = (top - bottom)/2;
  for (let i = 0; i <= 90; i++){
    const t = -Math.PI/2 + Math.PI*i/90, c = Math.cos(t), s = Math.sin(t);
    const x = half*Math.pow(Math.abs(c), 2/n), y = Math.sign(s)*Math.pow(Math.abs(s), 2/n);
    const tuck = y < 0 ? 1 - 0.07*y*y : 1 - 0.05*y*y;
    line.push([x*tuck, mid + hh*y + (y > 0 ? crown*(1 - (x/half)**2)*y : 0)]);
  }
  return line;
}

function buildCar(spec, cage, prefix){
  const g0 = cage.groundZ, toLook = (x, y, z) => [-x, z - g0, y];
  const map = new CageMap(cage, toLook);
  const lo = cage.boxMin, hi = cage.boxMax;
  const Z0 = lo[1], Z1 = hi[1], half = Math.min(hi[0], -lo[0]), H = hi[2] - g0;
  const S = CAR_SHAPES[spec.cls] || CAR_SHAPES[CAR_SHAPE_OF[spec.cls]] || (H > 1.9 ? CAR_SHAPES.van : H > 1.6 ? CAR_SHAPES.suv : CAR_SHAPES.sedan);
  const axles = [...new Set(spec.wheels.map(w => Math.round(w[1]*20)/20))].sort((a, b) => b - a);
  const r = spec.wheels[0][2], rBack = spec.wheels[spec.wheels.length - 1][2], zf = axles[0], zr = axles[axles.length - 1];
  const belt = H*S.belt, sill = Math.max(0.17, Math.min(0.32, r*0.62));
  const cowl = Math.min(Z1 - 0.35, zf - S.cowl), tail = Math.max(Z0 + 0.12, zr + S.back);
  const roofF = cowl - S.screen, roofB = Math.min(roofF - 0.5, tail + S.rearGlass);
  const archTop = 2.14*r + 0.06;
  const top = curve([[Z0, H*S.tail - 0.04], [Z0 + 0.12, H*S.tail], [tail, belt + 0.01], [cowl, belt], [(cowl + Z1)/2, Math.max(archTop, belt - (belt - H*S.nose)*0.35)], ...(zf < Z1 - 0.3 && zf > (cowl + Z1)/2 + 0.1 ? [[zf, Math.max(archTop, belt - (belt - H*S.nose)*0.6)]] : []), [Z1 - 0.12, H*S.nose], [Z1, H*S.nose - 0.03]]);
  const wide = curve([[Z0, half*0.90], [Z0 + 0.35, half*0.965], [zr, half*0.985], [(zf + zr)/2, half*0.965], [zf, half*0.985], [Z1 - 0.4, half*0.95], [Z1, half*0.88]]);
  const low = curve([[Z0, sill + 0.10], [zr - 0.45, sill], [zf + 0.45, sill], [Z1, sill + 0.05]]);
  const arches = axles.slice(0, 4).map((z, i) => [z, i === 0 ? r : rBack, (i === 0 ? r : rBack)*1.14, 0]);
  const flare = (z, y) => arches.reduce((s, a) => s + 0.022*Math.exp(-(((Math.hypot(z - a[0], y - a[1]) - a[2] - 0.01)/0.055)**2)), 0);

  const around = 30, rows = [];
  const cabin = z => Math.max(0, Math.min(1, Math.min(z - tail - 0.15, cowl - 0.15 - z)/0.12));
  const ring = (z, scale, inset) => {
    const t = top(z) - inset - 0.035*cabin(z), b = low(z) + inset*0.7, w = wide(z) - inset, m = (t + b)/2;
    const side = resample(shell(w, t, b, 0.028*(1 - cabin(z))), around).map(([x, y]) => [x*scale, m + (y - m)*scale]);
    const bump = side.map(([x, y]) => [x > half*0.6 && scale === 1 ? x + flare(z, y) : x, y]);
    return [...bump.map(([x, y]) => [-x, y, z]), ...bump.slice(0, -1).reverse().map(([x, y]) => [x, y, z])];
  };
  const R = 0.11;
  for (const s of [0.001, 0.35, 0.7]) rows.push(ring(Z0, s, R));
  const stations = [];
  for (let i = 0; i <= 8; i++) stations.push(Z0 + R*(1 - Math.cos(Math.PI/2*i/8)));
  for (let i = 1; i < 100; i++) stations.push(Z0 + R + (Z1 - Z0 - 2*R)*i/100);
  for (let i = 0; i <= 8; i++) stations.push(Z1 - R + R*Math.sin(Math.PI/2*i/8));
  for (const z of stations){ const d = Math.min(z - Z0, Z1 - z); rows.push(ring(z, 1, d < R ? R*(1 - Math.sqrt(Math.max(0, 1 - ((R - d)/R)**2))) : 0)); }
  for (const s of [0.7, 0.35, 0.001]) rows.push(ring(Z1, s, R));
  for (const row of rows) row.push(row[0].slice());

  const roofline = curve([[tail, belt - 0.02], [roofB, H - 0.035], [(roofB + roofF)/2, H], [roofF, H - 0.02], [cowl, belt - 0.02]]);
  const straight = z => {
    if (z > roofF) return belt + 0.005 + (H - 0.02 - belt - 0.005)*Math.sin(Math.PI/2*unit((cowl - z)/(cowl - roofF)*1.02))**0.92;
    if (z < roofB) return belt + 0.005 + (H - 0.035 - belt - 0.005)*Math.sin(Math.PI/2*unit((z - tail)/(roofB - tail)*1.02))**0.95;
    return roofline(z);
  };
  const sideAt = y => half*(0.90 + (S.roofW - 0.90)*Math.max(0, Math.min(1, (y - belt)/(H - belt))));
  const edge = (y, a, b) => { for (let k = 0; k < 24; k++){ const m = (a + b)/2; if (straight(m) > y) a = m; else b = m; } return (a + b)/2; };
  const cab = [], under = [];
  for (let i = 0; i <= 90; i++){
    const z = tail + (cowl - tail)*i/90, t = straight(z), line = [], n = 6;
    for (let k = 0; k <= 60; k++){
      const a = Math.PI/2*k/60, y = belt - 0.03 + Math.max(t - belt + 0.03, 0.004)*Math.pow(Math.sin(a), 2/n);
      line.push([sideAt(y)*Math.pow(Math.cos(a), 2/n), y + 0.025*Math.sin(a)**8]);
    }
    const p = resample(line, 22);
    const row = [...p.map(([x, y]) => [-x, y, z]), ...p.slice(0, -1).reverse().map(([x, y]) => [x, y, z])];
    cab.push(row); under.push(row.map(q => Math.min(t - q[1], edge(q[1], roofF, cowl) - z + 0.03, z - edge(q[1], roofB, tail) + 0.02)));
  }

  const flip = q => { const a = q.idx; for (let i = 0; i < a.length; i += 3){ const k = a[i + 1]; a[i + 1] = a[i + 2]; a[i + 2] = k; } for (let i = 0; i < q.nrm.length; i++) q.nrm[i] = -q.nrm[i]; return q; };
  const outward = (q, c) => { let s = 0; for (let i = 0; i < q.pos.length; i += 3) s += (q.pos[i] - c[0])*q.nrm[i] + (q.pos[i + 1] - c[1])*q.nrm[i + 1]; return s < 0 ? flip(q) : q; };
  const mesh = q => makeMesh(q.pos, q.nrm, new Array(q.pos.length/3).fill(0), q.idx, map.skin(q.pos, q.extra));
  MESH[prefix + 'skinBody'] = mesh(outward(sheet(rows), [0, (belt + sill)/2]));
  MESH[prefix + 'skinCab'] = mesh(outward(sheet(cab, under), [0, belt]));

  const doorF = Math.min(cowl - 0.12, zf - r*1.14 - 0.10), doorB = S.doors === 2 ? (doorF + zr + r*1.14)/2 - 0.02 : Math.max(zr + r*1.14 + 0.05, doorF - 1.35);
  const shapes = [], shapesB = [], glass = [], parts = {};
  const add = (a, b) => { shapes.push(...a); shapesB.push(...b); return shapes.length/4 - 1; };
  const wy = (belt + H)/2, wh = (H - belt)/2 - 0.045;
  const window = (name, a, b, door) => glass.push({name, part: add(a, b), door});
  const zMid = (a, b) => [(a + b)/2, wy + 0.005, Math.abs(a - b)/2, wh];
  const taper = 0.85*(0.90 - S.roofW)/((0.90 + S.roofW)/2*(H - belt));
  window('windscreen', [0, wy - 0.005, sideAt(wy) - 0.075, wh + 0.005], [-1, 2, 1, taper]);
  window('windscreen_r', [0, wy, sideAt(wy) - 0.10, wh - 0.015], [-1, 2, -1, taper]);
  for (const [s, n] of [[1, 'l'], [-1, 'r']]){
    window('window_' + n + 'f', zMid(cowl, doorB + 0.03), [-1, 0, s, H > 1.6 ? 0.12 : 0.085], n === 'l' ? 1 : 2);
    if (S.doors === 2) window('window_' + n + 'r', zMid(doorB - 0.03, Math.max(zr + 0.02, roofB - 0.05)), [-1, 0, s, 0.085]);
    const from = S.doors === 2 ? Math.max(zr + 0.02, roofB - 0.05) - 0.05 : doorB - 0.06;
    if (from - tail > 0.35 && H < 2.3) window('window_quarter_' + n + 'r', zMid(from, tail + 0.12), [-1, 0, s, 0.10]);
  }
  const doorTop = H - 0.055, dy = (doorTop + sill + 0.06)/2, dh = (doorTop - sill - 0.06)/2;
  const region = (name, id, a, b, pivot, axis, sign) => { parts[name] = {id, at: add(a, b), pivot, axis, sign}; };
  region('door_dside_f', 1, [(doorF + doorB)/2, dy, (doorF - doorB)/2, dh], [1, 0, 1, 0], [half*0.95, 0, doorF], 'y', -1);
  region('door_pside_f', 2, [(doorF + doorB)/2, dy, (doorF - doorB)/2, dh], [2, 0, -1, 0], [-half*0.95, 0, doorF], 'y', 1);
  const hoodB = cowl + 0.02, hoodF = Z1 - 0.16;
  region('bonnet', 3, [0, (hoodB + hoodF)/2, half*0.76, (hoodF - hoodB)/2], [3, 1, 1, 0], [0, belt, hoodB], 'x', -1);
  if (tail - Z0 > 0.4) region('boot', 4, [0, (tail - 0.03 + Z0 + 0.08)/2, half*0.74, (tail - 0.03 - Z0 - 0.08)/2], [4, 1, 1, 0], [0, belt, tail - 0.03], 'x', 1);
  if (S.doors === 2){
    const back = zr + r*0.35;
    for (const s of [1, -1]) add([(doorB + back)/2, dy, (doorB - back)/2, dh], [0, 0, s, 0]);
  }
  add([0, (tail + cowl)/2, half*0.86, (cowl - tail)/2 - 0.17], [20, 1, 1, 0]);
  while (shapes.length < 24*4){ shapes.push(0, 0, 0, 0); shapesB.push(0, 0, 0, 0); }

  const extras = [];
  const boxAt = (key, hx, hy, hz, rad, at, rec) => {
    MESH[prefix + key] = roundedBox(hx, hy, hz, rad, (pos, nrm, edge, idx) => {
      for (let i = 0; i < pos.length; i += 3){ pos[i] += at[0]; pos[i + 1] += at[1]; pos[i + 2] += at[2]; }
      return makeMesh(pos, nrm, edge, idx, map.skin(pos));
    });
    if (rec) extras.push({mesh: prefix + key, rec});
  };
  const trim = S.chrome ? 'chrome' : 'trim', noseY = H*S.nose, tailY = H*S.tail, archIn = Math.min(...spec.wheels.map(w => Math.abs(w[0]))) - 0.17;
  const bayTop = Math.min(noseY, tailY) - 0.14, bayF = zf + r*0.9, bayB = Math.max(Z0 + 0.3, zr - rBack*0.9);
  boxAt('dBay', archIn, (bayTop - sill)/2, (bayF - bayB)/2, 0.04, [0, (bayTop + sill)/2, (bayF + bayB)/2], 'interior');
  arches.forEach((a, i) => {
    for (const s of [1, -1]){
      const wall = [];
      for (let k = 0; k <= 24; k++){
        const t = Math.PI*(-0.12 + 1.24*k/24), at = (x, q) => [s*x, Math.max(sill, a[1] + a[2]*q*Math.sin(t)), a[0] + a[2]*q*Math.cos(t)];
        wall.push([at(half*0.88, 1.015), at((half*0.88 + archIn)/2, 1.015), at(archIn - 0.02, 1.015), at(archIn - 0.02, 0.5), at(archIn - 0.02, 0.01)]);
      }
      const key = 'dWell' + i + (s > 0 ? 'L' : 'R');
      MESH[prefix + key] = mesh(sheet(wall)); extras.push({mesh: prefix + key, rec: 'rubber'});
    }
  });
  boxAt('dBumpF', half*0.90, 0.075, 0.09, 0.05, [0, sill + 0.17, Z1 - 0.075], trim);
  boxAt('dBumpR', half*0.90, 0.075, 0.09, 0.05, [0, sill + 0.21, Z0 + 0.075], trim);
  boxAt('dGrille', half*0.46, 0.05, 0.03, 0.02, [0, noseY - 0.13, Z1 - 0.012], 'trim');
  for (const s of [1, -1]){
    const k = s > 0 ? 'L' : 'R';
    boxAt('dSill' + k, 0.02, 0.03, (zf - zr)/2 - r*1.2, 0.015, [s*(half*0.90), sill + 0.05, (zf + zr)/2], 'trim');
    boxAt('dMirror' + k, 0.075, 0.05, 0.035, 0.03, [s*(half*0.90 + 0.075), belt + 0.06, cowl - 0.42], 'body');
    boxAt('dHandle' + k, 0.012, 0.012, 0.07, 0.01, [s*(half*0.965), belt - 0.13, doorB + 0.16], trim);
    boxAt('dSeat' + k, 0.23, 0.10, 0.24, 0.07, [s*half*0.40, belt - 0.24, (roofF + roofB)/2 + 0.12], 'interior');
    boxAt('dBack' + k, 0.22, 0.32, 0.07, 0.06, [s*half*0.40, belt + 0.02, (roofF + roofB)/2 - 0.16], 'interior');
  }
  boxAt('dDash', half*0.78, 0.07, 0.16, 0.05, [0, belt - 0.06, cowl - 0.42], 'interior');
  const lamps = [];
  const lamp = (id, kind, x, y, face, hx, hy) => {
    const at = [x, y, (face > 0 ? Z1 : Z0) - face*0.022];
    boxAt('l' + id, hx, hy, 0.03, 0.018, at);
    lamps.push({id, kind, mesh: prefix + 'l' + id, pos: [x, y, at[2] + face*0.03], face, cell: map.find(at)});
  };
  for (const s of [1, -1]){
    const k = s > 0 ? 'L' : 'R';
    lamp('head' + k, 'head', s*half*0.61, noseY - 0.12, 1, half*0.12, 0.05);
    lamp('ind' + k, 'ind' + k, s*half*0.77, noseY - 0.12, 1, half*0.03, 0.045);
    lamp('tail' + k, 'tail', s*half*0.58, tailY - 0.16, -1, half*0.17, 0.045);
    lamp('indR' + k, 'ind' + k, s*half*0.80, tailY - 0.16, -1, half*0.035, 0.04);
    lamp('rev' + k, 'rev', s*half*0.34, tailY - 0.16, -1, half*0.045, 0.035);
  }

  const wheels = spec.wheels.map((w, i) => {
    const key = prefix + 'w' + i, ro = w[2], ri = ro*0.68, width = Math.min(0.16, 0.34*ro + 0.004);
    MESH[key + 't'] = revolve(tyreProfile(ri, ro, width, 0.045), 56);
    MESH[key + 'r'] = rimMesh(ri + 0.004, width - 0.012, S.spokes);
    return {tyre: key + 't', rim: key + 'r', side: Math.sign(-w[0]) || 1};
  });
  return {map, glass, parts, extras, lamps, wheels, arch: arches.flat().concat(new Array(16).fill(0)).slice(0, 16), archIn, shapes, shapesB,
    prefix, foot: [half, (Z1 - Z0)/2, (Z0 + Z1)/2], toLook, nose: [0, noseY - 0.12, Z1 + 0.05]};
}

function rimMesh(r, w, spokes){
  const pos = [], nrm = [], edge = [], idx = [];
  const take = turn => (p, n, e, t) => {
    const base = pos.length/3, c = Math.cos(turn), s = Math.sin(turn);
    for (let i = 0; i < p.length; i += 3){ pos.push(p[i], p[i + 1]*c - p[i + 2]*s, p[i + 1]*s + p[i + 2]*c); nrm.push(n[i], n[i + 1]*c - n[i + 2]*s, n[i + 1]*s + n[i + 2]*c); }
    edge.push(...e); for (const k of t) idx.push(base + k);
  };
  const unit = ([a, b, c, d]) => { const l = Math.hypot(c, d); return [a, b, c/l, d/l]; };
  revolve([[r - 0.02, w, 0, 1], [r, w, 0, 1], [r, w, 1, 0], [r, -w, 1, 0], [r, -w, 0, -1], [r - 0.02, -w, 0, -1], [r - 0.02, -w, -1, 0], [r - 0.02, w, -1, 0]].map(unit), 48, take(0));
  revolve([[0, w*0.72, 0, 1], [r*0.20, w*0.72, 0, 1], [r*0.24, w*0.45, 1, 0.3], [r*0.24, -w*0.4, 1, 0], [0, -w*0.4, 0, -1]].map(unit), 24, take(0));
  revolve([[r*0.30, w*0.12, 0, 1], [r*0.70, w*0.12, 0, 1], [r*0.70, 0, 1, 0], [r*0.30, 0, 0, -1]].map(unit), 32, take(0));
  for (let k = 0; k < spokes; k++) roundedBox(0.012, r*0.40, r*(spokes > 7 ? 0.045 : 0.085), 0.008, (p, n, e, t) => {
    for (let i = 0; i < p.length; i += 3){ p[i] += w*0.62; p[i + 1] += r*0.58; }
    take(2*Math.PI*k/spokes)(p, n, e, t);
  });
  return makeMesh(pos, nrm, edge, idx);
}
