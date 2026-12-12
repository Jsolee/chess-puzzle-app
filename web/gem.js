// Real-time cut stones. The same meshes and the same material as the app's Metal renderer (Scachs/Design/Gem.metal):
// a first pass records the far side of the stone, the second traces light in and out of it, a third makes it bloom.

// absorption colour, density, glow, glow strength, ior, kind (0 glass, 1 jade, 2 lapis, 3 opal, 4 obsidian)
export const MINERALS = {
  aquamarine: [[.22,.82,.95], .95, [.10,.65,.90], .16, 1.62, 0],
  amethyst:   [[.55,.18,.92], 1.15, [.45,.10,.85], .18, 1.62, 0],
  sapphire:   [[.07,.26,.95], 1.25, [.03,.18,.90], .20, 1.76, 0],
  emerald:    [[.05,.80,.38], 1.15, [.02,.70,.30], .16, 1.62, 0],
  ruby:       [[.95,.04,.17], 1.20, [.90,.02,.12], .18, 1.76, 0],
  topaz:      [[1.0,.62,.10], .95, [1.0,.45,.05], .14, 1.72, 0],
  rose:       [[1.0,.52,.66], .75, [.95,.35,.55], .14, 1.55, 0],
  citrine:    [[1.0,.86,.12], .90, [1.0,.72,.02], .14, 1.55, 0],
  jade:       [[.20,.62,.38], 1.0, [.18,.75,.42], .10, 1.60, 1],
  lapis:      [[.05,.09,.55], 1.0, [.15,.25,.95], .08, 1.60, 2],
  opal:       [[.92,.94,1.0], .20, [.60,.75,1.0], .10, 1.45, 3],
  obsidian:   [[.10,.07,.22], 2.4, [.30,.18,.70], .08, 1.75, 4],
};

const VERT = `#version 300 es
layout(location=0) in vec3 aPos; layout(location=1) in vec3 aNormal; layout(location=2) in vec2 aShard;
uniform mat4 uViewProj, uModel; uniform vec3 uCentres[26]; uniform vec4 uMove[26]; uniform vec4 uTurn[26]; uniform float uShards;
out vec3 vWorld, vNormal, vObject; out float vInner;
vec3 spin(vec3 v, vec3 k, float a){ return v*cos(a) + cross(k,v)*sin(a) + k*dot(k,v)*(1.0-cos(a)); }
void main(){
  vec3 p = aPos, n = aNormal;
  vObject = aPos; vInner = aShard.y;
  if (uShards > 0.5) {
    int i = int(aShard.x + 0.5);
    vec3 c = uCentres[i];
    p = spin(p - c, uTurn[i].xyz, uTurn[i].w) * uMove[i].w + c + uMove[i].xyz;
    n = spin(n, uTurn[i].xyz, uTurn[i].w);
  }
  vec4 world = uModel * vec4(p, 1.0);
  vWorld = world.xyz; vNormal = mat3(uModel) * n;
  gl_Position = uViewProj * world;
}`;

