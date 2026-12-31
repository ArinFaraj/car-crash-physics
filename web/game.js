import * as THREE from 'three';
import {toView} from './car.js';

const $ = id => document.getElementById(id);
export const MODES = {
  free: {name: 'Free drive', text: 'One car, the whole test lot, crashes and stunts.'},
  derby: {name: 'Demolition derby', text: 'Ram the other car. Hit with your nose, not your side. Last one running wins.'},
  hunt: {name: 'Star hunt', text: 'First to 10 stars wins. Mines and TNT cost you one.'},
  team: {name: 'Team run (co-op)', text: 'Collect 20 stars together before the clock runs out.'},
};

/// What lies around in the arena.
function itemMesh(kind){
  const g = new THREE.Group(), mat = (color, glow = 0.4, more) => new THREE.MeshStandardMaterial({color, emissive: color, emissiveIntensity: glow, roughness: 0.4, metalness: 0.2, ...more});
  const add = (geometry, material, x = 0, y = 0, z = 0) => { const m = new THREE.Mesh(geometry, material); m.position.set(x, y, z); m.castShadow = true; g.add(m); return m; };
  if (kind === 'star'){
    const s = new THREE.Shape(); for (let i = 0; i < 10; i++){ const a = Math.PI/2 + i*Math.PI/5, r = i % 2 ? 0.26 : 0.62; s[i ? 'lineTo' : 'moveTo'](Math.cos(a)*r, Math.sin(a)*r); }
    add(new THREE.ExtrudeGeometry(s, {depth: 0.14, bevelSize: 0.04, bevelThickness: 0.04}).translate(0, 0, -0.07), mat(0xffc21c, 0.9), 0, 0.9);
  } else if (kind === 'repair'){
    const green = mat(0x2fd060, 0.8); add(new THREE.BoxGeometry(0.9, 0.3, 0.3), green, 0, 0.8); add(new THREE.BoxGeometry(0.3, 0.9, 0.3), green, 0, 0.8);
  } else if (kind === 'boost'){
    const blue = mat(0x2a8cff, 0.9); for (const y of [0.55, 1.05]) add(new THREE.ConeGeometry(0.42, 0.5, 4), blue, 0, y);
  } else if (kind === 'shield'){
    add(new THREE.OctahedronGeometry(0.45), mat(0x58e6ff, 0.8), 0, 0.85); add(new THREE.TorusGeometry(0.68, 0.05, 8, 32), mat(0x58e6ff, 0.8), 0, 0.85);
  } else if (kind === 'mine'){
    add(new THREE.CylinderGeometry(0.55, 0.68, 0.18, 20), mat(0x1c1d1f, 0, {metalness: 0.8}), 0, 0.09); g.userData.lamp = add(new THREE.SphereGeometry(0.12, 12, 8), mat(0xff2a12, 1.6), 0, 0.22);
  } else if (kind === 'tnt'){
    add(new THREE.BoxGeometry(0.9, 0.9, 0.9), mat(0xb4170c, 0.15), 0, 0.45); add(new THREE.BoxGeometry(0.93, 0.22, 0.93), mat(0xf1ead2, 0.15), 0, 0.45);
  } else {
    const oil = add(new THREE.CircleGeometry(1.5, 28).rotateX(-Math.PI/2), new THREE.MeshStandardMaterial({color: 0x050406, roughness: 0.04, metalness: 0.7, polygonOffset: true, polygonOffsetFactor: -3}), 0, 0.012); oil.castShadow = false;
  }
  return g;
}

export class Arena {
  constructor(scene){
    this.scene = scene; this.items = [];
    this.bubbles = [0, 1].map(() => { const m = new THREE.Mesh(new THREE.SphereGeometry(2.7, 24, 16), new THREE.MeshBasicMaterial({color: 0x58e6ff, transparent: true, opacity: 0.16, depthWrite: false})); m.visible = false; scene.add(m); return m; });
  }
  clear(){ for (const i of this.items) i.mesh.removeFromParent(); this.items = []; for (const b of this.bubbles) b.visible = false; }
  update(match, cars, time){
    match.items.forEach(([kind, x, y, live], n) => {
      let it = this.items[n]; if (!it){ it = this.items[n] = {kind, mesh: itemMesh(kind)}; this.scene.add(it.mesh); }
      it.mesh.position.set(...toView(x, y, 0)); it.mesh.visible = !!live;
      if (kind === 'star' || kind === 'repair' || kind === 'boost' || kind === 'shield'){ it.mesh.rotation.y = time*2 + n; it.mesh.position.y = 0.12*Math.sin(time*3 + n); }
      if (it.mesh.userData.lamp) it.mesh.userData.lamp.visible = (time*3 + n*0.37) % 1 < 0.5;
    });
    match.players.forEach((p, i) => { this.bubbles[i].visible = p.shield > 0; this.bubbles[i].position.copy(cars[i]).y += 0.3; });
  }
}

const clock = s => `${Math.floor(s/60)}:${String(Math.floor(s % 60)).padStart(2, '0')}`;
const NAMES = ['Player 1', 'Player 2'];

/// The score of a running game.
export function hud(match){
  const team = match.mode === 'team', derby = match.mode === 'derby';
  match.players.forEach((p, i) => {
    const e = $('p' + (i + 1)), powers = [p.boost > 0 && 'Boost', p.shield > 0 && 'Shield'].filter(Boolean).join(' · ');
    e.querySelector('.big').textContent = derby ? Math.ceil(p.health) + ' %' : '★ ' + p.score;
    e.querySelector('.bar').hidden = !derby; e.querySelector('.bar i').style.width = p.health + '%';
    e.querySelector('.sub').textContent = `${Math.round(Math.abs(p.speed)*3.6)} km/h${powers ? ' · ' + powers : ''}`;
  });
  const sum = match.players[0].score + match.players[1].score;
  $('clock').textContent = clock(match.time) + (team ? ` · ★ ${sum}/20` : '');
  const c = match.countdown, big = c > 0 ? String(Math.ceil(c)) : c > -0.8 ? 'Go!' : '';
  $('count').textContent = big;
}
export function result(match){
  const w = match.winner, [a, b] = match.players;
  const title = w === 2 ? 'You made it!' : w === 3 ? 'Out of time' : w < 0 ? 'Draw' : NAMES[w] + ' wins';
  const line = match.mode === 'derby' ? `Health ${Math.ceil(a.health)} % to ${Math.ceil(b.health)} %` : match.mode === 'team' ? `${a.score + b.score} stars together` : `Stars ${a.score} to ${b.score}`;
  return [title, line];
}
