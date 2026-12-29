'use strict';
const HOST = window.LOOK_HOST || null;
const statusEl = document.getElementById('status');
const errors = [];
function report(msg){ errors.push(msg); statusEl.textContent = 'ERROR\n' + errors.join('\n'); statusEl.className = 'err'; document.body.dataset.status = 'error'; }
window.addEventListener('error', e => report('JS: ' + e.message + ' line ' + e.lineno));

const NAMED_COLOURS = [
  ['black','050505'], ['graphite','2a2c2d'], ['steel','5a5c5f'], ['silver','a0a4a6'], ['white','ffffff'], ['off white','eeeeec'],
  ['red','e00a0a'], ['dark red','8f0a04'], ['orange red','c42006'], ['orange','f08a14'], ['gold','d09018'], ['bronze','8c6e44'],
  ['green','44753a'], ['dark green','2b5a20'], ['blue','4a72b4'], ['dark blue','10306a'], ['sea blue','2c75a0'], ['purple','84486c']
];
const COATS = [
  ['none',                0,0,0.1,     0,0,0.01,0.1,       0,0,     0,0.7,   0, 1,0],
  ['gloss, solid',        1,1,0,       0,1,0,0.03,         0,0,     1,0.4,   0, 1,0],
  ['gloss, fine flakes',  1,1,0,       1,1,0.035,0.08,     0,0,     1,0.5,   1, 1,0],
  ['gloss, flakes',       1,1,0.027,   1,1,0.0642,0.027,   0,0,     1,0.4,   1, 1,0],
  ['gloss, coarse flakes',1,1,0,       1,1,0.1,0.08,       0,0,     1,0.5,   1, 1,0],
  ['satin',               1,1,0.35,    1,1,0.035,0.08,     0,0,     1,0.5,   1, 1,0],
  ['matte',               1,1,0.7,     1,1,0,0.03,         0,0,     1,0.5,   1, 1,0],
  ['pearl',               1,1,0,       1,1,0.035,0.08,     0,0,     1,0.4,   1, 2.3,1],
  ['pearl, thick film',   1,1,0,       1,1,0,0.03,         0,0,     1,0.4,   1, 2.3,2.7],
  ['brushed',             0,0.8,0.1,   0,0,0.01,0.1,       1,0.3,   1,0.6,   0, 1,0]
];
const FINISHES = [
  ['metallic',0.9,1,0,0.38], ['rough metal',0.9,1,0.35,0.75], ['half metal',0.45,0.55,0.35,0.7],
  ['solid',0,0,0.2,0.5], ['solid gloss',0,0,0,0.4], ['matte',0,0,0.65,1], ['chrome',1,1,0,0.12]
];
const DIRT_COLOURS = [
  ['light brown','7c7166'], ['grey brown','625a50'], ['brown','68503f'], ['red soil','8c7360'], ['dust','908a80'], ['sand','98928a'],
  ['city','62605e'], ['swamp','5e4c3a'], ['mud','7a624c']
];
const TINTS = [
  ['clear','ffffff',46], ['light','000000',75], ['dark','000000',150], ['very dark','000000',200], ['black','000000',255]
];

const PARAMS = [];
const V = {};
function F(g,k,l,v,min,max,step){ PARAMS.push({g,k,l,type:'f',v,min,max,step}); V[k]=v; }
function B(g,k,l,v){ PARAMS.push({g,k,l,type:'b',v}); V[k]=v; }
function C(g,k,l,v){ PARAMS.push({g,k,l,type:'c',v}); V[k]=v; }
function SEL(g,k,l,v,opts){ PARAMS.push({g,k,l,type:'sel',v,opts}); V[k]=v; }

SEL('Scene','obj','Object','lineup',[['lineup','car + sphere + box'],['car','car'],['sphere','sphere'],['box','rounded box']]);
F('Scene','tod','Time of day (h)',15.5,0,24,0.05);
F('Scene','wet','Wetness',0,0,1,0.01);
F('Scene','soak','Ground soak (puddles past 0.1)',0,0,1,0.01);
B('Scene','spin','Turntable',false);
SEL('Scene','debug','Debug view','0',[['0','final'],['1','base colour (after step, wear, dirt)'],['2','flakes'],['3','clear coat only'],['4','thin film reflectance'],['5','dirt (r) mud (g) rain (b)'],['6','wear weights'],['7','roughness base (r) coat (g)'],['8','metalness'],['9','normal']]);
B('Scene','autoExp','Auto exposure by key value',true);
F('Scene','key','Exposure key value',0.1797,0.05,0.5,0.0001);
F('Scene','evOff','Exposure offset (EV)',1,-4,4,0.1);
F('Scene','evMin','Exposure clamp min (log2)',-14,-20,0,0.5);
F('Scene','evMax','Exposure clamp max (log2)',4,0,16,0.5);
F('Scene','sunIll','Sun illuminance (klux)',99.968,0,300,0.1);
F('Scene','skyMul','Sky brightness mult',2,0,6,0.05);
F('Scene','groundAlb','Ground albedo',0.1,0.02,0.4,0.01);

B('Layers','L_step','Colour step (bleach, multiply, screen)',true);
B('Layers','L_wear','Wear',true);
B('Layers','L_dirt','Dirt and mud',true);
B('Layers','L_flakes','Flakes',true);
B('Layers','L_coat','Clear coat',true);
B('Layers','L_film','Thin film',true);
B('Layers','L_aniso','Anisotropy',true);
B('Layers','L_wet','Wetness',true);
B('Layers','L_specaa','Specular anti-aliasing',true);

SEL('Paint','colPreset','Named colour','red',NAMED_COLOURS.map(c=>[c[0],c[0]]));
C('Paint','col','Base colour','#e00a0a');
B('Paint','colLinear','Treat hex as linear bytes',false);
SEL('Paint','coatPreset','Coat','gloss, flakes',COATS.map(c=>[c[0],c[0]]));
SEL('Paint','finPreset','Finish','metallic',FINISHES.map(c=>[c[0],c[0]]));
F('Paint','metLo','Metal low',0.9,0,1,0.01);
F('Paint','metHi','Metal high',1.0,0,1,0.01);
F('Paint','rouLo','Roughness low',0.0,0,1,0.01);
F('Paint','rouHi','Roughness high',0.38,0,1,0.01);
F('Paint','matR','Material map R (metal blend)',0.5,0,1,0.01);
F('Paint','matG','Material map G (rough blend)',0.5,0,1,0.01);
B('Paint','ovr','Override base coat roughness',true);
F('Paint','baseRough','Base coat roughness',0.4,0,1,0.01);
B('Paint','useSpec','Use specular colour',true);
C('Paint','specCol','Specular colour value','#e00a0a');
B('Paint','f0flag','F0 flag (0.08 instead of 0.04)',false);
F('Paint','aniso','Anisotropy',0,0,0.55,0.01);

F('Colour step','bleach','Age (sun bleach amount)',0,0,1,0.01);
F('Colour step','sunBleach','Sun bleach screen',0.75,0,1,0.01);
F('Colour step','albMul','Albedo multiply',0.135,0,1,0.005);
F('Colour step','albScr','Albedo screen',0.135,0,1,0.005);

F('Wear','wear','Wear amount',0,0,1,0.01);
F('Wear','wearTile','Wear mask tiling',6,1,12,0.1);
C('Wear','primerCol','Primer colour','#8d8c86');
F('Wear','primerRough','Primer roughness',0.6,0,1,0.01);
C('Wear','bareCol','Bare metal colour','#b4b2ad');
F('Wear','bareRough','Bare metal roughness',0.35,0,1,0.01);

F('Flakes','flkCov','Coverage',1,0,1,0.01);
F('Flakes','flkSize','Cell size',0.0642,0,0.12,0.0001);
F('Flakes','flkTilt','Tilt spread',0.027,0,0.1,0.0001);
F('Flakes','flkStr','Strength',1,0,2,0.01);
F('Flakes','flkScale','Flake scale (m)',0.25,0.02,1,0.01);
F('Flakes','flkTiltMul','Tilt to normal scale',4,0,10,0.1);
F('Flakes','flkFade','Distance fade k (per m)',0.033,0,0.2,0.001);
F('Flakes','flkCut','Fade cut-off',0.02,0,0.2,0.005);
F('Flakes','flkRough','Flake roughness',0.12,0.02,0.5,0.01);

F('Clear coat','coatStr','Strength',1,0,1,0.01);
F('Clear coat','coatRough','Roughness',0.027,0,0.7,0.001);

F('Thin film','filmIor','Film IOR',1.0,1,2.8,0.0001);
F('Thin film','filmThick','Film thickness',0,0,2.75,0.01);
F('Thin film','filmUnit','Thickness unit (nm)',150,50,1000,5);
F('Thin film','filmSub','Substrate IOR',1.5,1.2,3,0.01);

F('Dirt','dirt','Dirt level',0,0,1,0.01);
F('Dirt','mud','Mud level',0,0,1,0.01);
SEL('Dirt','dirtPreset','Dirt colour','light brown',DIRT_COLOURS.map(c=>[c[0],c[0]]));
C('Dirt','dirtCol','Dirt colour','#7c7166');
C('Dirt','mudCol','Mud colour','#7a624c');
F('Dirt','dTile','General tiling (per 2 m)',4.5,1,10,0.1);
F('Dirt','dGrad','Height gradient',0.5,0,1,0.01);
F('Dirt','dlBaseS','base start',0,0,1.2,0.001); F('Dirt','dlBaseE','base end',0.00001,0,1.2,0.00001);
F('Dirt','dlBaseM','base max',0.2288,0,1,0.001); F('Dirt','dlBaseP','base power',1,0.1,3,0.01);
F('Dirt','dlLightS','light start',0.082,0,1.2,0.001); F('Dirt','dlLightE','light end',0.4758,0,1.2,0.001);
F('Dirt','dlLightM','light max',0.3147,0,1,0.001); F('Dirt','dlLightP','light power',0.6169,0.1,3,0.01);
F('Dirt','dlMedS','medium start',0.0858,0,1.2,0.001); F('Dirt','dlMedE','medium end',0.75,0,1.2,0.001);
F('Dirt','dlMedM','medium max',0.75,0,1,0.001); F('Dirt','dlMedP','medium power',0.7136,0.1,3,0.01);
F('Dirt','dlHeavyS','heavy start',0.2,0,1.2,0.001); F('Dirt','dlHeavyE','heavy end',0.9,0,1.2,0.001);
F('Dirt','dlHeavyM','heavy max',0.8372,0,1,0.001); F('Dirt','dlHeavyP','heavy power',0.7081,0.1,3,0.01);
F('Dirt','dlMudS','mud body start',0.2192,0,1.2,0.001); F('Dirt','dlMudE','mud body end',1.1,0,1.2,0.001);
F('Dirt','dlMudM','mud body max',0.9169,0,1,0.001); F('Dirt','dlMudP','mud body power',1,0.1,3,0.01);
F('Dirt','dMetS','metallic window start',0.1492,0,1,0.001); F('Dirt','dMetE','metallic window end',0.7559,0,1,0.001);
F('Dirt','dRouS','roughness window start',0.1,0,1,0.001); F('Dirt','dRouE','roughness window end',0.9508,0,1,0.001);
F('Dirt','dAlbS','albedo window start',0.05,0,1,0.001); F('Dirt','dAlbE','albedo window end',0.8983,0,1,0.001);
F('Dirt','dRDryLo','dirt roughness dry low',0.75,0,1,0.01); F('Dirt','dRDryHi','dirt roughness dry high',1,0,1,0.01);
F('Dirt','dRWetLo','dirt roughness wet low',0,0,1,0.01); F('Dirt','dRWetHi','dirt roughness wet high',0.3,0,1,0.01);
F('Dirt','dCoatDamp','clear coat dampening',0.75,0,1,0.01); F('Dirt','dCoatRDamp','clear coat rough dampening',1,0,1,0.01);
F('Dirt','dFlakeDamp','flakes dampening',1,0,1,0.01); F('Dirt','dWetTint','dirt wetness tint',0.65,0,1,0.01);

F('Crumple','crTileA','Layer 1 tiling (per m)',0.9,0.1,6,0.05); F('Crumple','crPowA','Layer 1 power',1.2,0.2,3,0.05);
F('Crumple','crMulA','Layer 1 strength',0.9,0,3,0.05);
F('Crumple','crTileB','Layer 2 tiling (per m)',1.7,0.1,6,0.05); F('Crumple','crPowB','Layer 2 power',1.3,0.2,3,0.05);
F('Crumple','crMulB','Layer 2 strength',0.7,0,3,0.05);
F('Crumple','crRough','Roughness from the crumple map',0.25,0,1,0.01);

F('Wetness','wetRough','Wet roughness target',0.1,0,0.5,0.005);
F('Wetness','wetDark','Wet darkening of porous albedo',0.3,0,0.8,0.01);
F('Wetness','rsS','rain spot window start',0.5577,0,2,0.001); F('Wetness','rsE','rain spot window end',1.5424,0,2,0.001);
F('Wetness','rvS','rain streak window start',0.3,0,2,0.001); F('Wetness','rvE','rain streak window end',1.4,0,2,0.001);

F('Specular AA','saaK','View setting k',0,0,4,0.05);
F('Specular AA','saaCap','Variance cap',0.18,0,0.5,0.005);

SEL('Glass','tint','Window tint','0',TINTS.map((t,i)=>[String(i),t[0]+' ('+t[2]+'/255)']));
B('Glass','tintSplit','Windscreen tint band',false);
C('Glass','splitCol','Band colour','#1d3a4a');
F('Glass','gDS','glass dirt start',0.2677,0,1,0.001); F('Glass','gDE','glass dirt end',0.5,0,1,0.001);
F('Glass','gMute','glass dirt muting',0.555,0,1,0.001); F('Glass','gTransl','glass dirt translucency',0.5,0,1,0.01);
F('Glass','gRoughE','glass dirt roughness end',0.4814,0,1,0.001);

SEL('Lights','hlMode','Headlight mode','auto',[['auto','auto (night factor)'],['off','forced off'],['on','forced on'],['full','on, full beam']]);
B('Lights','engine','Engine running',true);
F('Lights','carR','Car random r (auto on when n > r)',0.45,0,1,0.01);
F('Lights','nMax','Night factor max',6,0,12,0.1); F('Lights','nMin','Night factor min',-2,-6,2,0.1);
F('Lights','brake','Brake input',0,0,1,0.01);
B('Lights','handbrake','Handbrake held',false);
F('Lights','throttle','Throttle (signed)',0,-1,1,0.01);
F('Lights','brakeThr','Brake threshold',0.1,0,0.5,0.01);
F('Lights','brakeLock','Brake state lock (ms)',500,0,2000,10);
F('Lights','revThr','Reverse threshold',-0.01,-0.5,0,0.01);
F('Lights','blinkHz','Indicator blink (Hz)',1.5,0.5,3,0.05);
F('Lights','emisLit','Emissive multiplier lit',30,0,60,1);
F('Lights','emisDim','Emissive multiplier dim',3,0,10,0.1);
F('Lights','emisUnit','Emissive unit (kcd/m2 per x1)',0.25,0.005,1,0.005);
C('Lights','headCol','Headlight colour','#f8fbf2');
C('Lights','tailCol','Tail colour','#f51400');
C('Lights','amberCol','Indicator amber','#ff4c00');
F('Lights','hlMult','Headlight intensity',5,0,10,0.1);
F('Lights','hlPlayer','Headlight intensity, own car',3.5,0,6,0.1);
F('Lights','hlPInt','Beam intensity',1.2,0,3,0.05);
F('Lights','hlPDist','Beam distance',5,0,8,0.1);
F('Lights','hlPExp','Beam falloff',3,0,6,0.1);
F('Lights','hlFullInt','Full beam intensity',2,0,4,0.05);
F('Lights','hlFullDist','Full beam distance',1.3,0,3,0.05);
F('Lights','hlAngle','Headlight angle (deg)',-0.7,-10,5,0.1);
F('Lights','hlCone2','Shared cone scale',0.93,0.5,1,0.01);
F('Lights','hlBase','Beam base intensity',1,0,5,0.05);
F('Lights','hlRange','Beam base range (m)',8,1,40,0.5);
F('Lights','hlExp','Beam base falloff exponent',1,0.2,4,0.05);
F('Lights','hlInner','Cone inner (deg)',14,2,40,0.5);
F('Lights','hlOuter','Cone outer (deg)',28,4,60,0.5);
B('Lights','corOn','Coronas',true);
F('Lights','corFadeS','Corona fade in start (m)',6,0,50,0.5);
F('Lights','corFadeE','Corona fade in end (m)',25,0,100,0.5);
F('Lights','corSize','Corona size',0.0085,0,0.05,0.0005);
F('Lights','corInt','Corona intensity',2.5,0,10,0.1);
F('Lights','corFull','Corona scale on full beam',2,0,4,0.1);
F('Lights','corPx','Corona size factor',4,0.5,12,0.5);

