// The simulation gives the same result for the same input, so what the driver did is all a link has to hold.
const COLUMNS = ['ms', 'stick', 'y', 'gas', 'brk', 'flags'], HAND = 1, REPAIR = 2, MOST = 36000;
const byte = v => Math.round(v*127) & 255, back = b => (b > 127 ? b - 256 : b)/127;

export class Recorder {
  constructor(){ this.start({}); }
  start(about){ this.about = about; this.frames = []; }
  get seconds(){ return this.frames.reduce((s, f) => s + f[0], 0)/1000; }
  get full(){ return this.frames.length >= MOST; }

  /// Rounds the input to what a link can hold and returns it: the simulation has to run on the very same numbers.
  take(ms, i){
    const f = [ms, byte(i.stick), byte(i.y), Math.round(i.gas*255), Math.round(i.brk*255), i.hb ? HAND : 0]; if (!this.full) this.frames.push(f); return read(f);
  }
  repaired(){ const f = this.frames.at(-1); if (f) f[5] |= REPAIR; }
}
export const read = ([ms, stick, y, gas, brk, flags]) => ({ms, stick: back(stick), y: back(y), gas: gas/255, brk: brk/255, hb: !!(flags & HAND), repair: !!(flags & REPAIR)});

const squeeze = async (bytes, stream) => new Uint8Array(await new Response(new Blob([bytes]).stream().pipeThrough(stream)).arrayBuffer());

export async function pack(about, frames){
  const head = new TextEncoder().encode(JSON.stringify(about)), out = new Uint8Array(2 + head.length + frames.length*COLUMNS.length); out[0] = head.length >> 8; out[1] = head.length & 255; out.set(head, 2);
  COLUMNS.forEach((_, c) => frames.forEach((f, i) => { out[2 + head.length + c*frames.length + i] = f[c]; }));
  const z = await squeeze(out, new CompressionStream('deflate-raw')); let s = ''; for (const b of z) s += String.fromCharCode(b);
  return btoa(s).replaceAll('+', '-').replaceAll('/', '_').replaceAll('=', '');
}
export async function unpack(text){
  const raw = Uint8Array.from(atob(text.replaceAll('-', '+').replaceAll('_', '/')), c => c.charCodeAt(0)), b = await squeeze(raw, new DecompressionStream('deflate-raw')), n = b[0]*256 + b[1], count = (b.length - 2 - n)/COLUMNS.length;
  return {about: JSON.parse(new TextDecoder().decode(b.subarray(2, 2 + n))), frames: Array.from({length: count}, (_, i) => COLUMNS.map((_, c) => b[2 + n + c*count + i]))};
}