const ENV = `
uniform vec3 uGlow; uniform float uEnv;
float box(vec3 d, vec3 dir, vec2 half_, float soft){
  float f = dot(d, dir); if (f <= 0.0) return 0.0;
  vec3 r = normalize(cross(dir, vec3(0.0,1.0,0.001))), u = cross(r, dir);
  vec2 q = abs(vec2(dot(d,r), dot(d,u)) / f) - half_;
  return 1.0 - smoothstep(-soft, soft, max(q.x, q.y));
}
// A dark studio with a few hard lamps: as the stone turns, facets catch one and flare.
vec3 env(vec3 d){
  vec3 c = mix(vec3(0.012,0.013,0.026), vec3(0.10,0.115,0.17), smoothstep(-0.4, 0.9, d.y));
  c += vec3(1.00,0.98,0.95) * 5.0 * box(d, normalize(vec3(-0.55,0.62,0.56)), vec2(0.20,0.34), 0.06);
  c += vec3(0.80,0.88,1.00) * 3.4 * box(d, normalize(vec3( 0.93,0.12,0.34)), vec2(0.05,0.70), 0.03);
  c += vec3(1.00,0.86,0.74) * 2.0 * box(d, normalize(vec3(-0.97,-0.02,0.12)), vec2(0.06,0.55), 0.03);
  c += vec3(1.00,1.00,1.00) * 1.7 * box(d, normalize(vec3( 0.10,0.99,-0.05)), vec2(0.55,0.35), 0.20);
  c += vec3(1.00,1.00,1.00) * 6.0 * box(d, normalize(vec3( 0.42,0.52,0.74)), vec2(0.035,0.035), 0.012);
  c += vec3(1.00,1.00,1.00) * 7.0 * box(d, normalize(vec3(-0.20,0.28,-0.94)), vec2(0.05,0.30), 0.015);
  c += vec3(1.00,1.00,1.00) * 4.0 * box(d, normalize(vec3( 0.66,-0.30,-0.69)), vec2(0.16,0.05), 0.015);
  c += uGlow * 2.6 * box(d, normalize(vec3(0.05,-0.82,-0.57)), vec2(0.75,0.45), 0.35);
  c += uGlow * 1.5 * box(d, normalize(vec3(0.75,0.20,-0.63)), vec2(0.30,0.55), 0.25);
  return c * uEnv;
}`;

const BACK = `#version 300 es
precision highp float;
in vec3 vWorld, vNormal; uniform vec3 uCam; out vec4 o;
void main(){ o = vec4(normalize(vNormal), distance(uCam, vWorld)); }`;