B('Light materials','rrOn','Retro markings (lane, edge, cat eyes)',true);
F('Light materials','rrBead','Glass bead layer roughness (paint)',0.75,0.05,1,0.01);
F('Light materials','rrPrism','Prismatic layer roughness (cat eyes)',0.15,0.02,1,0.01);
F('Light materials','rrPrismScale','Prismatic intensity scale',3,0,10,0.1);
F('Light materials','rrInf','Far reflection intensity',0.1,0,1,0.01);
F('Light materials','rrAux','Retro aux multiplier at night (1 by day)',100,1,200,1);
F('Light materials','rrDMin','camera light distance remap min (m)',0.4,0,2,0.05);
F('Light materials','rrDMax','camera light distance remap max (m)',4,0.5,10,0.1);
F('Light materials','rrIMin','camera light intensity remap min',0.15,0,1,0.01);
F('Light materials','rrIMax','camera light intensity remap max',1,0,2,0.01);
C('Light materials','paintCol','Lane paint albedo','#d9d6c8');
B('Light materials','lensOn','Lamp lens over emitter and cup',true);
F('Light materials','lensIor','Lens IOR',1.584,1.3,1.8,0.001);
F('Light materials','lensScratch','Lens scratches',0.3,0,1,0.01);
F('Light materials','cupRough','Reflector roughness',0.25,0,1,0.01);

SEL('Tonemap','tmMode','Tonemap path','aces',[['aces','ACES fit'],['filmic','Filmic']]);
F('Tonemap','tmA','A',0.22,0,1,0.01); F('Tonemap','tmB','B',0.30,0,1,0.01);
F('Tonemap','tmC','C',0.10,0,1,0.01); F('Tonemap','tmD','D',0.20,0,1,0.01);
F('Tonemap','tmEb','E bright',0.01,0,0.1,0.001); F('Tonemap','tmEd','E dark',0,0,0.1,0.001);
F('Tonemap','tmF','F',0.30,0.01,1,0.01); F('Tonemap','tmW','W',11.2,1,20,0.1);
F('Tonemap','evBright','EV anchor bright',-5,-10,5,0.1); F('Tonemap','evDark','EV anchor dark',-2.5,-10,5,0.1);
F('Tonemap','bloomI','Bloom intensity',0.15,0,1,0.005);
SEL('Tonemap','bloomMix','Bloom mix','lerp',[['lerp','lerp (scene to bloom)'],['add','add']]);
F('Tonemap','vigBloomI','Vignette bloom intensity',0,0,2,0.01);
F('Tonemap','vigI','Vignette intensity',0.3,0,1,0.01);
F('Tonemap','vigIn','Vignette inner radius',0.2,0,2,0.01);
F('Tonemap','vigOut','Vignette outer radius',2.0,0.1,4,0.01);
F('Tonemap','grainI','Film grain',0,0,1,0.01);
F('Tonemap','bloomLevels','Bloom levels',8,1,8,1);
F('Tonemap','bloomK0','Firefly k, level 1/2',1,0,2,0.001);
F('Tonemap','bloomK1','Firefly k, level 1/4',0,0,2,0.001);
const BLOOM_SCALES = [2, 4, 8, 16, 32, 64, 128, 256];
const BLOOM_W = [0.712, 0.588, 0.449, 0.384, 0.345, 0.325, 0.319, 0.317];
BLOOM_SCALES.forEach((sc, i) => F('Tonemap', 'bw' + sc, 'Bloom weight 1/' + sc, BLOOM_W[i], 0, 1, 0.001));
F('Tonemap','scotI','Scotopic blue shift intensity',0.7,0,1,0.01);
F('Tonemap','scotScale','Scotopic weight scale',0.3,0,1,0.01);
F('Tonemap','scotBias','Scotopic weight bias',-0.15,-1,1,0.01);

const PART_RECORDS = {
  chrome:  {col:[0.95,0.93,0.88], met:[1,1], rou:[0,0.125]},
  rubber:  {col:[0.02,0.02,0.02], met:[0,0], rou:[0.55,0.95]},
  trim:    {col:[0.03,0.03,0.032], met:[0,0], rou:[0.15,0.5]},
  interior:{col:[0.05,0.045,0.04], met:[0,0], rou:[0.3,0.7]},
  lampHead:{col:[0.7,0.7,0.7], met:[1,1], rou:[0.05,0.25]},
  lampTail:{col:[0.35,0.01,0.01], met:[0,0], rou:[0.05,0.1]},
  lampInd: {col:[0.5,0.18,0.01], met:[0,0], rou:[0.05,0.1]},
  lampRev: {col:[0.6,0.6,0.6], met:[0,0], rou:[0.05,0.1]}
};

const lin = c => c <= 0.04045 ? c/12.92 : Math.pow((c+0.055)/1.055, 2.4);
function hexRGB(h){ h = h.replace('#',''); return [0,2,4].map(i => parseInt(h.substr(i,2),16)/255); }
function hexLin(h){ return hexRGB(h).map(lin); }
function rgbHex(a){ return '#' + a.map(x => Math.round(Math.max(0,Math.min(1,x))*255).toString(16).padStart(2,'0')).join(''); }

const COMMON = `
precision highp float; precision highp int;
const float PI = 3.14159265;
uniform vec3 u_sunDir; uniform float u_sunIll; uniform float u_skyMul; uniform float u_groundAlb; uniform float u_wet;
const vec3 BR = vec3(0.0464, 0.108, 0.2648);
const float BM = 0.0252;
float airm(float mu){ float m = clamp(mu, 0.0, 1.0); float z = degrees(acos(m)); return 1.0/(m + 0.50572*pow(96.07995 - z, -1.6364)); }
vec3 sunT(float mu){ return exp(-(BR + BM)*airm(mu)) * smoothstep(-0.03, 0.02, mu); }
vec3 skyL(vec3 d){
  float mu = d.y; float c = dot(d, u_sunDir);
  float pr = 0.0596831*(1.0 + c*c);
  float g = 0.76; float pm = 0.0795775*(1.0 - g*g)/pow(1.0 + g*g - 2.0*g*c, 1.5);
  vec3 Ts = sunT(u_sunDir.y);
  vec3 tau = (BR + BM)*airm(max(mu, 0.03));
  vec3 single = u_sunIll*Ts*(BR*pr + BM*pm)/(BR + BM)*(1.0 - exp(-tau));
  vec3 multi = u_sunIll*Ts*0.004*vec3(0.55, 0.75, 1.0);
  vec3 twilight = u_sunIll*0.0006*vec3(0.35, 0.45, 0.8)*smoothstep(-0.2, 0.05, u_sunDir.y);
  vec3 night = vec3(0.00012, 0.00017, 0.00032);
  return (single + multi + twilight)*u_skyMul + night;
}
vec3 envL(vec3 d){
  vec3 sky = skyL(vec3(d.x, max(d.y, 0.0), d.z));
  if (d.y >= 0.0) return sky;
  vec3 E = u_sunIll*sunT(u_sunDir.y)*max(u_sunDir.y, 0.0) + PI*skyL(vec3(0.0, 1.0, 0.0));
  vec3 gr = u_groundAlb*mix(1.0, 0.5, u_wet)/PI*E;
  return mix(gr, sky, exp(d.y*25.0));
}
`;

const VS_MESH = `#version 300 es
layout(location=0) in vec3 aP; layout(location=1) in vec3 aN; layout(location=2) in float aE;
layout(location=3) in vec4 aC0; layout(location=4) in vec4 aC1; layout(location=5) in vec4 aUvw; layout(location=6) in vec3 aSkin;
uniform mat4 u_vp, u_model, u_hinge; uniform vec3 u_off;
uniform float u_deform; uniform highp sampler2D u_cage;
out vec3 vW; out vec3 vN; out float vE; out vec3 vL; out vec3 vNl; out float vDent; out vec3 vSkin;
void main(){
  vec3 p = aP + u_off, n = aN;
  vL = p; vNl = aN; vE = aE; vSkin = aSkin; vDent = 0.0;
  if (u_deform > 0.5 && aUvw.w > 0.5){
    vec3 h = aUvw.xyz, g = 1.0 - h;
    float w[8] = float[8](g.x*g.y*g.z, h.x*g.y*g.z, g.x*h.y*g.z, h.x*h.y*g.z, g.x*g.y*h.z, h.x*g.y*h.z, g.x*h.y*h.z, h.x*h.y*h.z);
    mat3 rest = mat3(0.0), cur = mat3(0.0); vec3 move = vec3(0.0);
    for (int i = 0; i < 8; i++){
      int k = int((i < 4 ? aC0[i] : aC1[i - 4]) + 0.5);
      vec3 s = vec3((i & 1) == 1 ? 1.0 : -1.0, (i & 2) == 2 ? 1.0 : -1.0, (i & 4) == 4 ? 1.0 : -1.0);
      vec3 c = vec3(s.x > 0.0 ? h.x : g.x, s.y > 0.0 ? h.y : g.y, s.z > 0.0 ? h.z : g.z);
      vec3 d = vec3(s.x*c.y*c.z, s.y*c.x*c.z, s.z*c.x*c.y);
      vec3 a = texelFetch(u_cage, ivec2(k, 0), 0).xyz, t = texelFetch(u_cage, ivec2(k, 1), 0).xyz, b = a + t;
      rest += outerProduct(a, d); cur += outerProduct(b, d); move += t*w[i];
    }
    mat3 F = cur*inverse(rest); float det = determinant(F);
    p += move;
    if (abs(det) > 0.02) n = normalize(transpose(inverse(F))*n);
    vDent = abs(clamp(det - 1.0, -1.0, 1.0));
  }
  mat4 m = u_model*u_hinge;
  vW = (m*vec4(p, 1.0)).xyz; vN = mat3(m)*n; gl_Position = u_vp*vec4(vW, 1.0);
}`;

const SKIN = `
uniform int u_part; uniform int u_mask; uniform vec4 u_arch[4]; uniform float u_archIn;
uniform vec4 u_shape[24]; uniform vec4 u_shapeB[24]; uniform int u_nShape;
float roundBox(vec2 p, vec2 c, vec2 h, float r){ vec2 q = abs(p - c) - h + r; return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r; }
vec2 skinPoint(vec4 b){ return b.y < 0.5 ? vL.zy : b.y < 1.5 ? vL.xz : vL.xy; }
bool onSide(vec4 b){ return b.z == 0.0 || (b.y < 0.5 ? vNl.x*b.z > 0.35 : b.y < 1.5 ? vNl.y > 0.25 : vNl.z*b.z > 0.0 && abs(vNl.x) < 0.45); }
float shapeDist(int i){
  vec4 a = u_shape[i], b = u_shapeB[i]; vec2 p = skinPoint(b);
  if (b.y > 1.5) p.x *= 1.0 + b.w*(p.y - a.y);
  float d = roundBox(p, a.xy, a.zw, min(0.07, min(a.z, a.w)*0.6));
  return b.x < 0.0 && b.y < 0.5 ? max(d, 0.8*(b.w - vSkin.x)) : d;
}
`;

const VS_FS = `#version 300 es
out vec2 vUv;
void main(){ vec2 p = vec2(gl_VertexID == 1 ? 3.0 : -1.0, gl_VertexID == 2 ? 3.0 : -1.0); vUv = p*0.5 + 0.5; gl_Position = vec4(p, 0.0, 1.0); }`;

const FS_DEPTH = `#version 300 es
precision mediump float;
void main(){}`;

const FS_SKY = `#version 300 es
` + COMMON + `
uniform vec3 u_cR, u_cU, u_cF; uniform vec2 u_tanA;
in vec2 vUv; out vec4 o;
void main(){
  vec2 q = vUv*2.0 - 1.0;
  vec3 d = normalize(u_cF + q.x*u_tanA.x*u_cR + q.y*u_tanA.y*u_cU);
  vec3 c = envL(d);
  float cs = dot(d, u_sunDir);
  if (d.y > -0.01) c += u_sunIll*sunT(u_sunDir.y)*smoothstep(0.99997, 0.999985, cs)*300.0;
  o = vec4(c, 1.0);
}`;

const FS_CUBE = `#version 300 es
` + COMMON + `
uniform int u_face; uniform float u_size;
out vec4 o;
void main(){
  vec2 sc = gl_FragCoord.xy/u_size*2.0 - 1.0; float u = sc.x, v = sc.y; vec3 d;
  if (u_face == 0) d = vec3(1.0, -v, -u);
  else if (u_face == 1) d = vec3(-1.0, -v, u);
  else if (u_face == 2) d = vec3(u, 1.0, v);
  else if (u_face == 3) d = vec3(u, -1.0, -v);
  else if (u_face == 4) d = vec3(u, -v, 1.0);
  else d = vec3(-u, -v, -1.0);
  o = vec4(envL(normalize(d)), 1.0);
}`;

const LIGHTING = `
uniform vec3 u_cam;
uniform vec3 u_sunE;
uniform samplerCube u_env; uniform float u_envMax;
uniform highp sampler2DShadow u_shadow; uniform mat4 u_shadowM; uniform float u_shTexel;
uniform vec3 u_hlPos, u_hlDir, u_hlCol; uniform vec4 u_hlCone;
uniform vec4 u_ao[3]; uniform vec2 u_aoRot[3]; uniform int u_nAo;
uint hsh(uint x){ x ^= x >> 16; x *= 0x7feb352du; x ^= x >> 15; x *= 0x846ca68bu; x ^= x >> 16; return x; }
float h01(uvec2 c, uint s){ return float(hsh(c.x*0x9E3779B1u ^ hsh(c.y + s*0x85EBCA77u)) & 0xFFFFFFu)*(1.0/16777216.0); }
float hn(vec3 p){ uvec3 q = uvec3(ivec3(p)); return float(hsh(q.x ^ hsh(q.y ^ hsh(q.z))) & 0xFFFFFFu)*(1.0/16777216.0); }
float vnoise(vec3 p){
  vec3 i = floor(p), f = fract(p); f = f*f*(3.0 - 2.0*f);
  return mix(mix(mix(hn(i), hn(i + vec3(1,0,0)), f.x), mix(hn(i + vec3(0,1,0)), hn(i + vec3(1,1,0)), f.x), f.y),
             mix(mix(hn(i + vec3(0,0,1)), hn(i + vec3(1,0,1)), f.x), mix(hn(i + vec3(0,1,1)), hn(i + vec3(1,1,1)), f.x), f.y), f.z);
}
float fbm(vec3 p){ float a = 0.5, s = 0.0; for (int i = 0; i < 4; i++){ s += a*vnoise(p); p = p*2.03 + 1.7; a *= 0.5; } return s/0.9375; }
float lum(vec3 c){ return dot(c, vec3(0.2126, 0.7152, 0.0722)); }
float D_GGX(float NoH, float a){ float a2 = a*a; float d = NoH*NoH*(a2 - 1.0) + 1.0; return a2/(PI*d*d); }
float D_GGXaniso(float ToH, float BoH, float NoH, float at, float ab){ float a2 = at*ab; vec3 v = vec3(ab*ToH, at*BoH, a2*NoH); float w = a2/dot(v, v); return a2*w*w/PI; }
float V_Smith(float NoV, float NoL, float a){ float a2 = a*a; float gv = NoL*sqrt(NoV*NoV*(1.0 - a2) + a2); float gl = NoV*sqrt(NoL*NoL*(1.0 - a2) + a2); return 0.5/max(gv + gl, 1e-5); }
vec3 F_Schlick(vec3 f0, float c){ return f0 + (1.0 - f0)*pow(1.0 - c, 5.0); }
vec2 envBRDF(float r, float NoV){
  const vec4 c0 = vec4(-1.0, -0.0275, -0.572, 0.022); const vec4 c1 = vec4(1.0, 0.0425, 1.04, -0.04);
  vec4 r4 = r*c0 + c1; float a004 = min(r4.x*r4.x, exp2(-9.28*NoV))*r4.x + r4.y;
  return vec2(-1.04, 1.04)*a004 + r4.zw;
}
float remapR(float r){ return clamp((r - 0.08)/0.92, 0.0, 1.0); }
vec3 envSpec(vec3 R, float r){ return textureLod(u_env, R, r*u_envMax).rgb; }
vec3 envDiff(vec3 n){ return textureLod(u_env, n, u_envMax).rgb; }
float shadowAt(vec3 w, vec3 n){
  vec4 s = u_shadowM*vec4(w + n*0.03, 1.0); vec3 p = s.xyz/s.w*0.5 + 0.5;
  if (p.x < 0.0 || p.y < 0.0 || p.x > 1.0 || p.y > 1.0 || p.z > 1.0) return 1.0;
  float sum = 0.0;
  for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) sum += texture(u_shadow, vec3(p.xy + vec2(float(i), float(j))*u_shTexel, p.z - 0.0008));
  return sum/9.0;
}
void headlight(vec3 w, out vec3 l, out vec3 E){
  vec3 L = u_hlPos - w; float d = length(L); l = L/max(d, 1e-4);
  float spot = smoothstep(u_hlCone.y, u_hlCone.x, dot(-l, u_hlDir));
  float att = pow(clamp(1.0 - d/u_hlCone.z, 0.0, 1.0), u_hlCone.w)/max(d*d, 0.04);
  E = u_hlCol*spot*att;
}
`;