const FRONT = `#version 300 es
precision highp float;
in vec3 vWorld, vNormal, vObject; in float vInner;
uniform vec3 uCam, uAbsorb; uniform float uDensity, uGlowStrength, uIor, uCharge, uFill, uFillY, uFade; uniform int uKind;
uniform sampler2D uBack; uniform vec2 uRes;
out vec4 o;
${ENV}
float hash(vec3 p){ p = fract(p * 0.3183099 + 0.1); p *= 17.0; return fract(p.x * p.y * p.z * (p.x + p.y + p.z)); }
float noise(vec3 x){
  vec3 i = floor(x), f = fract(x); f = f*f*(3.0-2.0*f);
  return mix(mix(mix(hash(i),hash(i+vec3(1,0,0)),f.x), mix(hash(i+vec3(0,1,0)),hash(i+vec3(1,1,0)),f.x), f.y),
             mix(mix(hash(i+vec3(0,0,1)),hash(i+vec3(1,0,1)),f.x), mix(hash(i+vec3(0,1,1)),hash(i+vec3(1,1,1)),f.x), f.y), f.z);
}
float fbm(vec3 p){ float a = 0.5, s = 0.0; for (int i = 0; i < 4; i++) { s += a * noise(p); p *= 2.07; a *= 0.5; } return s; }
void main(){
  vec3 N = normalize(vNormal), V = normalize(uCam - vWorld);
  if (dot(N, V) < 0.0) N = -N;
  float cosi = clamp(dot(N, V), 0.0, 1.0);
  float F0 = pow((uIor - 1.0) / (uIor + 1.0), 2.0);
  float F = F0 + (1.0 - F0) * pow(1.0 - cosi, 5.0);
  vec3 mirror = env(reflect(-V, N));
  vec4 far = texture(uBack, gl_FragCoord.xy / uRes);
  vec3 Nb = dot(far.xyz, far.xyz) > 0.1 ? normalize(far.xyz) : -N;
  float thick = clamp(far.a - distance(uCam, vWorld), 0.12, 2.2);
  vec3 color;
  if (uKind == 0) {
    vec3 body;
    for (int c = 0; c < 3; c++) {
      float ior = uIor + float(c - 1) * 0.045;     // dispersion: each colour bends its own way
      vec3 T = refract(-V, N, 1.0 / ior);
      vec3 inside = -Nb;
      if (dot(T, inside) > 0.0) inside = -inside;
      vec3 out_ = refract(T, inside, ior);
      float lost = 1.0;
      if (dot(out_, out_) < 0.01) {                // trapped: bounce once more off a facet inside
        vec3 bounce = reflect(T, inside);
        vec3 other = normalize(floor(bounce * 3.0) + 0.5);
        out_ = reflect(bounce, other); lost = 0.85;
      }
      body[c] = env(out_)[c] * lost;
    }
    vec3 absorb = pow(uAbsorb, vec3(thick * uDensity * 1.55));
    // Facets behind facets: a mosaic of dark and lit patches that shifts as it turns.
    vec3 deep = vObject * 4.2 + refract(-V, N, 0.62) * 2.3;
    float cell = hash(floor(deep + 0.45 * floor(deep.yzx * 1.7)));
    float mosaic = 0.16 + 2.1 * cell * cell * cell;
    float spark = pow(hash(floor(deep * 1.9) + 7.0), 14.0) * 7.0;
    color = body * absorb * mosaic * 1.5 + absorb * (uGlow * uGlowStrength * 1.1 * mosaic + spark * 0.55);
    color = mix(color, mirror, clamp(F * 1.7, 0.0, 1.0)) + mirror * 0.08;
  } else {
    vec3 p = vObject * 2.4;
    float wrap = clamp(dot(N, normalize(vec3(-0.5, 0.7, 0.5))) * 0.6 + 0.4, 0.0, 1.0);
    vec3 base;
    if (uKind == 1) {                              // jade: clouded green, a waxy glow from within
      float v = fbm(p + fbm(p * 1.7) * 1.8);
      base = mix(vec3(0.015,0.14,0.07), vec3(0.34,0.70,0.45), smoothstep(0.30, 0.72, v));
      color = base * (0.35 + wrap * 0.9) + uGlow * 0.10 * pow(1.0 - cosi, 2.0);
    } else if (uKind == 2) {                       // lapis: deep blue, flecks of gold
      base = mix(vec3(0.008,0.014,0.10), vec3(0.04,0.09,0.48), fbm(p * 1.3));
      float fleck = smoothstep(0.78, 0.86, noise(p * 7.0)) * smoothstep(0.45, 0.65, fbm(p * 2.0));
      color = base * (0.35 + wrap) + vec3(1.0,0.72,0.25) * fleck * (0.4 + wrap * 1.4);
    } else if (uKind == 3) {                       // opal: milk with colours that move as you turn it
      float a = cosi * 2.2 + fbm(p * 1.6) * 3.6 + dot(N, vec3(0.7,0.2,0.4));
      vec3 play = 0.5 + 0.5 * cos(6.2832 * (a + vec3(0.0, 0.33, 0.67)));
      base = vec3(0.34,0.37,0.46);
      float flake = smoothstep(0.36, 0.62, fbm(p * 2.6 + 4.0));
      color = base * (0.35 + wrap * 0.85) + play * flake * 0.95 + play.zxy * 0.10;
    } else {                                       // obsidian: black glass, a violet edge
      color = vec3(0.004,0.003,0.010) + uGlow * 0.30 * pow(1.0 - cosi, 3.0);
      F = 0.09 + 0.91 * pow(1.0 - cosi, 4.0);
    }
    color = color + mirror * clamp(F * 1.5 + 0.03, 0.0, 1.0);
  }
  float alpha = 0.97;
  // Not yet filled: the part above the line is grey and thin.
  if (uFill < 1.0) {
    float line = uFillY;
    if (vObject.y > line) { float g = dot(color, vec3(0.299,0.587,0.114)); color = vec3(g) * 0.34; alpha = 0.55; }
    color += mix(uGlow, vec3(1.0), 0.6) * 2.4 * (1.0 - smoothstep(0.0, 0.025, abs(vObject.y - line))) * step(0.001, uFill);
  }
  if (uCharge > 0.0) {
    // Light building inside; the faces the cracks open onto are white hot.
    color += uGlow * uCharge * uCharge * (0.12 + 0.75 * pow(1.0 - cosi, 1.5));
    if (vInner > 0.5) color = mix(color, mix(uGlow, vec3(1.0), uCharge * 0.8) * (2.0 + 9.0 * uCharge), clamp(uCharge * 1.6, 0.0, 1.0));
  }
  o = vec4(color, alpha) * uFade;
}`;