const FS_BODY = `#version 300 es
` + COMMON + LIGHTING + `
in vec3 vW; in vec3 vN; in float vE; in vec3 vL; in vec3 vNl; in float vDent; in vec3 vSkin;
uniform mat4 u_model, u_hinge;
uniform highp sampler2DArray u_crumple; uniform vec4 u_crA, u_crB;
` + SKIN + `
out vec4 o;
uniform int u_debug; uniform int u_kind;
uniform float u_L_step, u_L_wear, u_L_dirt, u_L_flakes, u_L_coat, u_L_film, u_L_wet, u_L_specaa, u_L_aniso;
uniform vec3 u_rCol; uniform vec2 u_rMetal, u_rRough, u_matA; uniform vec3 u_rCoat; uniform float u_rBaseRough;
uniform vec4 u_rFlake; uniform vec2 u_rFilm; uniform vec4 u_rSpec; uniform float u_rAniso, u_rWear, u_rDirt; uniform vec3 u_rEmis;
uniform vec4 u_step;
uniform vec4 u_wearP; uniform vec3 u_primerCol, u_bareCol;
uniform vec4 u_flk; uniform float u_flkRough;
uniform float u_dirt, u_mud; uniform vec3 u_dirtCol, u_mudCol;
uniform vec4 u_dlBase, u_dlLight, u_dlMed, u_dlHeavy, u_dlMud;
uniform vec4 u_dWin; uniform vec2 u_dAlbW; uniform vec4 u_dRDW; uniform vec4 u_dDamp; uniform vec2 u_dTG;
uniform vec4 u_wetP; uniform vec4 u_rainW; uniform float u_soak;
uniform vec2 u_saa;
uniform sampler2D u_film; uniform float u_filmMaxT;
uniform vec4 u_rr; uniform vec3 u_rrE; uniform vec3 u_paint; uniform vec4 u_lens;

float rrT(float c){ return 0.96*(1.0 - pow(1.0 - clamp(c, 0.0, 1.0), 5.0)); }
float rrG1(float tan2, float a){ return 2.0/(1.0 + sqrt(1.0 + a*a*tan2)); }
vec3 retroLobe(vec3 n, vec3 v, vec3 w, float r){
  vec3 L = u_hlPos - w; float d2 = dot(L, L); vec3 l = L*inversesqrt(max(d2, 1e-8));
  float NoL = dot(n, l); if (NoL <= 0.0) return vec3(0.0);
  float NoV = max(dot(n, v), 0.05);
  float cone = pow(max(dot(-l, u_hlDir), 0.0), 4.0);
  vec3 E = u_rrE*cone/max(1.0, d2);
  float a = max(r*r, 0.001);
  float c = clamp(dot(l, v), 0.0, 1.0);
  float den = c*c*(a*a - 1.0) + 1.0;
  float D = a*a/(PI*den*den);
  float ct2 = max(1.0 - (1.0 - NoL*NoL)*(4.0/9.0), 1e-4);
  float G = rrG1((1.0 - ct2)/ct2, a)*rrG1((1.0 - NoV*NoV)/(NoV*NoV), a);
  return E*rrT(NoL)*rrT(NoV)*D*G*NoL/NoV;
}

float layerAmt(vec4 L, float x){ return L.z*pow(smoothstep(L.x, max(L.y, L.x + 1e-5), x), L.w); }
float cover(float n, float a){ return smoothstep(0.0, 0.25, n - 0.65 + 0.6*a); }
vec3 screen(vec3 a, vec3 b){ return 1.0 - (1.0 - a)*(1.0 - b); }
vec3 coatedF0(vec3 f0){ vec3 s = sqrt(clamp(f0, 0.0, 0.99)); vec3 n = (1.0 + s)/(1.0 - s); vec3 r = (n - 1.5)/(n + 1.5); return r*r; }

float gFilmW;
float gFilmT;
vec3 filmR(float c){ return texture(u_film, vec2(clamp(c, 0.0, 1.0), clamp(gFilmT/u_filmMaxT, 0.0, 1.0))).rgb; }
vec3 fres(vec3 f0, float c){ vec3 f = F_Schlick(f0, c); return gFilmW > 0.0 ? mix(f, filmR(c), gFilmW) : f; }

vec3 specLobe(vec3 n, vec3 v, vec3 l, float r, vec3 f0, float an, vec3 T, vec3 Bt, bool useFilm){
  float NoL = dot(n, l); if (NoL <= 0.0) return vec3(0.0);
  vec3 h = normalize(v + l); float NoV = max(dot(n, v), 1e-4); float NoH = max(dot(n, h), 0.0); float VoH = max(dot(v, h), 0.0);
  float a = max(r*r, 0.0009);
  float D = an > 0.0 ? D_GGXaniso(dot(T, h), dot(Bt, h), NoH, max(a*(1.0 + an), 0.001), max(a*(1.0 - an), 0.001)) : D_GGX(NoH, a);
  vec3 Fr = useFilm ? fres(f0, VoH) : F_Schlick(f0, VoH);
  return D*V_Smith(NoV, NoL, a)*Fr*NoL;
}

void flakes(vec2 p, float cov, float tilt, vec3 n, vec3 T, vec3 Bt, out float m, out vec3 fn, out float tiltOut){
  m = 0.0; fn = n; tiltOut = 0.0; vec2 ip = floor(p); float best = 1.0;
  for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++){
    vec2 c = ip + vec2(float(i), float(j)); uvec2 hc = uvec2(ivec2(c));
    if (h01(hc, 0u) > cov) continue;
    vec2 d = (p - c - vec2(h01(hc, 1u), h01(hc, 2u)))*2.0; float d2 = dot(d, d);
    if (d2 < best){
      best = d2; float ang = 6.2831853*h01(hc, 3u); float t = tilt*sqrt(h01(hc, 4u));
      fn = normalize(n + t*(cos(ang)*T + sin(ang)*Bt)); m = 1.0 - smoothstep(0.8, 1.0, d2); tiltOut = h01(hc, 3u);
    }
  }
}

void main(){
  vec3 ng = normalize(vN); if (!gl_FrontFacing) ng = -ng;
  vec3 v = normalize(u_cam - vW); float dist = length(u_cam - vW);
  vec3 dnx = dFdx(ng), dny = dFdy(ng);
  float saa = u_L_specaa*sqrt(min((dot(dnx, dnx) + dot(dny, dny))*(1.0/(2.0*PI))*(1.0 + u_saa.x), u_saa.y));
  vec3 an3 = abs(vNl); vec2 uv; vec3 T;
  if (an3.x > an3.y && an3.x > an3.z){ uv = vL.zy; T = vec3(0.0, 0.0, 1.0); }
  else if (an3.y > an3.z){ uv = vL.xz; T = vec3(1.0, 0.0, 0.0); }
  else { uv = vL.xy; T = vec3(1.0, 0.0, 0.0); }
  T = mat3(u_model)*T;
  T = normalize(T - ng*dot(ng, T)); vec3 Bt = cross(ng, T);
  float cell = max(u_rFlake.y*u_flk.x, 1e-5);
  vec2 fp = uv/cell;
  float cpp = max(length(dFdx(fp)), length(dFdy(fp)));
  vec3 n = ng;
  float seam = 0.0, crRough = 0.0;
  if (u_mask > 0){
    if (u_mask == 1) for (int i = 0; i < 4; i++){
      if (u_arch[i].z <= 0.0) continue;
      float ad = length(vL.zy - u_arch[i].xy) - u_arch[i].z;
      if (ad < 0.0 && abs(vL.x) > u_archIn) discard;
      seam = max(seam, 0.6*(1.0 - smoothstep(0.0, 0.012, ad))*step(u_archIn, abs(vL.x)));
    }
    bool inside = u_part == 0;
    for (int i = 0; i < u_nShape; i++){
      vec4 b = u_shapeB[i];
      if (!onSide(b)) continue;
      float d = shapeDist(i);
      if (b.x < 0.0){
        if (u_mask != 3) continue;
        if (d < 0.0) discard;
        seam = max(seam, 1.0 - smoothstep(0.018, 0.022 + fwidth(d), d));
      } else {
        if (b.x > 19.5){ if (d < 0.0 && u_mask == 1) seam = 1.0; continue; }
        int part = int(b.x + 0.5); bool open = part > 10; if (open) part -= 10;
        if (part > 0 && d < 0.0){ if (u_part == part) inside = true; else if (u_part == 0 && open) discard; }
        float fw2 = max(fwidth(d), 1e-4);
        seam = max(seam, 1.0 - smoothstep(0.0025, 0.0045 + fw2, abs(d)));
      }
    }
    if (!inside) discard;
  }
  if (vDent > 1e-4 && u_kind != 3){
    float warp = vnoise(vec3(uv*0.48*24.0, 3.0));
    vec2 cu = uv + (0.072*warp - 0.036);
    float x = 5.0*vDent;
    float s0 = clamp(pow(x, u_crA.y)*u_crA.z, 0.0, 1.0), s1 = clamp(pow(x, u_crB.y)*u_crB.z, 0.0, 1.0);
    vec3 c0 = texture(u_crumple, vec3(cu*u_crA.x, 0.0)).xyz*2.0 - 1.0, c1 = texture(u_crumple, vec3(cu*u_crB.x, 1.0)).xyz*2.0 - 1.0;
    vec2 cx = c0.xy*s0 + c1.xy*s1;
    vec3 T0 = normalize(T - ng*dot(ng, T));
    n = normalize(ng + cx.x*T0 + cx.y*cross(ng, T0));
    n = normalize(n + v*max(0.0, 0.12 - dot(n, v)));
    crRough = (c0.z*s0 + c1.z*s1)*u_crA.w;
  }
  float wetv = u_wet*u_L_wet;

  vec3 alb; float metal, rough, coatS, coatR, flkStr = 0.0, filmW = 0.0; vec3 f0d;
  float w1 = 0.0, w2 = 0.0, dA = 0.0, mA = 0.0, rainS = 0.0, rainV = 0.0;
  float an = 0.0;
  float rrM = 0.0, ceM = 0.0;
  if (u_kind == 3){
    float nA = fbm(vW*1.3), nB = vnoise(vW*25.0);
    alb = vec3(0.075, 0.072, 0.068)*(0.75 + 0.5*nA)*(0.85 + 0.3*nB);
    metal = 0.0; rough = 0.85; coatS = 0.0; coatR = 0.0; f0d = vec3(0.04);
    if (u_rr.x > 0.5){
      float fx = max(fwidth(vW.x), 1e-4), fz = max(fwidth(vW.z), 1e-4);
      float dash = smoothstep(0.06 + fx, 0.06 - fx, abs(vW.x + 1.75))*smoothstep(-fz, fz, 3.0 - mod(vW.z + 1.0, 9.0));
      float edge = smoothstep(0.075 + fx, 0.075 - fx, abs(vW.x - 3.6));
      float wear = smoothstep(0.25, 0.55, vnoise(vW*vec3(9.0, 1.0, 2.0)));
      rrM = max(dash, edge)*(0.55 + 0.45*wear);
      vec2 q = vec2(vW.x + 1.75, mod(vW.z - 3.25, 6.5) - 3.25);
      ceM = (1.0 - smoothstep(0.05, 0.05 + 2.0*fx, abs(q.x)))*(1.0 - smoothstep(0.05, 0.05 + 2.0*fz, abs(q.y)))*step(-1.0, vW.z);
      alb = mix(alb, u_paint, rrM);
      rough = mix(rough, 0.6, rrM);
      alb = mix(alb, vec3(0.9, 0.55, 0.08)*0.5, ceM);
      rough = mix(rough, 0.2, ceM);
    }
    float por = clamp((rough - 0.3)/0.7, 0.0, 1.0);
    float lum = dot(alb, vec3(0.2126, 0.7152, 0.0722));
    alb *= 1.0 - mix(0.35, 0.65, clamp(lum*4.0, 0.0, 1.0))*por*wetv;
    rough = mix(rough, u_wetP.x, wetv*(0.15 + 0.85*(1.0 - por)));
    float hgt = clamp(0.5 + 0.9*(fbm(vW*2.2) - 0.5) + 0.35*(vnoise(vW*9.0) - 0.5), 0.0, 1.0);
    float lvl = clamp((u_soak*u_L_wet - 0.1)/0.9, 0.0, 1.0)*0.88;
    float pmask = clamp(2.0*fbm(vW*0.25 + 3.0) - 0.5, 0.0, 1.0);
    float pm = clamp((lvl - hgt)/0.05, 0.0, 1.0)*pmask*step(0.997, ng.y);
    alb *= 1.0 - 0.8*pm; rough = mix(rough, 0.02, pm);
    vec2 rp = vec2(vnoise(vW*30.0), vnoise(vW*30.0 + 17.0)) - 0.5;
    n = normalize(mix(n, normalize(ng + vec3(rp.x, 0.0, rp.y)*0.08*wetv), pm));
    if (ceM > 0.0) n = normalize(mix(n, normalize(vec3(0.0, 0.3, vW.z > u_hlPos.z ? -1.0 : 1.0)), ceM));
    float ao = 1.0;
    for (int i = 0; i < 3; i++){ if (i >= u_nAo) break; vec2 e = vW.xz - u_ao[i].xy; vec2 q = abs(vec2(e.x*u_aoRot[i].x - e.y*u_aoRot[i].y, e.x*u_aoRot[i].y + e.y*u_aoRot[i].x)) - u_ao[i].zw; float sd = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0); ao *= 1.0 - 0.6*exp(-max(sd, 0.0)*5.0); }
    alb *= ao;
  } else {
    alb = u_rCol;
    if (u_L_step > 0.5){
      float d = fbm(vL*1.7);
      alb *= mix(1.0, 0.5 + d, u_step.z);
      alb = mix(alb, screen(alb, vec3(d*0.5)), u_step.w);
      float bl = u_step.x*u_step.y*clamp(ng.y, 0.0, 1.0);
      alb = mix(alb, screen(alb, vec3(lum(alb))), bl);
    }
    metal = mix(u_rMetal.x, u_rMetal.y, u_matA.x);
    vec2 rr = u_rBaseRough >= 0.0 ? vec2(u_rBaseRough) : u_rRough;
    rough = mix(rr.x, rr.y, u_matA.y);
    if (u_kind == 2 && u_lens.x > 0.5 && metal > 0.5) rough = u_lens.w;
    coatS = u_rCoat.x*u_L_coat; coatR = u_rCoat.y;
    f0d = u_rSpec.w > 0.5 ? u_rSpec.rgb : vec3(0.04 + 0.04*u_rCoat.z);
    flkStr = u_rFlake.w*u_L_flakes*step(1e-4, u_rFlake.y)*step(1e-4, u_rFlake.x);
    flkStr *= exp(-u_flk.z*dist); if (flkStr < u_flk.w) flkStr = 0.0;
    flkStr *= 1.0 - smoothstep(0.5, 1.0, cpp);
    filmW = u_L_film*step(1.001, u_rFilm.x)*step(1e-4, u_rFilm.y);
    an = u_rAniso*u_L_aniso;

    if (u_L_wear > 0.5 && u_rWear > 0.5){
      float s = fbm(vL*u_wearP.y*0.5)*0.75 + vE*0.9;
      float t = 1.7 - 1.6*u_wearP.x;
      float a1 = smoothstep(t, t + 0.05, s), a2 = smoothstep(t + 0.15, t + 0.2, s);
      w2 = a2; w1 = a1 - a2;
      float w0 = 1.0 - a1;
      alb = alb*w0 + u_primerCol*w1 + u_bareCol*w2;
      metal = metal*w0 + 1.0*w2;
      rough = rough*w0 + u_wearP.z*w1 + u_wearP.w*w2;
      f0d = f0d*w0 + vec3(0.04)*(w1 + w2);
      coatS *= w0; flkStr *= w0; filmW *= w0; an *= w0;
    }

    if (u_L_wet > 0.5 && wetv > 0.0){
      float up = clamp(ng.y, 0.0, 1.0);
      rainS = smoothstep(u_rainW.x, u_rainW.y, wetv + (vnoise(vL*40.0) - 0.5)*1.6 + 0.4)*up;
      float side = 1.0 - abs(ng.y);
      rainV = smoothstep(u_rainW.z, u_rainW.w, wetv + (fbm(vec3(vL.x*14.0, vL.y*0.9, vL.z*14.0)) - 0.5)*1.4)*side;
    }

    if (u_L_dirt > 0.5 && u_rDirt > 0.5){
      vec3 q = vL*u_dTG.x*0.5;
      float grad = mix(1.0, 1.0 - smoothstep(0.3, 1.5, vL.y), u_dTG.y);
      float nL = fbm(q), nM = fbm(q*1.9 + 7.1), nH = fbm(q*0.6 + 3.3);
      float aB = layerAmt(u_dlBase, u_dirt), aL = layerAmt(u_dlLight, u_dirt), aM = layerAmt(u_dlMed, u_dirt), aH = layerAmt(u_dlHeavy, u_dirt);
      dA = max(max(aB, aL*cover(nL, aL)), max(aM*cover(nM, aM), aH*cover(nH, aH)))*grad;
      dA *= 1.0 - 0.6*rainV;
      float aMud = layerAmt(u_dlMud, u_mud);
      mA = aMud*cover(fbm(q*1.3 + 11.0), aMud + 0.3)*(1.0 - smoothstep(0.3, 0.95, vL.y));
      vec3 dcol = u_dirtCol*mix(1.0, u_dDamp.w, wetv);
      float drough = mix(mix(u_dRDW.x, u_dRDW.y, nL), mix(u_dRDW.z, u_dRDW.w, nL), wetv);
      alb = mix(alb, dcol, smoothstep(u_dAlbW.x, u_dAlbW.y, dA));
      metal *= 1.0 - smoothstep(u_dWin.x, u_dWin.y, dA);
      rough = mix(rough, drough, smoothstep(u_dWin.z, u_dWin.w, dA));
      coatS *= 1.0 - u_dDamp.x*dA;
      coatR = mix(coatR, drough, u_dDamp.y*dA);
      flkStr *= 1.0 - u_dDamp.z*dA;
      alb = mix(alb, u_mudCol*mix(1.0, u_dDamp.w, wetv), mA);
      rough = mix(rough, drough, mA); metal *= 1.0 - mA; coatS *= 1.0 - mA; flkStr *= 1.0 - mA; filmW *= 1.0 - max(dA, mA);
    }

    if (u_L_wet > 0.5){
      if (coatS > 0.01) coatR = mix(coatR, min(coatR, u_wetP.x), wetv);
      else rough = mix(rough, min(rough, u_wetP.x), wetv);
      rough = mix(rough, 0.05, rainS*0.8);
      coatR = mix(coatR, 0.05, rainS*0.8);
    }
  }

  if (u_mask > 0 && !gl_FrontFacing){ alb = vec3(0.012); metal = 0.0; rough = 0.8; coatS = 0.0; flkStr = 0.0; f0d = vec3(0.02); }
  if (seam > 0.0){ alb = mix(alb, vec3(0.012), seam); metal *= 1.0 - seam; rough = mix(rough, 0.8, seam); coatS *= 1.0 - seam; flkStr *= 1.0 - seam; f0d = mix(f0d, vec3(0.02), seam); filmW *= 1.0 - seam; }
  rough = clamp(rough + saa + crRough, 0.0, 1.0);
  coatR = clamp(coatR + saa, 0.0, 1.0);
  gFilmW = filmW; gFilmT = u_rFilm.y;

  float fm = 0.0; vec3 fn = n; float ftilt = 0.0;
  if (flkStr > 0.0) flakes(fp, u_rFlake.x, u_rFlake.z*u_flk.y, n, T, Bt, fm, fn, ftilt);
  float fw = fm*clamp(flkStr, 0.0, 1.0);

  vec3 diffC = alb*(1.0 - metal);
  if (u_L_wet > 0.5 && u_kind != 3) diffC *= 1.0 - u_wetP.y*wetv*(1.0 - coatS)*(1.0 - metal);
  vec3 F0 = mix(f0d, alb, metal);
  vec3 F0b = mix(F0, coatedF0(F0), coatS);
  vec3 F0f = max(F0b, alb);
  float coatF0 = 0.04 + 0.04*u_rCoat.z;

  float NoV = max(dot(n, v), 1e-4);
  vec3 Ls[2]; vec3 Es[2];
  Ls[0] = u_sunDir; Es[0] = u_sunE*shadowAt(vW, ng);
  headlight(vW, Ls[1], Es[1]);
  vec3 baseSpec = vec3(0.0), diff = vec3(0.0), coatSpec = vec3(0.0);
  for (int i = 0; i < 2; i++){
    vec3 l = Ls[i]; vec3 E = Es[i];
    if (dot(E, E) <= 0.0) continue;
    float NoL = max(dot(n, l), 0.0);
    diff += diffC/PI*NoL*E;
    vec3 sb = specLobe(n, v, l, rough, F0b, an, T, Bt, true);
    if (fw > 0.0) sb = mix(sb, specLobe(fn, v, l, u_flkRough, F0f, 0.0, T, Bt, true), fw);
    baseSpec += sb*E;
    if (coatS > 0.0) coatSpec += specLobe(n, v, l, coatR, vec3(coatF0), 0.0, T, Bt, false)*E;
  }
  diff += diffC*envDiff(n);
  vec3 R = reflect(-v, n);
  if (an > 0.0){ vec3 at = cross(Bt, v); vec3 bn = normalize(mix(n, cross(at, Bt), an*0.5)); R = reflect(-v, bn); }
  vec2 ab = envBRDF(remapR(rough), NoV);
  vec3 Fe = gFilmW > 0.0 ? mix(F0b*ab.x + ab.y, filmR(NoV)*(ab.x + ab.y), gFilmW) : F0b*ab.x + ab.y;
  vec3 eb = envSpec(R, rough)*Fe;
  if (fw > 0.0){ vec3 Rf = reflect(-v, fn); vec2 abf = envBRDF(remapR(u_flkRough), max(dot(fn, v), 1e-4)); eb = mix(eb, envSpec(Rf, u_flkRough)*(F0f*abf.x + abf.y), fw); }
  baseSpec += eb;
  if (coatS > 0.0){ vec2 abc = envBRDF(remapR(coatR), NoV); coatSpec += envSpec(R, coatR)*(coatF0*abc.x + abc.y); }
  float Fc = F_Schlick(vec3(coatF0), NoV).x;
  vec3 baseLit = diff + baseSpec;
  vec3 col = coatS*coatSpec + (1.0 - coatS*Fc)*baseLit;
  if (u_kind == 3 && rrM + ceM > 0.0){
    col += alb*retroLobe(n, v, vW, u_rr.y)*rrM;
    col += alb*retroLobe(n, v, vW, u_rr.z)*u_rr.w*ceM;
  }
  if (u_kind == 2){
    if (u_lens.x > 0.5){
      float Fl = F_Schlick(vec3(u_lens.y), NoV).x;
      vec3 lensSpec = vec3(0.0);
      for (int i = 0; i < 2; i++){ if (dot(Es[i], Es[i]) > 0.0) lensSpec += specLobe(ng, v, Ls[i], u_lens.z, vec3(u_lens.y), 0.0, T, Bt, false)*Es[i]; }
      vec2 abl = envBRDF(remapR(u_lens.z), max(dot(ng, v), 1e-4));
      lensSpec += envSpec(reflect(-v, ng), u_lens.z)*(u_lens.y*abl.x + abl.y);
      col = (1.0 - Fl)*(col + u_rEmis) + lensSpec;
    } else col += u_rEmis;
  }

  if (u_debug == 1) col = alb;
  else if (u_debug == 2) col = fw > 0.0 ? vec3(fw)*mix(vec3(1.0, 0.6, 0.2), vec3(0.2, 0.6, 1.0), ftilt) : vec3(0.02)*step(1.0, cpp);
  else if (u_debug == 3) col = coatS*coatSpec;
  else if (u_debug == 4) col = gFilmW > 0.0 ? filmR(NoV)*2.0*gFilmW : vec3(0.0);
  else if (u_debug == 5) col = vec3(dA, mA, max(rainS, rainV));
  else if (u_debug == 6) col = vec3(1.0 - w1 - w2)*0.25 + vec3(0.0, w1, w2);
  else if (u_debug == 7) col = vec3(rough, coatS > 0.0 ? coatR : 0.0, 0.0);
  else if (u_debug == 8) col = vec3(metal);
  else if (u_debug == 9) col = n*0.5 + 0.5;
  o = vec4(col, 1.0);
}`;

const FS_GLASS = `#version 300 es
` + COMMON + LIGHTING + `
in vec3 vW; in vec3 vN; in float vE; in vec3 vL; in vec3 vNl; in float vDent; in vec3 vSkin;
out vec4 o;
` + SKIN + `
uniform int u_gpass; uniform int u_crack; uniform float u_crackSeed; uniform vec4 u_tint; uniform vec3 u_splitCol; uniform float u_split, u_splitY;
uniform vec4 u_gd; uniform float u_gTransl; uniform float u_dirt; uniform vec3 u_dirtCol; uniform float u_dTile; uniform int u_debug;
vec2 cellPoint(vec2 c){ uvec2 q = uvec2(ivec2(c) + 4096); return vec2(h01(q, 11u), h01(q, 12u)); }
vec3 shards(vec2 p){
  vec2 ip = floor(p); float a = 9.0, b = 9.0, id = 0.0;
  for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++){
    vec2 c = ip + vec2(float(i), float(j)); float d = length(p - c - cellPoint(c));
    if (d < a){ b = a; a = d; id = h01(uvec2(ivec2(c) + 4096), 13u); } else b = min(b, d);
  }
  return vec3(a, b - a, id);
}
void main(){
  vec3 n = normalize(vN); if (!gl_FrontFacing) n = -n;
  float craze = 0.0;
  if (u_mask == 2){
    float d = shapeDist(u_part);
    if (!onSide(u_shapeB[u_part]) || d > 0.0) discard;
    vec2 q = skinPoint(u_shapeB[u_part]);
    if (u_crack > 0){
      vec3 s = shards(q*(u_crack == 2 ? 22.0 : 34.0) + u_crackSeed);
      if (u_crack == 2 && -d > 0.015 + 0.10*s.z*s.z*vnoise(vec3(q*5.0, u_crackSeed))) discard;
      vec2 hit = u_shape[u_part].xy + (vec2(h01(uvec2(u_part, 5), 1u), h01(uvec2(u_part, 6), 1u)) - 0.5)*u_shape[u_part].zw;
      vec2 e = q - hit; float r = length(e), a = atan(e.y, e.x);
      float ray = 1.0 - smoothstep(0.0, 0.004/max(r, 0.02), abs(fract(a*1.75 + 0.15*vnoise(vec3(e*9.0, 1.0))) - 0.5));
      float ring = 1.0 - smoothstep(0.0, 0.05, abs(fract(r*7.0 + 0.4*vnoise(vec3(a*2.0, r*3.0, 2.0))) - 0.5));
      craze = clamp((1.0 - smoothstep(0.02, 0.08, s.y))*0.55*exp(-r*1.5) + 0.8*ray*exp(-r*0.9) + 0.5*ring*exp(-r*2.2), 0.0, 1.0);
      n = normalize(n + (vec3(h01(uvec2(ivec2(floor(q*34.0)) + 4096), 3u), s.z, h01(uvec2(ivec2(floor(q*34.0)) + 4096), 4u)) - 0.5)*0.10);
    }
  }
  vec3 v = normalize(u_cam - vW); float NoV = max(dot(n, v), 1e-3);
  float F = 0.04 + 0.96*pow(1.0 - NoV, 5.0);
  vec3 tint = mix(vec3(1.0), u_tint.rgb, u_tint.a);
  if (u_split > 0.5 && vL.y > u_splitY && vNl.z > 0.2) tint = mix(vec3(1.0), u_splitCol, 0.75);
  float gm = fbm(vL*u_dTile*0.65);
  float gx = u_dirt*(0.4 + 0.8*gm)*(1.0 - 0.5*smoothstep(1.0, 1.4, vL.y));
  float gA = smoothstep(u_gd.x, u_gd.y, gx);
  float r = mix(0.03, u_gd.w, gA);
  vec3 trans = tint*(1.0 - F)*(1.0 - gA*u_gd.z);
  vec3 R = reflect(-v, n);
  vec2 ab = envBRDF(remapR(r), NoV);
  vec3 add = envSpec(R, r)*(0.04*ab.x + ab.y);
  float sh = shadowAt(vW, n);
  float NoL = max(dot(n, u_sunDir), 0.0);
  if (NoL > 0.0){
    vec3 h = normalize(v + u_sunDir); float a = max(r*r, 0.0009);
    add += D_GGX(max(dot(n, h), 0.0), a)*V_Smith(NoV, NoL, a)*F_Schlick(vec3(0.04), max(dot(v, h), 0.0))*NoL*u_sunE*sh;
  }
  add += gA*u_dirtCol*(envDiff(n) + u_sunE*sh*NoL/PI)*u_gTransl;
  trans *= 1.0 - 0.75*craze; add += craze*0.35*(envDiff(n) + u_sunE*sh*NoL/PI);
  if (u_debug != 0 && u_debug != 3){ trans = vec3(1.0); add = vec3(0.0); }
  o = vec4(u_gpass == 0 ? trans : add, 1.0);
}`;

const FS_DOWN = `#version 300 es
precision highp float;
uniform sampler2D u_src; uniform vec2 u_tx; uniform float u_k, u_exp;
in vec2 vUv; out vec4 o;
vec3 tap(float x, float y){ return texture(u_src, vUv + vec2(x, y)*u_tx).rgb; }
float wgt(vec3 c){ return 1.0/(1.0 + u_k*dot(c, vec3(0.2126, 0.7152, 0.0722))*u_exp); }
void main(){
  vec3 a = tap(-2.0,-2.0), b = tap(0.0,-2.0), c = tap(2.0,-2.0);
  vec3 d = tap(-1.0,-1.0), e = tap(1.0,-1.0);
  vec3 f = tap(-2.0, 0.0), g = tap(0.0, 0.0), h = tap(2.0, 0.0);
  vec3 i = tap(-1.0, 1.0), j = tap(1.0, 1.0);
  vec3 k = tap(-2.0, 2.0), l = tap(0.0, 2.0), m = tap(2.0, 2.0);
  vec3 q[5] = vec3[5]((d + e + i + j)*0.25, (a + b + f + g)*0.25, (b + c + g + h)*0.25, (f + g + k + l)*0.25, (g + h + l + m)*0.25);
  float s[5] = float[5](0.5, 0.125, 0.125, 0.125, 0.125);
  vec3 acc = vec3(0.0); float wsum = 0.0;
  for (int n = 0; n < 5; n++){ float w = s[n]*wgt(q[n]); acc += q[n]*w; wsum += w; }
  o = vec4(acc/max(wsum, 1e-6), 1.0);
}`;

const FS_UP = `#version 300 es
precision highp float;
uniform sampler2D u_own, u_low; uniform vec2 u_tx; uniform float u_f;
in vec2 vUv; out vec4 o;
void main(){
  vec3 t = vec3(0.0);
  for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++){
    float w = (x == 0 ? 2.0 : 1.0)*(y == 0 ? 2.0 : 1.0);
    t += texture(u_low, vUv + vec2(float(x), float(y))*u_tx).rgb*w;
  }
  o = vec4(mix(texture(u_own, vUv).rgb, t/16.0, u_f), 1.0);
}`;