const QUAD = `#version 300 es
out vec2 uv; void main(){ uv = vec2((gl_VertexID << 1) & 2, gl_VertexID & 2); gl_Position = vec4(uv * 2.0 - 1.0, 0.0, 1.0); }`;

const COMPOSE = `#version 300 es
precision highp float;
in vec2 uv; uniform sampler2D uColor; uniform float uBloom, uFlash; uniform vec3 uTint; uniform vec2 uCentre; uniform float uAspect;
out vec4 o;
vec3 aces(vec3 x){ return clamp((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14), 0.0, 1.0); }
void main(){
  vec4 c = textureLod(uColor, uv, 0.0);
  vec3 bloom = vec3(0.0);
  for (int l = 2; l <= 6; l++) {
    vec2 px = exp2(float(l)) / vec2(textureSize(uColor, 0));
    vec3 s = textureLod(uColor, uv + px * vec2(0.7, 0.4), float(l)).rgb + textureLod(uColor, uv - px * vec2(0.7, 0.4), float(l)).rgb
           + textureLod(uColor, uv + px * vec2(-0.4, 0.7), float(l)).rgb + textureLod(uColor, uv - px * vec2(-0.4, 0.7), float(l)).rgb;
    bloom += max(s * 0.25 - 0.78, 0.0) * (l < 4 ? 0.5 : 0.8);
  }
  vec3 light = bloom * uBloom;
  if (uFlash > 0.0) {
    float d = length((uv - uCentre) * vec2(uAspect, 1.0));
    vec2 e = smoothstep(vec2(0.0), vec2(0.22), uv) * smoothstep(vec2(0.0), vec2(0.22), 1.0 - uv);
    light += mix(vec3(1.0), uTint, smoothstep(0.0, 0.5, d)) * uFlash * 3.0 * exp(-d * 3.2) * e.x * e.y;
  }
  vec3 rgb = aces(c.rgb * 1.05 + light);
  rgb = pow(rgb, vec3(1.0 / 2.2));
  float a = clamp(max(c.a, dot(aces(light), vec3(0.333)) * 1.4), 0.0, 1.0);
  o = vec4(min(rgb, vec3(a)), a);
}`;

const mul = (a, b) => { const o = new Float32Array(16); for (let c = 0; c < 4; c++) for (let r = 0; r < 4; r++) o[c*4+r] = a[r]*b[c*4] + a[4+r]*b[c*4+1] + a[8+r]*b[c*4+2] + a[12+r]*b[c*4+3]; return o; };
function perspective(fov, aspect, near, far){ const f = 1 / Math.tan(fov / 2); return new Float32Array([f / aspect,0,0,0, 0,f,0,0, 0,0,(far+near)/(near-far),-1, 0,0,2*far*near/(near-far),0]); }
function lookAt(eye, at){
  const z = norm([eye[0]-at[0], eye[1]-at[1], eye[2]-at[2]]), x = norm(cross([0,1,0], z)), y = cross(z, x);
  return new Float32Array([x[0],y[0],z[0],0, x[1],y[1],z[1],0, x[2],y[2],z[2],0, -dot(x,eye),-dot(y,eye),-dot(z,eye),1]);
}
const cross = (a, b) => [a[1]*b[2]-a[2]*b[1], a[2]*b[0]-a[0]*b[2], a[0]*b[1]-a[1]*b[0]];
const dot = (a, b) => a[0]*b[0] + a[1]*b[1] + a[2]*b[2];
const norm = a => { const l = Math.hypot(...a) || 1; return [a[0]/l, a[1]/l, a[2]/l]; };
/// Translate, then turn about y and x around the middle height of a piece, then scale.
function model({x = 0, y = 0, z = 0, turn = 0, tip = 0, roll = 0, scale = 1} = {}){
  const c = Math.cos(turn), s = Math.sin(turn), ct = Math.cos(tip), st = Math.sin(tip), h = 1.1;
  const ry = [c,0,-s,0, 0,1,0,0, s,0,c,0, 0,0,0,1], rx = [1,0,0,0, 0,ct,st,0, 0,-st,ct,0, 0,0,0,1];
  const rz = [Math.cos(roll),Math.sin(roll),0,0, -Math.sin(roll),Math.cos(roll),0,0, 0,0,1,0, 0,0,0,1];
  const down = [1,0,0,0, 0,1,0,0, 0,0,1,0, 0,-h,0,1], up = [scale,0,0,0, 0,scale,0,0, 0,0,scale,0, x,y+h*scale,z,1];
  return mul(up, mul(rz, mul(rx, mul(ry, down))));
}