const FS_COMP = `#version 300 es
precision highp float;
uniform sampler2D u_hdr, u_bloom, u_depth;
uniform float u_exp; uniform vec4 u_tmA; uniform vec4 u_tmB; uniform float u_tmT; uniform float u_bloomI; uniform int u_bloomAdd;
uniform int u_aces; uniform vec4 u_vig; uniform float u_grain; uniform float u_time;
uniform vec4 u_scot; uniform vec3 u_scotCol; uniform int u_debug; uniform vec2 u_res;
uniform int u_nCor; uniform vec4 u_corP[12]; uniform vec4 u_corC[12];
in vec2 vUv; out vec4 o;
vec3 hable(vec3 x, float E){ float A = u_tmA.x, B = u_tmA.y, C = u_tmA.z, D = u_tmA.w, F = u_tmB.z; return ((x*(A*x + C*B) + D*E)/(x*(A*x + B) + D*F)) - E/F; }
vec3 srgb(vec3 c){ c = clamp(c, 0.0, 1.0); return mix(c*12.92, 1.055*pow(c, vec3(1.0/2.4)) - 0.055, step(0.0031308, c)); }
vec3 acesFit(vec3 x){
  const mat3 toRrt = mat3(0.59719, 0.07600, 0.02840, 0.35458, 0.90834, 0.13383, 0.04823, 0.01566, 0.83777);
  const mat3 fromOdt = mat3(1.60475, -0.10208, -0.00327, -0.53108, 1.10813, -0.07276, -0.07367, -0.00605, 1.07602);
  vec3 v = toRrt*x;
  v = (v*(v + 0.0245786) - 0.000090537)/(v*(0.983729*v + 0.4329510) + 0.238081);
  return clamp(fromOdt*v, 0.0, 1.0);
}
float vigMask(vec2 uv){
  vec2 d = (uv - 0.5)*1.41421;
  float t = max(dot(d, d) - u_vig.y*u_vig.y, 0.0)/max(u_vig.z*u_vig.z - u_vig.y*u_vig.y, 1e-4);
  return t < 1.0 ? 1.0 - exp2(-10.0*t) : 1.0;
}
float hash1(vec2 p){ return fract(sin(dot(p, vec2(12.9898, 78.233)))*43758.5453); }
vec3 rodShift(vec3 c){
  vec3 lms = mat3(0.5149, 0.2654, 0.0248, 0.3244, 0.6704, 0.1248, 0.1607, 0.0642, 0.8504)*c;
  float rod = max(lms.y, 0.0)*(1.33*(1.0 + (max(lms.y, 0.0) + max(lms.z, 0.0))/max(lms.x, 0.01)) - 1.68);
  return vec3(max(rod, 0.0));
}
void main(){
  vec3 c = texture(u_hdr, vUv).rgb;
  bool hdr = u_debug == 0 || u_debug == 3;
  if (!hdr){ o = vec4(texture(u_depth, vUv).r >= 1.0 ? vec3(0.08) : srgb(c), 1.0); return; }
  vec2 px = vUv*u_res;
  for (int i = 0; i < 12; i++){
    if (i >= u_nCor) break;
    vec4 P = u_corP[i];
    float dz = texture(u_depth, P.xy).r;
    if (dz + 0.0004 < P.z) continue;
    float d = length(px - P.xy*u_res)/P.w;
    c += u_corC[i].rgb*(exp(-d*d*3.0) + 0.15*exp(-d*1.2));
  }
  float vm = vigMask(vUv);
  vec3 bl = texture(u_bloom, vUv).rgb;
  float bk = clamp(u_bloomI + u_vig.w*vm, 0.0, 1.0);
  c = u_bloomAdd == 1 ? c + bl*u_bloomI : mix(c, bl, bk);
  c *= mix(1.0, 0.0, vm*u_vig.x);
  c *= u_exp;
  float Y = dot(c, vec3(0.2126, 0.7152, 0.0722));
  vec3 t;
  if (u_aces == 1) t = acesFit(c);
  else { float E = mix(u_tmB.x, u_tmB.y, u_tmT); t = clamp(hable(c, E)/hable(vec3(u_tmB.w), E), 0.0, 1.0); }
  float sw = clamp(u_scot.y*0.04/(Y + 0.04) + u_scot.z, 0.0, 1.0);
  t = mix(t, rodShift(t)*u_scot.x*u_scotCol, sw);
  vec3 s = srgb(t);
  if (u_grain > 0.0){
    float g = 0.0;
    for (int i = 0; i < 8; i++) g += hash1(px + u_time*(0.07 + 0.03*float(i)));
    g = clamp(0.5 + (g/8.0 - 0.5)*2.0, 0.0, 1.0);
    vec3 soft = mix(2.0*s*(1.0 - g) + sqrt(max(s, 0.0))*(2.0*g - 1.0), 2.0*s*g + s*s*(1.0 - 2.0*g), step(g, 0.5));
    s = mix(s, soft, u_grain);
  }
  s += (hash1(px) - 0.5)/255.0;
  o = vec4(s, 1.0);
}`;

const canvas = document.getElementById('c');
const gl = canvas.getContext('webgl2', {antialias: false, alpha: false, preserveDrawingBuffer: true});
if (!gl) { report('WebGL2 not available'); throw new Error('no webgl2'); }
const extCBF = gl.getExtension('EXT_color_buffer_float');
if (!extCBF) report('EXT_color_buffer_float missing: float render targets not supported');

function compile(type, src, name){
  const s = gl.createShader(type); gl.shaderSource(s, src); gl.compileShader(s);
  if (!gl.getShaderParameter(s, gl.COMPILE_STATUS)) report(name + ' compile: ' + gl.getShaderInfoLog(s));
  return s;
}
function program(vs, fs, name){
  const p = gl.createProgram();
  gl.attachShader(p, compile(gl.VERTEX_SHADER, vs, name + '.vs'));
  gl.attachShader(p, compile(gl.FRAGMENT_SHADER, fs, name + '.fs'));
  gl.linkProgram(p);
  if (!gl.getProgramParameter(p, gl.LINK_STATUS)) report(name + ' link: ' + gl.getProgramInfoLog(p));
  p.loc = {}; p.name = name;
  return p;
}
function L(p, n){ if (!(n in p.loc)) p.loc[n] = gl.getUniformLocation(p, n); return p.loc[n]; }
const u1f = (p,n,a) => gl.uniform1f(L(p,n), a);
const u1i = (p,n,a) => gl.uniform1i(L(p,n), a);
const u2f = (p,n,a,b) => gl.uniform2f(L(p,n), a, b);
const u3v = (p,n,v) => gl.uniform3f(L(p,n), v[0], v[1], v[2]);
const u4f = (p,n,a,b,c,d) => gl.uniform4f(L(p,n), a, b, c, d);
const uM = (p,n,m) => gl.uniformMatrix4fv(L(p,n), false, m);
const IDENT = new Float32Array([1,0,0,0, 0,1,0,0, 0,0,1,0, 0,0,0,1]);

const P_BODY = program(VS_MESH, FS_BODY, 'body');
const P_GLASS = program(VS_MESH, FS_GLASS, 'glass');
const P_DEPTH = program(VS_MESH, FS_DEPTH, 'depth');
const P_SKY = program(VS_FS, FS_SKY, 'sky');
const P_CUBE = program(VS_FS, FS_CUBE, 'cube');
const P_DOWN = program(VS_FS, FS_DOWN, 'bloomDown');
const P_UP = program(VS_FS, FS_UP, 'bloomUp');
const P_COMP = program(VS_FS, FS_COMP, 'comp');
const emptyVao = gl.createVertexArray();

const v3 = {
  sub: (a,b) => [a[0]-b[0], a[1]-b[1], a[2]-b[2]], add: (a,b) => [a[0]+b[0], a[1]+b[1], a[2]+b[2]],
  sc: (a,s) => [a[0]*s, a[1]*s, a[2]*s], dot: (a,b) => a[0]*b[0] + a[1]*b[1] + a[2]*b[2],
  cross: (a,b) => [a[1]*b[2]-a[2]*b[1], a[2]*b[0]-a[0]*b[2], a[0]*b[1]-a[1]*b[0]],
  norm: a => { const l = Math.hypot(a[0], a[1], a[2]) || 1; return [a[0]/l, a[1]/l, a[2]/l]; }
};
const M4 = {
  persp(fov, a, n, f){ const t = 1/Math.tan(fov/2); return new Float32Array([t/a,0,0,0, 0,t,0,0, 0,0,(f+n)/(n-f),-1, 0,0,2*f*n/(n-f),0]); },
  ortho(l, r, b, t, n, f){ return new Float32Array([2/(r-l),0,0,0, 0,2/(t-b),0,0, 0,0,-2/(f-n),0, -(r+l)/(r-l),-(t+b)/(t-b),-(f+n)/(f-n),1]); },
  look(e, c, up){
    const z = v3.norm(v3.sub(e, c)), x = v3.norm(v3.cross(up, z)), y = v3.cross(z, x);
    return new Float32Array([x[0],y[0],z[0],0, x[1],y[1],z[1],0, x[2],y[2],z[2],0, -v3.dot(x,e),-v3.dot(y,e),-v3.dot(z,e),1]);
  },
  mul(a, b){ const o = new Float32Array(16); for (let i = 0; i < 4; i++) for (let j = 0; j < 4; j++){ let s = 0; for (let k = 0; k < 4; k++) s += a[k*4+j]*b[i*4+k]; o[i*4+j] = s; } return o; },
  xf(m, p){ const x = p[0], y = p[1], z = p[2]; return [m[0]*x+m[4]*y+m[8]*z+m[12], m[1]*x+m[5]*y+m[9]*z+m[13], m[2]*x+m[6]*y+m[10]*z+m[14], m[3]*x+m[7]*y+m[11]*z+m[15]]; }
};

function makeMesh(pos, nrm, edge, idx, skin){
  const n = pos.length/3, data = new Float32Array(n*7);
  for (let i = 0; i < n; i++){ data.set(pos.slice(i*3, i*3+3), i*7); data.set(nrm.slice(i*3, i*3+3), i*7+3); data[i*7+6] = edge[i]; }
  const vao = gl.createVertexArray(); gl.bindVertexArray(vao);
  const vb = gl.createBuffer(); gl.bindBuffer(gl.ARRAY_BUFFER, vb); gl.bufferData(gl.ARRAY_BUFFER, data, gl.STATIC_DRAW);
  gl.enableVertexAttribArray(0); gl.vertexAttribPointer(0, 3, gl.FLOAT, false, 28, 0);
  gl.enableVertexAttribArray(1); gl.vertexAttribPointer(1, 3, gl.FLOAT, false, 28, 12);
  gl.enableVertexAttribArray(2); gl.vertexAttribPointer(2, 1, gl.FLOAT, false, 28, 24);
  if (skin){
    const sb = gl.createBuffer(); gl.bindBuffer(gl.ARRAY_BUFFER, sb); gl.bufferData(gl.ARRAY_BUFFER, skin, gl.STATIC_DRAW);
    for (const [loc, off] of [[3, 0], [4, 16], [5, 32], [6, 48]]){ gl.enableVertexAttribArray(loc); gl.vertexAttribPointer(loc, loc === 6 ? 3 : 4, gl.FLOAT, false, 60, off); }
  }
  const ib = gl.createBuffer(); gl.bindBuffer(gl.ELEMENT_ARRAY_BUFFER, ib); gl.bufferData(gl.ELEMENT_ARRAY_BUFFER, new Uint32Array(idx), gl.STATIC_DRAW);
  gl.bindVertexArray(null);
  return {vao, count: idx.length};
}
function axisSteps(h, r, m, k){
  const a = []; const hi = h - r;
  for (let i = 0; i < m; i++) a.push(-h + r*(i/m));
  for (let i = 0; i < k; i++) a.push(-hi + 2*hi*(i/k));
  for (let i = 0; i <= m; i++) a.push(hi + r*(i/m));
  return a;
}
function roundedBox(hx, hy, hz, r, out = makeMesh){
  const pos = [], nrm = [], edge = [], idx = [];
  const H = [hx, hy, hz], m = 6, k = 10;
  const faces = [[0,1,2,1],[0,1,2,-1],[1,2,0,1],[1,2,0,-1],[2,0,1,1],[2,0,1,-1]];
  for (const [ax, au, av, s] of faces){
    const us = axisSteps(H[au], r, m, k), vs = axisSteps(H[av], r, m, k), base = pos.length/3;
    for (const vv of vs) for (const uu of us){
      const q = [0,0,0]; q[ax] = s*H[ax]; q[au] = uu; q[av] = vv;
      const inner = q.map((x, i) => Math.max(-(H[i]-r), Math.min(H[i]-r, x)));
      const nn = v3.norm(v3.sub(q, inner));
      const p = v3.add(inner, v3.sc(nn, r));
      pos.push(...p); nrm.push(...nn);
      edge.push(Math.max(0, Math.min(1, (1 - Math.max(Math.abs(nn[0]), Math.abs(nn[1]), Math.abs(nn[2])))/0.42)));
    }
    const nu = us.length;
    for (let j = 0; j < vs.length-1; j++) for (let i = 0; i < nu-1; i++){
      const a = base + j*nu + i, b = a + 1, c = a + nu, d = c + 1;
      if (s > 0) idx.push(a, b, d, a, d, c); else idx.push(a, d, b, a, c, d);
    }
  }
  return out(pos, nrm, edge, idx);
}
function sphere(R, seg){
  const pos = [], nrm = [], edge = [], idx = [];
  for (let j = 0; j <= seg; j++){ const th = Math.PI*j/seg;
    for (let i = 0; i <= seg*2; i++){ const ph = 2*Math.PI*i/(seg*2);
      const n = [Math.sin(th)*Math.cos(ph), Math.cos(th), Math.sin(th)*Math.sin(ph)];
      pos.push(...v3.sc(n, R)); nrm.push(...n); edge.push(0); } }
  const nu = seg*2 + 1;
  for (let j = 0; j < seg; j++) for (let i = 0; i < seg*2; i++){ const a = j*nu + i, b = a + 1, c = a + nu, d = c + 1; idx.push(a, b, d, a, d, c); }
  return makeMesh(pos, nrm, edge, idx);
}
function revolve(profile, seg, out = makeMesh){
  const pos = [], nrm = [], edge = [], idx = [];
  for (let s = 0; s <= seg; s++){ const a = 2*Math.PI*s/seg, ca = Math.cos(a), sa = Math.sin(a);
    for (const [r, x, nr, nx] of profile){ pos.push(x, r*ca, r*sa); nrm.push(nx, nr*ca, nr*sa); edge.push(0); } }
  const np = profile.length;
  for (let s = 0; s < seg; s++) for (let i = 0; i < np-1; i++){ const a = s*np + i, b = a + 1, c = a + np, d = c + 1; idx.push(a, c, d, a, d, b); }
  return out(pos, nrm, edge, idx);
}
function tyreProfile(ri, ro, w, c){
  const p = [];
  p.push([ri, -w, 0, -1]);
  for (let i = 0; i <= 8; i++){ const a = Math.PI/2*i/8; p.push([ro - c + c*Math.sin(a), -w + c - c*Math.cos(a), Math.sin(a), -Math.cos(a)]); }
  for (let i = 0; i <= 8; i++){ const a = Math.PI/2*i/8; p.push([ro - c + c*Math.cos(a), w - c + c*Math.sin(a), Math.cos(a), Math.sin(a)]); }
  p.push([ri, w, 0, 1]);
  return p;
}
function rimProfile(r, w){
  return [[0, -w, 0, -1], [r*0.55, -w + 0.02, -0.2, -1], [r, -w, 0, -1], [r, -w, 1, 0], [r, w, 1, 0], [r, w, 0, 1], [r*0.55, w - 0.02, -0.2, 1], [0, w, 0, 1]]
    .map(([a, b, c, d]) => { const l = Math.hypot(c, d); return [a, b, c/l, d/l]; });
}
function plane(s){ return makeMesh([-s,0,-s, s,0,-s, s,0,s, -s,0,s], [0,1,0, 0,1,0, 0,1,0, 0,1,0], [0,0,0,0], [0,2,1, 0,3,2]); }

const MESH = {
  ground: plane(150),
  sphere: sphere(0.8, 48),
  box: roundedBox(0.75, 0.55, 0.75, 0.18),
  body: roundedBox(0.9, 0.32, 2.2, 0.12),
  cabin: roundedBox(0.76, 0.27, 1.05, 0.2),
  roof: roundedBox(0.74, 0.035, 0.98, 0.03),
  interior: roundedBox(0.7, 0.2, 0.95, 0.05),
  bumper: roundedBox(0.92, 0.09, 0.14, 0.06),
  strip: roundedBox(0.905, 0.012, 1.5, 0.01),
  grille: roundedBox(0.35, 0.06, 0.02, 0.01),
  tyre: revolve(tyreProfile(0.24, 0.34, 0.12, 0.06), 64),
  rim: revolve(rimProfile(0.245, 0.11), 64),
  lampH: roundedBox(0.16, 0.045, 0.02, 0.012),
  lampI: roundedBox(0.04, 0.03, 0.02, 0.01),
  lampR: roundedBox(0.07, 0.03, 0.02, 0.01)
};

const LAMPS = [
  {id:'headL', mesh:'lampH', pos:[-0.55,0.66,2.205], face:1, kind:'head'}, {id:'headR', mesh:'lampH', pos:[0.55,0.66,2.205], face:1, kind:'head'},
  {id:'indFL', mesh:'lampI', pos:[-0.76,0.66,2.205], face:1, kind:'indL'}, {id:'indFR', mesh:'lampI', pos:[0.76,0.66,2.205], face:1, kind:'indR'},
  {id:'tailL', mesh:'lampH', pos:[-0.55,0.70,-2.205], face:-1, kind:'tail'}, {id:'tailR', mesh:'lampH', pos:[0.55,0.70,-2.205], face:-1, kind:'tail'},
  {id:'indRL', mesh:'lampI', pos:[-0.76,0.70,-2.205], face:-1, kind:'indL'}, {id:'indRR', mesh:'lampI', pos:[0.76,0.70,-2.205], face:-1, kind:'indR'},
  {id:'revL', mesh:'lampR', pos:[-0.28,0.56,-2.205], face:-1, kind:'rev'}, {id:'revR', mesh:'lampR', pos:[0.28,0.56,-2.205], face:-1, kind:'rev'}
];

function texture2D(w, h, internal, format, type, filter){
  const t = gl.createTexture(); gl.bindTexture(gl.TEXTURE_2D, t);
  gl.texImage2D(gl.TEXTURE_2D, 0, internal, w, h, 0, format, type, null);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, filter); gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, filter);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE); gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
  return t;
}
function fbo(color, depth){
  const f = gl.createFramebuffer(); gl.bindFramebuffer(gl.FRAMEBUFFER, f);
  if (color) gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, color, 0);
  if (depth) gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.DEPTH_ATTACHMENT, gl.TEXTURE_2D, depth, 0);
  if (!color){ gl.drawBuffers([gl.NONE]); gl.readBuffer(gl.NONE); }
  const st = gl.checkFramebufferStatus(gl.FRAMEBUFFER);
  if (st !== gl.FRAMEBUFFER_COMPLETE) report('framebuffer incomplete 0x' + st.toString(16));
  gl.bindFramebuffer(gl.FRAMEBUFFER, null);
  return f;
}

const SHADOW_SIZE = 2048;
const shadowTex = texture2D(SHADOW_SIZE, SHADOW_SIZE, gl.DEPTH_COMPONENT24, gl.DEPTH_COMPONENT, gl.UNSIGNED_INT, gl.LINEAR);
gl.bindTexture(gl.TEXTURE_2D, shadowTex);
gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_COMPARE_MODE, gl.COMPARE_REF_TO_TEXTURE);
gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_COMPARE_FUNC, gl.LEQUAL);
const shadowFbo = fbo(null, shadowTex);

const ENV_SIZE = 128, ENV_MIPS = Math.log2(ENV_SIZE);
const envTex = gl.createTexture();
gl.bindTexture(gl.TEXTURE_CUBE_MAP, envTex);
gl.texStorage2D(gl.TEXTURE_CUBE_MAP, ENV_MIPS + 1, gl.RGBA16F, ENV_SIZE, ENV_SIZE);
gl.texParameteri(gl.TEXTURE_CUBE_MAP, gl.TEXTURE_MIN_FILTER, gl.LINEAR_MIPMAP_LINEAR);
gl.texParameteri(gl.TEXTURE_CUBE_MAP, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
const envFbo = gl.createFramebuffer();

const FILM_N = 64;
const filmTex = gl.createTexture();
gl.bindTexture(gl.TEXTURE_2D, filmTex);
gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR); gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE); gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
const FILM_MAX_T = 3.0;

function cieXYZ(l){
  const g = (x, m, s1, s2) => { const t = (x - m)/(x < m ? s1 : s2); return Math.exp(-0.5*t*t); };
  return [1.056*g(l,599.8,37.9,31.0) + 0.362*g(l,442.0,16.0,26.7) - 0.065*g(l,501.1,20.4,26.2),
          0.821*g(l,568.8,46.9,40.5) + 0.286*g(l,530.9,16.3,31.1),
          1.217*g(l,437.0,11.8,36.0) + 0.681*g(l,459.0,26.0,13.8)];
}
function xyz2rgb(c){ return [3.2406*c[0] - 1.5372*c[1] - 0.4986*c[2], -0.9689*c[0] + 1.8758*c[1] + 0.0415*c[2], 0.0557*c[0] - 0.2040*c[1] + 1.0570*c[2]]; }
const CRUMPLE_N = 256;
const crumpleTex = gl.createTexture();
function bakeCrumple(){
  const N = CRUMPLE_N, data = new Uint8Array(N*N*2*4);
  let seed = 7; const rnd = () => { seed = (seed*16807) % 2147483647; return seed/2147483647; };
  [[70, 0.9], [26, 1.5]].forEach(([facets, gain], layer) => {
    const pts = []; for (let i = 0; i < facets; i++) pts.push([rnd(), rnd(), (rnd() - 0.5)*2, (rnd() - 0.5)*2, rnd()]);
    const h = new Float32Array(N*N);
    for (let y = 0; y < N; y++) for (let x = 0; x < N; x++){
      let sum = 0, wsum = 0, near = 9, next = 9;
      for (const q of pts){
        let dx = x/N - q[0], dy = y/N - q[1]; dx -= Math.round(dx); dy -= Math.round(dy);
        const d2 = dx*dx + dy*dy, d = Math.sqrt(d2);
        if (d < near){ next = near; near = d; } else if (d < next) next = d;
        const w = Math.exp(-d2*facets*7); sum += w*(q[2]*dx + q[3]*dy + 0.05*q[4]); wsum += w;
      }
      const crease = Math.exp(-(next - near)*Math.sqrt(facets)*9);
      h[y*N + x] = sum/Math.max(wsum, 1e-9) - 0.016*crease;
    }
    for (let y = 0; y < N; y++) for (let x = 0; x < N; x++){
      const at = (i, j) => h[((j + N) % N)*N + (i + N) % N];
      const dx = (at(x + 1, y) - at(x - 1, y))*N*0.5*gain*0.4, dy = (at(x, y + 1) - at(x, y - 1))*N*0.5*gain*0.4;
      const l = 1/Math.sqrt(1 + dx*dx + dy*dy), c = Math.max(0, Math.min(1, 0.5 + 0.9*Math.hypot(dx, dy)));
      const o = ((layer*N + y)*N + x)*4;
      data[o] = 127.5 - 127.5*dx*l; data[o + 1] = 127.5 - 127.5*dy*l; data[o + 2] = 255*c; data[o + 3] = 255;
    }
  });
  gl.bindTexture(gl.TEXTURE_2D_ARRAY, crumpleTex);
  gl.texImage3D(gl.TEXTURE_2D_ARRAY, 0, gl.RGBA8, N, N, 2, 0, gl.RGBA, gl.UNSIGNED_BYTE, data);
  gl.generateMipmap(gl.TEXTURE_2D_ARRAY);
  gl.texParameteri(gl.TEXTURE_2D_ARRAY, gl.TEXTURE_MIN_FILTER, gl.LINEAR_MIPMAP_LINEAR); gl.texParameteri(gl.TEXTURE_2D_ARRAY, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
}
bakeCrumple();
let filmKey = '';
function bakeFilm(){
  const key = [V.filmIor, V.filmUnit, V.filmSub].join('|'); if (key === filmKey) return; filmKey = key;
  const n2 = V.filmIor, n3 = V.filmSub, unit = V.filmUnit;
  const lams = []; for (let l = 380; l <= 780; l += 10) lams.push(l);
  const cmf = lams.map(cieXYZ);
  let wsum = [0,0,0]; cmf.forEach(c => { wsum = v3.add(wsum, c); });
  const white = xyz2rgb(wsum);
  const data = new Uint8Array(FILM_N*FILM_N*4);
  for (let j = 0; j < FILM_N; j++){
    const d = FILM_MAX_T*j/(FILM_N - 1)*unit;
    for (let i = 0; i < FILM_N; i++){
      const c1 = Math.max(i/(FILM_N - 1), 0.001), s1 = Math.sqrt(1 - c1*c1);
      const c2 = Math.sqrt(1 - (s1/n2)**2), c3 = Math.sqrt(Math.max(0, 1 - (s1/n3)**2));
      const rs12 = (c1 - n2*c2)/(c1 + n2*c2), rp12 = (n2*c1 - c2)/(n2*c1 + c2);
      const rs23 = (n2*c2 - n3*c3)/(n2*c2 + n3*c3), rp23 = (n3*c2 - n2*c3)/(n3*c2 + n2*c3);
      let acc = [0,0,0];
      lams.forEach((l, k) => {
        const cd = Math.cos(4*Math.PI*n2*d*c2/l);
        const R = (a, b) => (a*a + b*b + 2*a*b*cd)/(1 + a*a*b*b + 2*a*b*cd);
        const r = 0.5*(R(rs12, rs23) + R(rp12, rp23));
        acc = v3.add(acc, v3.sc(cmf[k], r));
      });
      const rgb = xyz2rgb(acc).map((x, q) => Math.max(0, Math.min(1, x/white[q])));
      const o = (j*FILM_N + i)*4;
      data[o] = rgb[0]*255; data[o+1] = rgb[1]*255; data[o+2] = rgb[2]*255; data[o+3] = 255;
    }
  }
  gl.bindTexture(gl.TEXTURE_2D, filmTex);
  gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, FILM_N, FILM_N, 0, gl.RGBA, gl.UNSIGNED_BYTE, data);
}

const SKY = { BR: [0.0464, 0.108, 0.2648], BM: 0.0252 };
function airm(mu){ const m = Math.max(0, Math.min(1, mu)); const z = Math.acos(m)*180/Math.PI; return 1/(m + 0.50572*Math.pow(96.07995 - z, -1.6364)); }
function smooth(a, b, x){ const t = Math.max(0, Math.min(1, (x - a)/(b - a))); return t*t*(3 - 2*t); }
function sunTjs(mu){ const am = airm(mu), f = smooth(-0.03, 0.02, mu); return SKY.BR.map(b => Math.exp(-(b + SKY.BM)*am)*f); }
function skyLjs(d, sun){
  const mu = d[1], c = v3.dot(d, sun);
  const pr = 0.0596831*(1 + c*c), g = 0.76, pm = 0.0795775*(1 - g*g)/Math.pow(1 + g*g - 2*g*c, 1.5);
  const Ts = sunTjs(sun[1]), am = airm(Math.max(mu, 0.03)), tw = smooth(-0.2, 0.05, sun[1]);
  const ms = [0.55, 0.75, 1.0], twc = [0.35, 0.45, 0.8], night = [0.00012, 0.00017, 0.00032];
  return SKY.BR.map((b, i) => {
    const tau = (b + SKY.BM)*am;
    const single = V.sunIll*Ts[i]*(b*pr + SKY.BM*pm)/(b + SKY.BM)*(1 - Math.exp(-tau));
    return (single + V.sunIll*Ts[i]*0.004*ms[i] + V.sunIll*0.0006*twc[i]*tw)*V.skyMul + night[i];
  });
}
const lumJ = c => 0.2126*c[0] + 0.7152*c[1] + 0.0722*c[2];

function sunDir(){
  const h = V.tod, a = (h - 6)/12*Math.PI;
  const y = Math.sin(a)*0.94, az = (h - 12)/12*Math.PI*0.9 + 0.6;
  const hz = Math.sqrt(Math.max(0, 1 - y*y));
  return v3.norm([Math.cos(az)*hz, y, Math.sin(az)*hz]);
}

const state = {
  yaw: 0.65, pitch: 0.28, dist: 8.5, target: [0, 0.7, 0], t0: performance.now(), last: performance.now(),
  expLog: null, sun: [0,1,0], skyKey: '', avgLum: 1,
  ls: {brakeOn: false, lockUntil: 0, left: false, right: false, hazard: false, n: 0, head: false, full: false, rev: false, blink: false}
};

function renderEnv(){
  const sun = state.sun;
  const key = [sun.join(','), V.sunIll, V.skyMul, V.groundAlb, V.wet].join('|');
  if (key === state.skyKey) return; state.skyKey = key;
  gl.useProgram(P_CUBE); setSkyUniforms(P_CUBE);
  u1f(P_CUBE, 'u_size', ENV_SIZE);
  gl.bindFramebuffer(gl.FRAMEBUFFER, envFbo); gl.viewport(0, 0, ENV_SIZE, ENV_SIZE);
  gl.disable(gl.DEPTH_TEST); gl.disable(gl.BLEND); gl.bindVertexArray(emptyVao);
  for (let f = 0; f < 6; f++){
    gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_CUBE_MAP_POSITIVE_X + f, envTex, 0);
    u1i(P_CUBE, 'u_face', f); gl.drawArrays(gl.TRIANGLES, 0, 3);
  }
  gl.bindFramebuffer(gl.FRAMEBUFFER, null);
  gl.bindTexture(gl.TEXTURE_CUBE_MAP, envTex); gl.generateMipmap(gl.TEXTURE_CUBE_MAP);
  let irr = 0; const N = 24;
  for (let j = 0; j < N; j++) for (let i = 0; i < N*2; i++){
    const th = (j + 0.5)/N*Math.PI/2, ph = (i + 0.5)/(N*2)*2*Math.PI;
    const d = [Math.sin(th)*Math.cos(ph), Math.cos(th), Math.sin(th)*Math.sin(ph)];
    irr += lumJ(skyLjs(d, sun))*Math.cos(th)*Math.sin(th);
  }
  irr *= (Math.PI/2/N)*(2*Math.PI/(N*2));
  const Ts = sunTjs(sun[1]);
  const sunE = V.sunIll*lumJ(Ts)*Math.max(sun[1], 0);
  state.avgLum = 0.18/Math.PI*(sunE + irr);
}
function setSkyUniforms(p){
  u3v(p, 'u_sunDir', state.sun); u1f(p, 'u_sunIll', V.sunIll); u1f(p, 'u_skyMul', V.skyMul);
  u1f(p, 'u_groundAlb', V.groundAlb); u1f(p, 'u_wet', V.wet);
}

function updateLights(now){
  const ls = state.ls;
  const sz = state.sun[1];
  ls.n = Math.max(0, Math.min(1, (V.nMax - 100*sz)/(V.nMax - V.nMin)));
  const m = V.hlMode;
  ls.head = m === 'on' || m === 'full' || (m === 'auto' && ls.n > V.carR);
  ls.full = m === 'full';
  const target = V.engine && V.brake > V.brakeThr && !V.handbrake;
  if (target !== ls.brakeOn && now >= ls.lockUntil){ ls.brakeOn = target; ls.lockUntil = now + V.brakeLock; }
  ls.rev = V.throttle < V.revThr && V.engine;
  ls.blink = ((now/1000*V.blinkHz) % 1) < 0.5;
}
function lampEmission(kind){
  const ls = state.ls, u = V.emisUnit;
  const c = h => hexLin(h);
  if (kind === 'head') return ls.head ? v3.sc(c(V.headCol), V.emisLit*u) : [0,0,0];
  if (kind === 'tail') return v3.sc(c(V.tailCol), (ls.brakeOn ? V.emisLit : (ls.head ? V.emisDim : 0))*u);
  if (kind === 'indL') return (ls.left || ls.hazard) && ls.blink ? v3.sc(c(V.amberCol), V.emisLit*u) : [0,0,0];
  if (kind === 'indR') return (ls.right || ls.hazard) && ls.blink ? v3.sc(c(V.amberCol), V.emisLit*u) : [0,0,0];
  if (kind === 'rev') return ls.rev ? v3.sc([1,1,1], V.emisLit*u) : [0,0,0];
  return [0,0,0];
}
function indicatorPress(side){
  const ls = state.ls;
  if (ls.hazard){ ls.hazard = false; return; }
  if (ls.left || ls.right){ ls.left = ls.right = false; return; }
  if (side === 'L') ls.left = true; else ls.right = true;
}
function hazardPress(){ const ls = state.ls; ls.hazard = !ls.hazard; if (ls.hazard){ ls.left = ls.right = false; } }

function bodyRecord(){
  return {
    col: V.colLinear ? hexRGB(V.col) : hexLin(V.col), met: [V.metLo, V.metHi], rou: [V.rouLo, V.rouHi], matA: [V.matR, V.matG],
    coat: [V.coatStr, V.coatRough, V.f0flag ? 1 : 0], baseRough: V.ovr ? V.baseRough : -1,
    flake: [V.flkCov, V.flkSize, V.flkTilt, V.flkStr], film: [V.filmIor, V.filmThick],
    spec: V.useSpec ? [...hexLin(V.specCol), 1] : [0,0,0,0], aniso: V.aniso, wear: 1, dirt: 1, kind: 0, emis: [0,0,0]
  };
}
function partRecord(name, extra){
  const r = PART_RECORDS[name];
  return Object.assign({col: r.col, met: r.met, rou: r.rou, matA: [0.5, 0.5], coat: [0, 0, 0], baseRough: -1, flake: [0,0,0,0], film: [1, 0],
    spec: [0,0,0,0], aniso: 0, wear: 0, dirt: 1, kind: 0, emis: [0,0,0]}, extra || {});
}
function setRecord(p, r){
  u1i(p, 'u_kind', r.kind); u3v(p, 'u_rCol', r.col); u2f(p, 'u_rMetal', r.met[0], r.met[1]); u2f(p, 'u_rRough', r.rou[0], r.rou[1]);
  u2f(p, 'u_matA', r.matA[0], r.matA[1]); u3v(p, 'u_rCoat', r.coat); u1f(p, 'u_rBaseRough', r.baseRough);
  u4f(p, 'u_rFlake', ...r.flake); u2f(p, 'u_rFilm', r.film[0], r.film[1]); u4f(p, 'u_rSpec', ...r.spec);
  u1f(p, 'u_rAniso', r.aniso); u1f(p, 'u_rWear', r.wear); u1f(p, 'u_rDirt', r.dirt); u3v(p, 'u_rEmis', r.emis);
}

const CAGE_UNIT = 7;
function cageTexture(nodes){
  const t = gl.createTexture(); gl.activeTexture(gl.TEXTURE0 + CAGE_UNIT); gl.bindTexture(gl.TEXTURE_2D, t);
  gl.texStorage2D(gl.TEXTURE_2D, 1, gl.RGBA32F, nodes, 2);
  for (const k of [gl.TEXTURE_MIN_FILTER, gl.TEXTURE_MAG_FILTER]) gl.texParameteri(gl.TEXTURE_2D, k, gl.NEAREST);
  return {tex: t, nodes, data: new Float32Array(nodes*8)};
}
function writeCage(c){
  const n = c.gpu.nodes, d = c.gpu.data;
  for (let i = 0; i < n; i++) for (let k = 0; k < 3; k++){ d[i*4 + k] = c.rest[i*3 + k]; d[(n + i)*4 + k] = c.dent[i*3 + k]; }
  gl.activeTexture(gl.TEXTURE0 + CAGE_UNIT); gl.bindTexture(gl.TEXTURE_2D, c.gpu.tex);
  gl.texSubImage2D(gl.TEXTURE_2D, 0, 0, 0, n, 2, gl.RGBA, gl.FLOAT, d);
}