/// The page turns this down when frames come slower than 24 a second: less sharp, never less smooth.
export const quality = {scale: 1};

export function createRenderer(canvas, base = 'a/'){
  const gl = canvas.getContext('webgl2', {premultipliedAlpha: true, antialias: false});
  if (!gl || !gl.getExtension('EXT_color_buffer_float')) return null;
  const program = (vs, fs) => {
    const p = gl.createProgram();
    for (const [type, src] of [[gl.VERTEX_SHADER, vs], [gl.FRAGMENT_SHADER, fs]]) {
      const s = gl.createShader(type); gl.shaderSource(s, src); gl.compileShader(s);
      if (!gl.getShaderParameter(s, gl.COMPILE_STATUS)) throw new Error(gl.getShaderInfoLog(s));
      gl.attachShader(p, s);
    }
    gl.linkProgram(p);
    if (!gl.getProgramParameter(p, gl.LINK_STATUS)) throw new Error(gl.getProgramInfoLog(p));
    const names = {};
    return {p, u: n => n in names ? names[n] : (names[n] = gl.getUniformLocation(p, n))};
  };
  const back = program(VERT, BACK), front = program(VERT, FRONT), compose = program(QUAD, COMPOSE);

  const meshes = {};
  function mesh(name){
    if (meshes[name]) return meshes[name];
    const m = meshes[name] = {count: 0, shards: null};
    m.loaded = fetch(`${base}${name}.mesh`).then(r => r.arrayBuffer()).then(buffer => {
      const head = new Uint32Array(buffer, 0, 2), count = head[0], shards = head[1];
      if (shards) m.shards = new Float32Array(buffer, 8, shards * 3);
      const data = new Float32Array(buffer, 8 + shards * 12, count * 8);
      m.vao = gl.createVertexArray(); gl.bindVertexArray(m.vao);
      gl.bindBuffer(gl.ARRAY_BUFFER, gl.createBuffer()); gl.bufferData(gl.ARRAY_BUFFER, data, gl.STATIC_DRAW);
      for (const [i, size, offset] of [[0,3,0], [1,3,12], [2,2,24]]) { gl.enableVertexAttribArray(i); gl.vertexAttribPointer(i, size, gl.FLOAT, false, 32, offset); }
      gl.bindVertexArray(null);
      m.count = count;
    });
    return m;
  }

  let size = [0, 0], targets = null;
  function allocate(w, h){
    if (targets) for (const t of targets.all) { t instanceof WebGLTexture ? gl.deleteTexture(t) : t instanceof WebGLRenderbuffer ? gl.deleteRenderbuffer(t) : gl.deleteFramebuffer(t); }
    const texture = (levels) => {
      const t = gl.createTexture(); gl.bindTexture(gl.TEXTURE_2D, t); gl.texStorage2D(gl.TEXTURE_2D, levels, gl.RGBA16F, w, h);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, levels > 1 ? gl.LINEAR_MIPMAP_LINEAR : gl.NEAREST);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, levels > 1 ? gl.LINEAR : gl.NEAREST);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE); gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
      return t;
    };
    const depth = samples => { const r = gl.createRenderbuffer(); gl.bindRenderbuffer(gl.RENDERBUFFER, r); gl.renderbufferStorageMultisample(gl.RENDERBUFFER, samples, gl.DEPTH_COMPONENT24, w, h); return r; };
    const framebuffer = () => gl.createFramebuffer();
    const farTex = texture(1), farDepth = depth(0), farFb = framebuffer();
    gl.bindFramebuffer(gl.FRAMEBUFFER, farFb);
    gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, farTex, 0);
    gl.framebufferRenderbuffer(gl.FRAMEBUFFER, gl.DEPTH_ATTACHMENT, gl.RENDERBUFFER, farDepth);
    const samples = Math.min(4, gl.getParameter(gl.MAX_SAMPLES));
    const msColor = gl.createRenderbuffer(); gl.bindRenderbuffer(gl.RENDERBUFFER, msColor); gl.renderbufferStorageMultisample(gl.RENDERBUFFER, samples, gl.RGBA16F, w, h);
    const msDepth = depth(samples), msFb = framebuffer();
    gl.bindFramebuffer(gl.FRAMEBUFFER, msFb);
    gl.framebufferRenderbuffer(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.RENDERBUFFER, msColor);
    gl.framebufferRenderbuffer(gl.FRAMEBUFFER, gl.DEPTH_ATTACHMENT, gl.RENDERBUFFER, msDepth);
    const colorTex = texture(Math.floor(Math.log2(Math.max(w, h))) + 1), colorFb = framebuffer();
    gl.bindFramebuffer(gl.FRAMEBUFFER, colorFb);
    gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, colorTex, 0);
    targets = {farTex, farFb, msFb, colorTex, colorFb, all: [farTex, farDepth, farFb, msColor, msDepth, msFb, colorTex, colorFb]};
  }

  /// items: {mesh, mineral, at (see model), square, fill, fade, charge, shards: {move: Float32Array(104), turn: Float32Array(104)}}
  /// view: {square, flash, flashAt, light}
  /// A `square` is [left, top, side] in CSS pixels of the canvas: where the 3.04-unit square of the stills lands.
  /// An item without one takes the view's, and that one defaults to the canvas height, centred.
  function render(items, view = {}){
    const cw = canvas.clientWidth, ch = canvas.clientHeight;
    if (!cw || !ch) return;
    // Large canvases give up some sharpness rather than frames.
    const dpr = Math.min(2, devicePixelRatio || 1, Math.sqrt(3.2e6 / (cw * ch))) * quality.scale;
    const w = Math.max(1, Math.round(cw * dpr)), h = Math.max(1, Math.round(ch * dpr));
    if (w !== size[0] || h !== size[1]) { size = [w, h]; canvas.width = w; canvas.height = h; allocate(w, h); }
    const {square = [(cw - ch) / 2, 0, ch], flash = 0, flashAt, light = 1} = view;
    const dist = 11.4, elev = 12 * Math.PI / 180, fov = 2 * Math.atan(1.52 / dist);
    const eye = [0, 1.36 + Math.sin(elev) * dist, Math.cos(elev) * dist];
    const camera = mul(perspective(fov, 1, 1, 60), lookAt(eye, [0, 1.36, 0]));
    // `layer` puts an item in front of the ones that overlap it, whatever their depths say.
    const place = ([x, y, side], layer = 0) => mul(new Float32Array([side / cw,0,0,0, 0,side / ch,0,0, 0,0,1,0, (2 * x + side) / cw - 1, 1 - (2 * y + side) / ch, -layer * .05,1]), camera);

    const draw = (pass) => {
      for (const it of items) {
        const m = mesh(it.mesh);
        if (!m.count || it.fade === 0) continue;
        const [absorb, density, glow, strength, ior, kind] = MINERALS[it.mineral];
        gl.uniformMatrix4fv(pass.u('uViewProj'), false, place(it.square || square, it.layer));
        gl.uniformMatrix4fv(pass.u('uModel'), false, model(it.at));
        gl.uniform3fv(pass.u('uCam'), eye);
        gl.uniform1f(pass.u('uShards'), m.shards && it.shards ? 1 : 0);
        if (m.shards && it.shards) {
          gl.uniform3fv(pass.u('uCentres'), m.shards);
          gl.uniform4fv(pass.u('uMove'), it.shards.move);
          gl.uniform4fv(pass.u('uTurn'), it.shards.turn);
        }
        if (pass === front) {
          gl.uniform3fv(pass.u('uAbsorb'), absorb); gl.uniform1f(pass.u('uDensity'), density);
          gl.uniform3fv(pass.u('uGlow'), glow); gl.uniform1f(pass.u('uGlowStrength'), strength);
          gl.uniform1f(pass.u('uIor'), ior); gl.uniform1i(pass.u('uKind'), kind);
          gl.uniform1f(pass.u('uCharge'), it.charge || 0); gl.uniform1f(pass.u('uFade'), it.fade ?? 1);
          const fill = it.fill ?? 1;
          gl.uniform1f(pass.u('uFill'), fill); gl.uniform1f(pass.u('uFillY'), (it.top || 1.9) * fill);
          gl.uniform1f(pass.u('uEnv'), light * (it.light || 1));
        }
        gl.bindVertexArray(m.vao);
        gl.drawArrays(gl.TRIANGLES, 0, m.count);
      }
    };

    gl.viewport(0, 0, w, h);
    gl.enable(gl.DEPTH_TEST); gl.enable(gl.CULL_FACE); gl.disable(gl.BLEND);
    // the far side
    gl.bindFramebuffer(gl.FRAMEBUFFER, targets.farFb);
    gl.clearColor(0, 0, 0, 0); gl.clearDepth(0); gl.depthFunc(gl.GREATER); gl.cullFace(gl.FRONT);
    gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT);
    gl.useProgram(back.p); draw(back);
    // the near side
    gl.bindFramebuffer(gl.FRAMEBUFFER, targets.msFb);
    gl.clearDepth(1); gl.depthFunc(gl.LESS); gl.disable(gl.CULL_FACE);
    gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT);
    gl.useProgram(front.p);
    gl.activeTexture(gl.TEXTURE0); gl.bindTexture(gl.TEXTURE_2D, targets.farTex);
    gl.uniform1i(front.u('uBack'), 0); gl.uniform2f(front.u('uRes'), w, h);
    draw(front);
    gl.bindFramebuffer(gl.READ_FRAMEBUFFER, targets.msFb); gl.bindFramebuffer(gl.DRAW_FRAMEBUFFER, targets.colorFb);
    gl.blitFramebuffer(0, 0, w, h, 0, 0, w, h, gl.COLOR_BUFFER_BIT, gl.NEAREST);
    gl.bindTexture(gl.TEXTURE_2D, targets.colorTex); gl.generateMipmap(gl.TEXTURE_2D);
    // bloom and tone
    gl.bindFramebuffer(gl.FRAMEBUFFER, null);
    gl.disable(gl.DEPTH_TEST);
    gl.clearColor(0, 0, 0, 0); gl.clear(gl.COLOR_BUFFER_BIT);
    gl.useProgram(compose.p); gl.bindVertexArray(null);
    gl.uniform1i(compose.u('uColor'), 0); gl.uniform1f(compose.u('uBloom'), 1); gl.uniform1f(compose.u('uFlash'), flash);
    gl.uniform3fv(compose.u('uTint'), items[0] ? MINERALS[items[0].mineral][2] : [1, 1, 1]);
    const at = flashAt || [square[0] + square[2] / 2, square[1] + square[2] / 2];
    gl.uniform2f(compose.u('uCentre'), at[0] / cw, 1 - at[1] / ch); gl.uniform1f(compose.u('uAspect'), w / h);
    gl.drawArrays(gl.TRIANGLES, 0, 3);
  }

  return {render, load: names => Promise.all(names.map(n => mesh(n).loaded)), shards: name => mesh(name).shards};
}