function place(p, d){
  uM(p, 'u_model', d.model || IDENT); uM(p, 'u_hinge', d.hinge || IDENT); u3v(p, 'u_off', d.off || [0, 0, 0]);
  const c = d.cage; u1f(p, 'u_deform', c ? 1 : 0);
  u1i(p, 'u_cage', CAGE_UNIT); if (c){ gl.activeTexture(gl.TEXTURE0 + CAGE_UNIT); gl.bindTexture(gl.TEXTURE_2D, c.gpu.tex); }
  if (p === P_DEPTH) return;
  const s = d.skin; u1i(p, 'u_mask', s ? s.mask : 0); if (!s) return;
  u1i(p, 'u_part', s.part); u1i(p, 'u_nShape', s.shapes.length/4); gl.uniform4fv(L(p, 'u_shape'), s.shapes); gl.uniform4fv(L(p, 'u_shapeB'), s.shapesB);
  if (s.arch){ gl.uniform4fv(L(p, 'u_arch'), s.arch); u1f(p, 'u_archIn', s.archIn); }
}
function sceneDraws(){
  if (HOST) return HOST.draws();
  const d = [], obj = V.obj, body = bodyRecord();
  const addCar = ox => {
    const o = (x, y, z) => [ox + x, y, z];
    d.push({mesh: 'body', off: o(0, 0.62, 0), rec: body});
    d.push({mesh: 'roof', off: o(0, 1.445, -0.15), rec: body});
    d.push({mesh: 'interior', off: o(0, 1.08, -0.15), rec: partRecord('interior')});
    d.push({mesh: 'bumper', off: o(0, 0.38, 2.16), rec: partRecord('trim')});
    d.push({mesh: 'bumper', off: o(0, 0.38, -2.16), rec: partRecord('trim')});
    d.push({mesh: 'strip', off: o(0, 0.72, 0), rec: partRecord('chrome')});
    d.push({mesh: 'grille', off: o(0, 0.53, 2.2), rec: partRecord('chrome')});
    for (const [wx, wz] of [[-0.86, 1.38], [0.86, 1.38], [-0.86, -1.38], [0.86, -1.38]]){
      d.push({mesh: 'tyre', off: o(wx, 0.34, wz), rec: partRecord('rubber')});
      d.push({mesh: 'rim', off: o(wx, 0.34, wz), rec: partRecord('chrome')});
    }
    for (const l of LAMPS){
      const base = l.kind === 'head' ? 'lampHead' : l.kind === 'tail' ? 'lampTail' : l.kind === 'rev' ? 'lampRev' : 'lampInd';
      d.push({mesh: l.mesh, off: o(...l.pos), rec: partRecord(base, {kind: 2, emis: lampEmission(l.kind), dirt: 0})});
    }
    d.push({mesh: 'cabin', off: o(0, 1.17, -0.15), glass: true});
  };
  if (obj === 'lineup'){ addCar(0); d.push({mesh: 'sphere', off: [-2.6, 0.8, 3.2], rec: body}); d.push({mesh: 'box', off: [2.6, 0.55, 3.2], rec: body}); }
  else if (obj === 'car') addCar(0);
  else if (obj === 'sphere') d.push({mesh: 'sphere', off: [0, 0.8, 0], rec: body});
  else d.push({mesh: 'box', off: [0, 0.55, 0], rec: body});
  d.push({mesh: 'ground', off: [0, 0, 0], rec: {kind: 3, col: [0,0,0], met: [0,0], rou: [0.85, 0.85], matA: [0.5,0.5], coat: [0,0,0], baseRough: -1, flake: [0,0,0,0], film: [1,0], spec: [0,0,0,0], aniso: 0, wear: 0, dirt: 0, emis: [0,0,0]}});
  return d;
}
function aoBoxes(){
  if (HOST) return HOST.ao();
  const o = V.obj, a = [];
  if (o === 'lineup' || o === 'car') a.push([0, 0, 0.95, 2.3]);
  if (o === 'lineup'){ a.push([-2.6, 3.2, 0.35, 0.35]); a.push([2.6, 3.2, 0.75, 0.75]); }
  if (o === 'sphere') a.push([0, 0, 0.35, 0.35]);
  if (o === 'box') a.push([0, 0, 0.75, 0.75]);
  return a;
}
function hasCar(){ return HOST ? true : V.obj === 'lineup' || V.obj === 'car'; }

let W = 0, H = 0, hdrTex, depthTex, hdrFbo;
const BLOOM = {down: [], up: [], downF: [], upF: [], size: []};
function resize(){
  const dpr = Math.min(window.devicePixelRatio || 1, 2);
  const w = Math.max(1, Math.floor(canvas.clientWidth*dpr)), h = Math.max(1, Math.floor(canvas.clientHeight*dpr));
  if (w === W && h === H) return;
  W = w; H = h; canvas.width = w; canvas.height = h;
  [hdrTex, depthTex, ...BLOOM.down, ...BLOOM.up].forEach(t => t && gl.deleteTexture(t));
  [hdrFbo, ...BLOOM.downF, ...BLOOM.upF].forEach(f => f && gl.deleteFramebuffer(f));
  hdrTex = texture2D(W, H, gl.RGBA16F, gl.RGBA, gl.HALF_FLOAT, gl.LINEAR);
  depthTex = texture2D(W, H, gl.DEPTH_COMPONENT24, gl.DEPTH_COMPONENT, gl.UNSIGNED_INT, gl.NEAREST);
  hdrFbo = fbo(hdrTex, depthTex);
  for (const k of ['down', 'up', 'downF', 'upF', 'size']) BLOOM[k] = [];
  for (let i = 0; i < 8; i++){
    const bw = Math.max(1, W >> (i + 1)), bh = Math.max(1, H >> (i + 1));
    BLOOM.size.push([bw, bh]);
    for (const k of ['down', 'up']){
      if (k === 'up' && i === 7) continue;
      const t = texture2D(bw, bh, gl.R11F_G11F_B10F, gl.RGB, gl.HALF_FLOAT, gl.LINEAR);
      const f = fbo(t, null);
      gl.bindFramebuffer(gl.FRAMEBUFFER, f); gl.drawBuffers([gl.COLOR_ATTACHMENT0]);
      BLOOM[k].push(t); BLOOM[k + 'F'].push(f);
    }
  }
  gl.bindFramebuffer(gl.FRAMEBUFFER, null);
}

function setBodyUniforms(p, cam, shadowM, hl){
  setSkyUniforms(p);
  u3v(p, 'u_cam', cam);
  const Ts = sunTjs(state.sun[1]);
  u3v(p, 'u_sunE', Ts.map(t => t*V.sunIll*(state.sun[1] > -0.03 ? 1 : 0)));
  gl.activeTexture(gl.TEXTURE0); gl.bindTexture(gl.TEXTURE_CUBE_MAP, envTex); u1i(p, 'u_env', 0); u1f(p, 'u_envMax', ENV_MIPS);
  gl.activeTexture(gl.TEXTURE1); gl.bindTexture(gl.TEXTURE_2D, shadowTex); u1i(p, 'u_shadow', 1); uM(p, 'u_shadowM', shadowM); u1f(p, 'u_shTexel', 1/SHADOW_SIZE);
  gl.activeTexture(gl.TEXTURE2); gl.bindTexture(gl.TEXTURE_2D, filmTex); u1i(p, 'u_film', 2); u1f(p, 'u_filmMaxT', FILM_MAX_T);
  gl.activeTexture(gl.TEXTURE3); gl.bindTexture(gl.TEXTURE_2D_ARRAY, crumpleTex); u1i(p, 'u_crumple', 3);
  u4f(p, 'u_crA', V.crTileA, V.crPowA, V.crMulA, V.crRough); u4f(p, 'u_crB', V.crTileB, V.crPowB, V.crMulB, 0);
  u3v(p, 'u_hlPos', hl.pos); u3v(p, 'u_hlDir', hl.dir); u3v(p, 'u_hlCol', hl.col); u4f(p, 'u_hlCone', ...hl.cone);
  const ao = aoBoxes(); u1i(p, 'u_nAo', ao.length);
  ao.forEach((b, i) => { u4f(p, 'u_ao[' + i + ']', b[0], b[1], b[2], b[3]); u2f(p, 'u_aoRot[' + i + ']', Math.cos(b[4] || 0), Math.sin(b[4] || 0)); });
  u1i(p, 'u_debug', +V.debug);
  ['L_step','L_wear','L_dirt','L_flakes','L_coat','L_film','L_wet','L_specaa','L_aniso'].forEach(k => u1f(p, 'u_' + k, V[k] ? 1 : 0));
  u4f(p, 'u_step', V.bleach, V.sunBleach, V.albMul, V.albScr);
  u4f(p, 'u_wearP', V.wear, V.wearTile, V.primerRough, V.bareRough);
  u3v(p, 'u_primerCol', hexLin(V.primerCol)); u3v(p, 'u_bareCol', hexLin(V.bareCol));
  u4f(p, 'u_flk', V.flkScale, V.flkTiltMul, V.flkFade, V.flkCut); u1f(p, 'u_flkRough', V.flkRough);
  u1f(p, 'u_dirt', V.dirt); u1f(p, 'u_mud', V.mud); u3v(p, 'u_dirtCol', hexLin(V.dirtCol)); u3v(p, 'u_mudCol', hexLin(V.mudCol));
  u4f(p, 'u_dlBase', V.dlBaseS, V.dlBaseE, V.dlBaseM, V.dlBaseP); u4f(p, 'u_dlLight', V.dlLightS, V.dlLightE, V.dlLightM, V.dlLightP);
  u4f(p, 'u_dlMed', V.dlMedS, V.dlMedE, V.dlMedM, V.dlMedP); u4f(p, 'u_dlHeavy', V.dlHeavyS, V.dlHeavyE, V.dlHeavyM, V.dlHeavyP);
  u4f(p, 'u_dlMud', V.dlMudS, V.dlMudE, V.dlMudM, V.dlMudP);
  u4f(p, 'u_dWin', V.dMetS, V.dMetE, V.dRouS, V.dRouE); u2f(p, 'u_dAlbW', V.dAlbS, V.dAlbE);
  u4f(p, 'u_dRDW', V.dRDryLo, V.dRDryHi, V.dRWetLo, V.dRWetHi); u4f(p, 'u_dDamp', V.dCoatDamp, V.dCoatRDamp, V.dFlakeDamp, V.dWetTint);
  u2f(p, 'u_dTG', V.dTile, V.dGrad);
  u1f(p, 'u_soak', V.soak); u4f(p, 'u_wetP', V.wetRough, V.wetDark, 0, 0); u4f(p, 'u_rainW', V.rsS, V.rsE, V.rvS, V.rvE);
  u2f(p, 'u_saa', V.saaK, V.saaCap);
  const dl = Math.hypot(...v3.sub(cam, hl.pos));
  const remap = V.rrIMin + (V.rrIMax - V.rrIMin)*Math.max(0, Math.min(1, (dl - V.rrDMin)/Math.max(V.rrDMax - V.rrDMin, 1e-3)));
  const aux = 1 + (V.rrAux - 1)*state.ls.n;
  u4f(p, 'u_rr', V.rrOn ? 1 : 0, V.rrBead, V.rrPrism, V.rrPrismScale);
  u3v(p, 'u_rrE', v3.sc(hl.col, V.rrInf*aux*remap));
  u3v(p, 'u_paint', hexLin(V.paintCol));
  const f0l = Math.pow((V.lensIor - 1)/(V.lensIor + 1), 2);
  u4f(p, 'u_lens', V.lensOn ? 1 : 0, f0l, 0.05 + 0.15*V.lensScratch, V.cupRough);
}
function setGlassUniforms(p, cam, shadowM){
  setSkyUniforms(p);
  u3v(p, 'u_cam', cam);
  const Ts = sunTjs(state.sun[1]);
  u3v(p, 'u_sunE', Ts.map(t => t*V.sunIll*(state.sun[1] > -0.03 ? 1 : 0)));
  gl.activeTexture(gl.TEXTURE0); gl.bindTexture(gl.TEXTURE_CUBE_MAP, envTex); u1i(p, 'u_env', 0); u1f(p, 'u_envMax', ENV_MIPS);
  gl.activeTexture(gl.TEXTURE1); gl.bindTexture(gl.TEXTURE_2D, shadowTex); u1i(p, 'u_shadow', 1); uM(p, 'u_shadowM', shadowM); u1f(p, 'u_shTexel', 1/SHADOW_SIZE);
  const t = TINTS[+V.tint]; const tc = hexRGB(t[1]);
  u4f(p, 'u_tint', tc[0], tc[1], tc[2], t[2]/255);
  u3v(p, 'u_splitCol', hexLin(V.splitCol)); u1f(p, 'u_split', V.tintSplit ? 1 : 0); u1f(p, 'u_splitY', 1.3);
  u4f(p, 'u_gd', V.gDS, V.gDE, V.gMute, V.gRoughE); u1f(p, 'u_gTransl', V.gTransl); u1f(p, 'u_dirt', V.L_dirt ? V.dirt : 0); u3v(p, 'u_dirtCol', hexLin(V.dirtCol));
  u1f(p, 'u_dTile', V.dTile); u1i(p, 'u_debug', +V.debug);
}

const HASH = new URLSearchParams(location.hash.slice(1));
const FRAME_LIMIT = +(HASH.get('frames') || 0);
function frame(now){
  try { draw(now); } catch (e){ report('frame: ' + e.message); return; }
  if (FRAME_LIMIT && frames >= FRAME_LIMIT) return;
  requestAnimationFrame(frame);
}
let frames = 0;
function draw(now){
  resize();
  const dt = Math.min(0.1, (now - state.last)/1000); state.last = now;
  if (V.spin) state.yaw += dt*0.25;
  state.sun = sunDir();
  updateLights(now);
  bakeFilm();
  renderEnv();

  const view3 = HOST ? HOST.camera(now) : null;
  const tgt = view3 ? view3.target : V.obj === 'lineup' ? [0, 0.7, 0.8] : V.obj === 'car' ? [0, 0.7, 0] : [0, 0.6, 0];
  const cp = Math.cos(state.pitch);
  const cam = view3 ? view3.eye : v3.add(tgt, v3.sc([Math.sin(state.yaw)*cp, Math.sin(state.pitch), Math.cos(state.yaw)*cp], state.dist));
  const fov = (view3 ? view3.fov : 45)*Math.PI/180, aspect = W/H;
  const upv = view3 ? view3.up : [0,1,0];
  const view = M4.look(cam, tgt, upv), proj = M4.persp(fov, aspect, view3 ? 0.1 : 0.05, view3 ? 900 : 300), vp = M4.mul(proj, view);

  const sun = state.sun;
  const up = Math.abs(sun[1]) > 0.98 ? [0,0,1] : [0,1,0];
  const sc = view3 ? view3.shadow : tgt, sr = view3 ? view3.shadowRadius : 7;
  const lview = M4.look(v3.add(sc, v3.sc(sun, 25)), sc, up);
  const lproj = M4.ortho(-sr, sr, -sr, sr, 1, 60);
  const shadowM = M4.mul(lproj, lview);

  const ls = state.ls;
  const hlOn = hasCar() && ls.head;
  const full = ls.full;
  const intensity = V.hlBase*V.hlMult*V.hlPlayer*V.hlPInt*(full ? V.hlFullInt : 1);
  const range = V.hlRange*V.hlPDist*(full ? V.hlFullDist : 1);
  const pitch = V.hlAngle*Math.PI/180;
  const inner = Math.min(89, V.hlInner/V.hlCone2), outer = Math.min(89.5, Math.max(inner + 0.5, V.hlOuter/V.hlCone2));
  const carM = view3 ? view3.car : IDENT, front = view3 ? view3.lamp : [0, 0.66, 2.3];
  const turn = q => [carM[0]*q[0] + carM[4]*q[1] + carM[8]*q[2], carM[1]*q[0] + carM[5]*q[1] + carM[9]*q[2], carM[2]*q[0] + carM[6]*q[1] + carM[10]*q[2]];
  const hl = {pos: M4.xf(carM, front).slice(0, 3), dir: turn([0, Math.sin(pitch), Math.cos(pitch)]),
    col: hlOn ? v3.sc(hexLin(V.headCol), intensity) : [0,0,0],
    cone: [Math.cos(inner*Math.PI/180), Math.cos(outer*Math.PI/180), range, V.hlExp*V.hlPExp]};

  const draws = sceneDraws();

  gl.bindFramebuffer(gl.FRAMEBUFFER, shadowFbo);
  gl.viewport(0, 0, SHADOW_SIZE, SHADOW_SIZE);
  gl.enable(gl.DEPTH_TEST); gl.depthMask(true); gl.disable(gl.BLEND); gl.disable(gl.CULL_FACE);
  gl.clear(gl.DEPTH_BUFFER_BIT);
  gl.useProgram(P_DEPTH); uM(P_DEPTH, 'u_vp', shadowM);
  if (sun[1] > -0.03) for (const d of draws){ if (d.mesh === 'ground' || d.noShadow || (d.skin && d.skin.mask === 2)) continue; place(P_DEPTH, d); const m = MESH[d.mesh]; gl.bindVertexArray(m.vao); gl.drawElements(gl.TRIANGLES, m.count, gl.UNSIGNED_INT, 0); }

  gl.bindFramebuffer(gl.FRAMEBUFFER, hdrFbo);
  gl.viewport(0, 0, W, H);
  gl.clear(gl.DEPTH_BUFFER_BIT);
  gl.disable(gl.DEPTH_TEST); gl.depthMask(false);
  gl.useProgram(P_SKY); setSkyUniforms(P_SKY);
  const zf = v3.norm(v3.sub(tgt, cam)), xr = v3.norm(v3.cross(zf, upv)), yu = v3.cross(xr, zf);
  u3v(P_SKY, 'u_cR', xr); u3v(P_SKY, 'u_cU', yu); u3v(P_SKY, 'u_cF', zf); u2f(P_SKY, 'u_tanA', Math.tan(fov/2)*aspect, Math.tan(fov/2));
  gl.bindVertexArray(emptyVao); gl.drawArrays(gl.TRIANGLES, 0, 3);

  gl.enable(gl.DEPTH_TEST); gl.depthMask(true); gl.depthFunc(gl.LEQUAL);
  gl.useProgram(P_BODY); setBodyUniforms(P_BODY, cam, shadowM, hl); uM(P_BODY, 'u_vp', vp);
  for (const d of draws){ if (d.glass) continue; setRecord(P_BODY, d.rec); place(P_BODY, d); const m = MESH[d.mesh]; gl.bindVertexArray(m.vao); gl.drawElements(gl.TRIANGLES, m.count, gl.UNSIGNED_INT, 0); }

  gl.useProgram(P_GLASS); setGlassUniforms(P_GLASS, cam, shadowM); uM(P_GLASS, 'u_vp', vp);
  gl.depthMask(false); gl.enable(gl.BLEND); gl.enable(gl.CULL_FACE);
  for (const d of draws){
    if (!d.glass) continue;
    place(P_GLASS, d); u1i(P_GLASS, 'u_crack', d.crack || 0); u1f(P_GLASS, 'u_crackSeed', d.seed || 0); const m = MESH[d.mesh]; gl.bindVertexArray(m.vao);
    for (const face of [gl.FRONT, gl.BACK]){
      gl.cullFace(face);
      gl.blendFunc(gl.ZERO, gl.SRC_COLOR); u1i(P_GLASS, 'u_gpass', 0); gl.drawElements(gl.TRIANGLES, m.count, gl.UNSIGNED_INT, 0);
      gl.blendFunc(gl.ONE, gl.ONE); u1i(P_GLASS, 'u_gpass', 1); gl.drawElements(gl.TRIANGLES, m.count, gl.UNSIGNED_INT, 0);
    }
  }
  gl.disable(gl.BLEND); gl.disable(gl.CULL_FACE); gl.depthMask(true);

  const target = Math.log2(V.key/Math.max(state.avgLum, 1e-9));
  if (state.expLog === null) state.expLog = target;
  state.expLog += (target - state.expLog)*(1 - Math.exp(-dt*0.65*4));
  let ev = V.autoExp ? state.expLog : 0;
  ev = Math.max(V.evMin, Math.min(V.evMax, ev + V.evOff));
  const exposure = Math.pow(2, ev);
  const tmT = Math.max(0, Math.min(1, (ev - V.evBright)/((V.evDark - V.evBright) || 1)));

  gl.disable(gl.DEPTH_TEST); gl.bindVertexArray(emptyVao);
  const nLev = Math.max(1, Math.min(8, Math.round(V.bloomLevels)));
  gl.useProgram(P_DOWN); gl.activeTexture(gl.TEXTURE0); u1i(P_DOWN, 'u_src', 0); u1f(P_DOWN, 'u_exp', exposure);
  for (let i = 0; i < nLev; i++){
    const src = i === 0 ? hdrTex : BLOOM.down[i - 1];
    const ss = i === 0 ? [W, H] : BLOOM.size[i - 1];
    gl.bindFramebuffer(gl.FRAMEBUFFER, BLOOM.downF[i]); gl.viewport(0, 0, BLOOM.size[i][0], BLOOM.size[i][1]);
    gl.bindTexture(gl.TEXTURE_2D, src);
    u2f(P_DOWN, 'u_tx', 1/ss[0], 1/ss[1]); u1f(P_DOWN, 'u_k', i === 0 ? V.bloomK0 : i === 1 ? V.bloomK1 : 0);
    gl.drawArrays(gl.TRIANGLES, 0, 3);
  }
  const bwRaw = BLOOM_SCALES.slice(0, nLev).map(sc => V['bw' + sc]);
  const bwSum = Math.max(bwRaw.reduce((a, b) => a + b, 0), 0.01);
  const tail = bwRaw.map((_, i) => bwRaw.slice(i).reduce((a, b) => a + b, 0)/bwSum);
  let bloomTex = BLOOM.down[nLev - 1];
  gl.useProgram(P_UP); u1i(P_UP, 'u_own', 0); u1i(P_UP, 'u_low', 1);
  for (let i = nLev - 2; i >= 0; i--){
    gl.bindFramebuffer(gl.FRAMEBUFFER, BLOOM.upF[i]); gl.viewport(0, 0, BLOOM.size[i][0], BLOOM.size[i][1]);
    gl.activeTexture(gl.TEXTURE0); gl.bindTexture(gl.TEXTURE_2D, BLOOM.down[i]);
    gl.activeTexture(gl.TEXTURE1); gl.bindTexture(gl.TEXTURE_2D, bloomTex);
    u2f(P_UP, 'u_tx', 1/BLOOM.size[i + 1][0], 1/BLOOM.size[i + 1][1]);
    u1f(P_UP, 'u_f', tail[i] > 1e-6 ? tail[i + 1]/tail[i] : 0);
    gl.drawArrays(gl.TRIANGLES, 0, 3);
    bloomTex = BLOOM.up[i];
  }
  gl.activeTexture(gl.TEXTURE0);

  const cors = [];
  if (V.corOn && hasCar() && (V.debug === '0' || V.debug === '3')){
    for (const l of (HOST ? HOST.lamps() : LAMPS)){
      if (l.broken) continue;
      const e = lampEmission(l.kind); if (e[0] + e[1] + e[2] <= 0) continue;
      const wp = M4.xf(carM, [l.pos[0], l.pos[1], l.pos[2] + l.face*0.03]).slice(0, 3), out = turn([0, 0, l.face]);
      const toCam = v3.sub(cam, wp), dcam = Math.hypot(...toCam);
      const facing = smooth(0.0, 0.4, v3.dot(out, toCam)/dcam);
      const fade = smooth(V.corFadeS, V.corFadeE, dcam);
      const k = (l.kind === 'head' && ls.full) ? V.corFull : 1;
      const amt = facing*Math.max(fade, 0.15)*V.corInt*k;
      if (amt <= 0) continue;
      const c = M4.xf(vp, wp); if (c[3] <= 0) continue;
      const nx = c[0]/c[3], ny = c[1]/c[3], nz = c[2]/c[3];
      if (Math.abs(nx) > 1.1 || Math.abs(ny) > 1.1) continue;
      cors.push([nx*0.5 + 0.5, ny*0.5 + 0.5, nz*0.5 + 0.5, Math.max(2, V.corSize*H*V.corPx*k*(l.kind === 'head' ? 1 : 0.6))], [e[0]*amt*0.04, e[1]*amt*0.04, e[2]*amt*0.04, 0]);
    }
  }

  gl.bindFramebuffer(gl.FRAMEBUFFER, null); gl.viewport(0, 0, W, H);
  gl.useProgram(P_COMP);
  gl.activeTexture(gl.TEXTURE0); gl.bindTexture(gl.TEXTURE_2D, hdrTex); u1i(P_COMP, 'u_hdr', 0);
  gl.activeTexture(gl.TEXTURE1); gl.bindTexture(gl.TEXTURE_2D, bloomTex); u1i(P_COMP, 'u_bloom', 1);
  gl.activeTexture(gl.TEXTURE2); gl.bindTexture(gl.TEXTURE_2D, depthTex); u1i(P_COMP, 'u_depth', 2);
  u1f(P_COMP, 'u_exp', exposure); u4f(P_COMP, 'u_tmA', V.tmA, V.tmB, V.tmC, V.tmD); u4f(P_COMP, 'u_tmB', V.tmEb, V.tmEd, V.tmF, V.tmW);
  u1f(P_COMP, 'u_tmT', tmT); u1f(P_COMP, 'u_bloomI', V.bloomI); u1i(P_COMP, 'u_bloomAdd', V.bloomMix === 'add' ? 1 : 0);
  u4f(P_COMP, 'u_scot', V.scotI, V.scotScale, V.scotBias, ls.n); u3v(P_COMP, 'u_scotCol', [0.368, 0.535, 1.0]);
  u1i(P_COMP, 'u_aces', V.tmMode === 'aces' ? 1 : 0); u4f(P_COMP, 'u_vig', V.vigI, V.vigIn, V.vigOut, V.vigBloomI);
  u1f(P_COMP, 'u_grain', V.grainI); u1f(P_COMP, 'u_time', (frames % 600)/60);
  u1i(P_COMP, 'u_debug', +V.debug); u2f(P_COMP, 'u_res', W, H);
  const nc = Math.min(12, cors.length/2); u1i(P_COMP, 'u_nCor', nc);
  for (let i = 0; i < nc; i++){ u4f(P_COMP, 'u_corP[' + i + ']', ...cors[i*2]); u4f(P_COMP, 'u_corC[' + i + ']', ...cors[i*2+1]); }
  gl.drawArrays(gl.TRIANGLES, 0, 3);

  const glErr = gl.getError();
  if (glErr !== gl.NO_ERROR && frames < 5) report('GL error 0x' + glErr.toString(16));
  frames++;
  if (frames === 3 && !errors.length){ document.body.dataset.status = 'ok'; }
  if (!errors.length){
    if (!HOST) statusEl.textContent = 'sun ' + (Math.asin(sun[1])*180/Math.PI).toFixed(1) + ' deg   exposure log2 ' + ev.toFixed(2) + '   tonemap t ' + tmT.toFixed(2);
  }
  lightReadout();
}

const panel = document.getElementById('panel');
const controls = {};
function fmt(v, step){ const d = step >= 1 ? 0 : Math.min(5, Math.max(0, Math.ceil(-Math.log10(step)))); return (+v).toFixed(d); }
function buildPanel(){
  const groups = {};
  const open = new Set(['Scene', 'Layers', 'Paint']);
  for (const p of PARAMS){
    if (!groups[p.g]){ const d = document.createElement('details'); if (open.has(p.g)) d.open = true; d.innerHTML = '<summary>' + p.g + '</summary>'; panel.appendChild(d); groups[p.g] = d; }
    const row = document.createElement('div'); row.className = 'row';
    const lab = document.createElement('div'); lab.className = 'lab'; lab.textContent = p.l;
    let input, val = document.createElement('div'); val.className = 'val';
    if (p.type === 'f'){
      input = document.createElement('input'); input.type = 'range'; input.min = p.min; input.max = p.max; input.step = p.step; input.value = p.v;
      input.oninput = () => { V[p.k] = +input.value; val.textContent = fmt(V[p.k], p.step); onChange(p.k); };
      val.textContent = fmt(p.v, p.step);
    } else if (p.type === 'b'){
      input = document.createElement('input'); input.type = 'checkbox'; input.checked = p.v;
      input.onchange = () => { V[p.k] = input.checked; onChange(p.k); };
    } else if (p.type === 'c'){
      val = null;
      input = document.createElement('input'); input.type = 'color'; input.value = p.v;
      input.oninput = () => { V[p.k] = input.value; onChange(p.k); };
    } else {
      input = document.createElement('select'); row.className = 'row wide';
      for (const [v, t] of p.opts){ const o = document.createElement('option'); o.value = v; o.textContent = t; input.appendChild(o); }
      input.value = p.v; input.onchange = () => { V[p.k] = input.value; onChange(p.k); };
      val = null;
    }
    row.appendChild(lab); row.appendChild(input); if (val) row.appendChild(val);
    groups[p.g].appendChild(row);
    controls[p.k] = {input, val, p};
    if (p.k === 'hlMode') addLightButtons(groups[p.g]);
  }
}
function addLightButtons(parent){
  const b = document.createElement('div'); b.className = 'btns';
  const mk = (t, f) => { const x = document.createElement('button'); x.textContent = t; x.onclick = f; b.appendChild(x); return x; };
  mk('Indicator L', () => indicatorPress('L')); mk('Indicator R', () => indicatorPress('R')); mk('Hazards', hazardPress);
  mk('Brake tap', () => { setV('brake', 1); setTimeout(() => setV('brake', 0), 150); });
  parent.appendChild(b);
  const s = document.createElement('div'); s.id = 'lstate'; parent.appendChild(s);
  const n = document.createElement('div'); n.className = 'note';
  n.textContent = 'Brake lights: engine on, pedal above 0.1 and no handbrake, for 500 ms at least. Reverse: engine on and throttle below -0.01. Hazards override the indicators. Automatic headlights come on when the night factor passes the car\'s own r.';
  parent.appendChild(n);
}
function lightReadout(){
  const el = document.getElementById('lstate'); if (!el) return;
  const ls = state.ls;
  el.textContent = 'night n ' + ls.n.toFixed(2) + '  head ' + (ls.head ? (ls.full ? 'FULL' : 'on') : 'off') +
    '\nbrake ' + (ls.brakeOn ? 'ON' : 'off') + '  reverse ' + (ls.rev ? 'ON' : 'off') +
    '\nind L ' + (ls.left ? 'on' : 'off') + '  ind R ' + (ls.right ? 'on' : 'off') + '  hazard ' + (ls.hazard ? 'on' : 'off');
}
function setV(k, v){
  V[k] = v; const c = controls[k]; if (!c) return;
  if (c.p.type === 'b') c.input.checked = v; else c.input.value = v;
  if (c.val && c.p.type === 'f') c.val.textContent = fmt(v, c.p.step);
}
function onChange(k){
  if (k === 'colPreset'){ const c = NAMED_COLOURS.find(x => x[0] === V.colPreset); if (c){ setV('col', '#' + c[1]); setV('specCol', '#' + c[1]); } }
  if (k === 'coatPreset') applyCoat(V.coatPreset);
  if (k === 'finPreset'){ const f = FINISHES.find(x => x[0] === V.finPreset); if (f){ setV('metLo', f[1]); setV('metHi', f[2]); setV('rouLo', f[3]); setV('rouHi', f[4]); } }
  if (k === 'dirtPreset'){ const d = DIRT_COLOURS.find(x => x[0] === V.dirtPreset); if (d) setV('dirtCol', '#' + d[1]); }
  if (k === 'obj'){ state.dist = V.obj === 'lineup' ? 10 : V.obj === 'car' ? 8 : 3.2; }
}
function applyCoat(id){
  const c = COATS.find(x => x[0] === id); if (!c) return;
  const [, useCC, ccI, ccR, useF, fCov, fSize, fTilt, useA, aI, ovr, bR, useS, fIor, fT] = c;
  setV('coatStr', useCC ? ccI : 0); setV('coatRough', ccR);
  setV('flkCov', useF ? fCov : 0); setV('flkSize', fSize); setV('flkTilt', fTilt);
  setV('aniso', useA ? aI : 0); setV('ovr', !!ovr); setV('baseRough', bR); setV('useSpec', !!useS);
  setV('filmIor', fIor); setV('filmThick', fT);
}

if (!HOST){
  let drag = null;
canvas.addEventListener('pointerdown', e => { drag = [e.clientX, e.clientY]; canvas.setPointerCapture(e.pointerId); canvas.style.cursor = 'grabbing'; });
canvas.addEventListener('pointermove', e => { if (!drag) return; state.yaw -= (e.clientX - drag[0])*0.006; state.pitch = Math.max(-0.05, Math.min(1.45, state.pitch + (e.clientY - drag[1])*0.006)); drag = [e.clientX, e.clientY]; });
canvas.addEventListener('pointerup', () => { drag = null; canvas.style.cursor = 'grab'; });
canvas.addEventListener('wheel', e => { e.preventDefault(); state.dist = Math.max(0.6, Math.min(40, state.dist*Math.exp(e.deltaY*0.001))); }, {passive: false});
}

buildPanel();
applyCoat(V.coatPreset);
state.dist = 10;
for (const [k, raw] of HASH){
  const c = controls[k]; if (!c) continue;
  const v = c.p.type === 'f' ? +raw : c.p.type === 'b' ? raw === '1' : c.p.type === 'c' ? '#' + raw : raw;
  setV(k, v); onChange(k);
}
if (HASH.get('yaw')) state.yaw = +HASH.get('yaw');
if (HASH.get('pitch')) state.pitch = +HASH.get('pitch');
if (HASH.get('dist')) state.dist = +HASH.get('dist');
if (HOST) HOST.ready(); else requestAnimationFrame(frame);
