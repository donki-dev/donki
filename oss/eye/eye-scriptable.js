function EYECORE() {
"use strict";
  const sqrtf = Math.sqrt, powf = Math.pow, expf = Math.exp, sinf = Math.sin, cosf = Math.cos, atanf = Math.atan,
        atan2f = Math.atan2, acosf = Math.acos, fabsf = Math.abs, floorf = Math.floor, ceilf = Math.ceil,
        fminf = Math.min, fmaxf = Math.max, fmodf = (a, b) => a % b, hypotf = Math.hypot;
  const __i = x => x | 0, atan2 = Math.atan2, fmin = Math.min, fmax = Math.max, sqrt = Math.sqrt, pow = Math.pow, exp = Math.exp, sin = Math.sin, cos = Math.cos, fabs = Math.abs, floor = Math.floor;
  function C3(r, g, b) { return {r, g, b}; }
  function cadd(a, b) { return {r: a.r + b.r, g: a.g + b.g, b: a.b + b.b}; }
  function cmul(a, k) { return {r: a.r * k, g: a.g * k, b: a.b * k}; }
  function cmulc(a, b) { return {r: a.r * b.r, g: a.g * b.g, b: a.b * b.b}; }
  function cmix(a, b, t) { return {r: a.r + (b.r - a.r) * t, g: a.g + (b.g - a.g) * t, b: a.b + (b.b - a.b) * t}; }
  function clampf(v, a, b) { return v < a ? a : v > b ? b : v; }
  function sat(v) { return v < 0 ? 0 : v > 1 ? 1 : v; }
  function sstep(a, b, x) { let t = sat((x - a) / (b - a)); return t * t * (3 - 2 * t); }
  function sq(x) { return x * x; }
  function mixf(a, b, t) { return a + (b - a) * t; }
  function approach(cur, tgt, rate, dt) { return cur + (tgt - cur) * (1 - Math.exp(-dt * rate)); }
  let rng_state = 12345;
  function frand() {
    rng_state ^= rng_state << 13; rng_state >>>= 0;
    rng_state ^= rng_state >>> 17;
    rng_state ^= rng_state << 5; rng_state >>>= 0;
    return (rng_state & 0xffffff) / 16777216;
  }
  function urand() { return Math.random(); }
  function hash3(x, y, z) {
    let h = (Math.imul(x | 0, 374761393) + Math.imul(y | 0, 668265263) + Math.imul(z | 0, -2048144777)) | 0;
    h = Math.imul(h ^ (h >>> 13), 1274126177);
    h ^= h >>> 16;
    return (h & 0xffffff) / 16777215;
  }

  const P_ = (name, i, m, o, slit = 0, glow = 0, stars = 0, type = 0) =>
    ({name, inner: C3(...i), mid: C3(...m), outer: C3(...o), slit, glow, stars, type});
  const PAL = [
    P_("изумруд", [0.98, 0.78, 0.32], [0.22, 0.62, 0.40], [0.05, 0.26, 0.22]),
    P_("лёд", [0.88, 0.95, 1.00], [0.30, 0.60, 0.95], [0.06, 0.17, 0.45]),
    P_("янтарь", [1.00, 0.82, 0.38], [0.80, 0.45, 0.13], [0.32, 0.13, 0.04]),
    P_("орех", [0.85, 0.62, 0.25], [0.45, 0.42, 0.18], [0.18, 0.20, 0.10]),
    P_("серый", [0.80, 0.78, 0.62], [0.52, 0.60, 0.66], [0.18, 0.22, 0.28]),
    P_("фиалка", [0.98, 0.78, 1.00], [0.62, 0.32, 0.88], [0.20, 0.06, 0.40]),
    P_("кошка", [0.95, 1.00, 0.40], [0.72, 0.80, 0.12], [0.28, 0.36, 0.04], 1, 0.15),
    P_("демон", [1.00, 0.95, 0.55], [0.98, 0.25, 0.08], [0.40, 0.02, 0.02], 1, 0.55),
    P_("космос", [0.95, 0.65, 1.00], [0.25, 0.30, 0.95], [0.03, 0.03, 0.22], 0, 0.35, 1),
    P_("робот", [1.00, 0.25, 0.15], [0.55, 0.60, 0.66], [0.12, 0.14, 0.18], 0, 0.25, 0, 1),
    P_("дракон", [1.00, 0.95, 0.50], [1.00, 0.50, 0.05], [0.45, 0.05, 0.00], 1, 0.55, 0, 2),
    P_("радуга", [1, 1, 1], [1, 1, 1], [0.2, 0.2, 0.2], 0, 0.12, 0, 3),
  ];
  const SKIN = [
    {name: "светлая", skin: C3(0.90, 0.70, 0.60), brow: C3(0.30, 0.20, 0.14)},
    {name: "средняя", skin: C3(0.78, 0.55, 0.46), brow: C3(0.20, 0.13, 0.10)},
    {name: "оливковая", skin: C3(0.66, 0.48, 0.34), brow: C3(0.14, 0.10, 0.07)},
    {name: "тёмная", skin: C3(0.42, 0.28, 0.21), brow: C3(0.07, 0.05, 0.04)},
    {name: "бледная", skin: C3(0.92, 0.82, 0.80), brow: C3(0.55, 0.42, 0.30)},
    {name: "орк", skin: C3(0.42, 0.60, 0.36), brow: C3(0.10, 0.12, 0.06)},
  ];
  const E_ = (name, browIn, browOut, squint, wide, droop, dil, love, blush, gazeDown, pain = 0, fear = 0) =>
    ({name, browIn, browOut, squint, wide, droop, dil, love, blush, gazeDown, pain, fear});
  const EMO = [
    E_("обычный", 0, 0, 0, 0, 0, 0, 0, 0, 0),
    E_("злой", 0.12, -0.05, 0.50, 0, 0.22, -0.22, 0, 0, 0),
    E_("удивлён", -0.14, -0.12, 0, 1, 0, -0.25, 0, 0, 0),
    E_("грустный", -0.13, 0.08, 0.10, 0, 0.32, 0.10, 0, 0, 0.10),
    E_("подозрительный", 0.07, 0.05, 0.70, 0, 0.30, -0.10, 0, 0, 0),
    E_("влюблён", -0.06, -0.04, 0.15, 0.25, 0, 0.35, 1, 1, 0),
    E_("сонный", 0, 0.04, 0.10, 0, 0.58, 0.20, 0, 0, 0.06),
    E_("больно", 0.16, 0.10, 0.55, 0, 0.12, -0.30, 0, 0, 0.04, 1, 0),
    E_("страшно", -0.17, -0.07, 0, 1, 0, 0.45, 0, 0, 0, 0, 1),
  ];

  let TW = 0, TH = 0, SW = 0, SH = 0, FB = null, PA = 1, VMID = -0.17, TWO_EYES = 0;
  let S = 0, OX = 0, OY = 0, MIR = 1, VX0 = 0, VX1 = 0, VIGX = 1.55, UOFF = 0, SHAKEX = 0, SHAKEY = 0;
  let CLIP0 = 0, CLIP1 = 1 << 30;
  function default_state() {
    return {o: 1, yaw: 0, pitch: 0, pal: 0, lx: -0.45, ly: -0.58, lz: 0.68, spu: 0, spv: 0, ru: 0, rv: 0,
      dil: 1, squint: 0, wide: 0, droop: 0, browIn: 0, browOut: 0, sleep: 0, fatigue: 0, dizzy: 0, love: 0,
      blush: 0, flash: 0, pain: 0, burst: 0, fear: 0, sweat: 0, skin: 1, makeup: 0, t: 0};
  }
  function apply_emotion(s, e) {
    const E = EMO[e];
    s.browIn = E.browIn; s.browOut = E.browOut; s.squint = E.squint; s.wide = E.wide; s.droop = E.droop;
    s.dil = 1 + E.dil; s.love = E.love; s.blush = E.blush; s.pain = E.pain; s.burst = E.pain; s.fear = E.fear; s.sweat = E.fear;
  }
  function vnoise(x, y, z) {
      let xi = __i(floorf(x)), yi = __i(floorf(y)), zi = __i(floorf(z));
      let xf = x - xi, yf = y - yi, zf = z - zi;
      let u = xf * xf * (3 - 2 * xf), v = yf * yf * (3 - 2 * yf), w = zf * zf * (3 - 2 * zf);
      let c000 = hash3(xi, yi, zi), c100 = hash3(xi + 1, yi, zi);
      let c010 = hash3(xi, yi + 1, zi), c110 = hash3(xi + 1, yi + 1, zi);
      let c001 = hash3(xi, yi, zi + 1), c101 = hash3(xi + 1, yi, zi + 1);
      let c011 = hash3(xi, yi + 1, zi + 1), c111 = hash3(xi + 1, yi + 1, zi + 1);
      let x00 = mixf(c000, c100, u), x10 = mixf(c010, c110, u);
      let x01 = mixf(c001, c101, u), x11 = mixf(c011, c111, u);
      return mixf(mixf(x00, x10, v), mixf(x01, x11, v), w);
  }
  function fbm(x, y, z, oct) {
      let s = 0, a = 0.5, n = 0;
      for (let i = 0; i < oct; i++) {
          s += a * vnoise(x, y, z);
          n += a;
          x *= 2.03; y *= 2.03; z *= 2.03;
          a *= 0.5;
      }
      return s / n;
  }


  function hsv(h, s, v) {
      h = h - floorf(h);
      let r = sat(fabsf(h * 6 - 3) - 1), g = sat(2 - fabsf(h * 6 - 2)), b = sat(2 - fabsf(h * 6 - 4));
      return cmul(cmix(C3(1, 1, 1), C3(r, g, b), s), v);
  }
  function corner_y(u) { return 0.05 + (-0.045 - 0.05) * (u + 1) * 0.5; }

  function lids(u, s) {
      let k = 1 - u * u;
      if (k < 0) k = 0;
      let yc = corner_y(u);
      let Hu = 0.56 * (1 - 0.95 * s.pitch) * (1 - 0.28 * s.squint) * (1 + 0.14 * s.wide)
                 * (1 - 0.38 * s.droop);
      let up_open = yc - Hu * powf(k, 0.78) * (1 + 0.12 * u);
      let Hl = 0.30 * (1 - 0.5 * s.squint) * (1 + 0.8 * fmaxf(0, s.pitch)) * (1 + 0.1 * s.wide);
      let lo_open = yc + Hl * powf(k, 1.15) * (1 - 0.12 * u);
      let cl = yc + 0.21 * powf(k, 1.1);
      if (cl > lo_open) cl = lo_open;
      let o = s.o;
      return [cl + (up_open - cl) * o, cl + (lo_open - cl) * powf(sat(o), 0.3)];
  }

  function crease_y(u, s) {
      let k = fmaxf(0, 1 - u * u);
      return corner_y(u) - 0.56 * (1 - 0.4 * s.pitch) * (1 + 0.08 * s.wide) * powf(k, 0.78) * (1 + 0.12 * u)
             - 0.15 * powf(k, 0.55);
  }

  function brow_y(u, s) {
      let y = -0.86 + 0.16 * sq(u - 0.12);
      if (u > 0.55) y += 0.35 * sq(u - 0.55);
      let w = sat((u + 1.0) * 0.5);
      return y + mixf(s.browIn, s.browOut, w);
  }

  /* ───────────────────────────── буфер кадра и вид ───────────────────────────── */


  function world_to_sp(u, v) {
      return [MIR * u * S + OX - 0.5, (v - VMID) * S / PA + OY - 0.5];
  }

  function stamp(x, y, r, c, a) {
      let x0 = __i(floorf(x - r - 1)), x1 = __i(ceilf(x + r + 1));
      let y0 = __i(floorf(y - r / PA - 1)), y1 = __i(ceilf(y + r / PA + 1));
      if (y1 < CLIP0 || y0 >= CLIP1) return;
      if (x0 < VX0) x0 = VX0;
      if (y0 < CLIP0) y0 = CLIP0;
      if (y0 < 0) y0 = 0;
      if (x1 >= VX1) x1 = VX1 - 1;
      if (y1 >= CLIP1) y1 = CLIP1 - 1;
      if (y1 >= SH) y1 = SH - 1;
      for (let j = y0; j <= y1; j++)
          for (let i = x0; i <= x1; i++) {
              let d = sqrtf(sq(i - x) + sq((j - y) * PA));
              let cov = sat(r + 0.5 - d) * a;
              if (cov <= 0) continue;
              let p = 3 * (j * SW + i);
              FB[p + 0] += (c.r - FB[p + 0]) * cov;
              FB[p + 1] += (c.g - FB[p + 1]) * cov;
              FB[p + 2] += (c.b - FB[p + 2]) * cov;
          }
  }

  function stamp_drop(u, v, r, a) {
      let x, y;
      [x, y] = world_to_sp(u, v);
      let R = r * S;
      let x0 = __i(floorf(x - R - 2)), x1 = __i(ceilf(x + R + 2));
      let y0 = __i(floorf(y - R * 1.7 / PA - 2)), y1 = __i(ceilf(y + R / PA + 2));
      if (x0 < VX0) x0 = VX0;
      if (y0 < 0) y0 = 0;
      if (x1 >= VX1) x1 = VX1 - 1;
      if (y1 >= SH) y1 = SH - 1;
      for (let j = y0; j <= y1; j++)
          for (let i = x0; i <= x1; i++) {
              let dx = (i - x) / R, dy = (j - y) * PA / R;
              let dyy = dy < 0 ? dy / 1.6 : dy;
              let d = sqrtf(dx * dx + dyy * dyy);
              let cov = sat((1 - d) * R + 0.5) * a;
              if (cov <= 0) continue;
              let p = 3 * (j * SW + i);
              let edge = sstep(0.55, 1.0, d);
              let spec = expf(-(sq(dx + 0.35) + sq(dy + 0.35)) / 0.04);
              for (let k = 0; k < 3; k++) {
                  let base = FB[p + k];
                  let nv = base * (0.85 - 0.35 * edge) + 0.10 + 0.9 * spec + 0.12 * (dy > 0.3 ? dy : 0);
                  FB[p + k] += (nv - base) * cov;
              }
          }
  }

  function stroke(u0, v0, u1, v1, u2, v2, w0, w1, c, a) {
      let x0, y0, x1, y1, x2, y2;
      [x0, y0] = world_to_sp(u0, v0);
      [x1, y1] = world_to_sp(u1, v1);
      [x2, y2] = world_to_sp(u2, v2);
      {
          let rm = (fmaxf(w0, w1) * S + 2) / PA;
          let ymin = fminf(y0, fminf(y1, y2)) - rm, ymax = fmaxf(y0, fmaxf(y1, y2)) + rm;
          if (ymax < CLIP0 || ymin >= CLIP1) return;
      }
      let len = sqrtf(sq(x1 - x0) + sq(y1 - y0)) + sqrtf(sq(x2 - x1) + sq(y2 - y1));
      let n = __i((len / 0.45)) + 2;
      for (let i = 0; i <= n; i++) {
          let t = i / n, it = 1 - t;
          let x = it * it * x0 + 2 * it * t * x1 + t * t * x2;
          let y = it * it * y0 + 2 * it * t * y1 + t * t * y2;
          let r = mixf(w0, w1, t) * S;
          if (r < 0.35) r = 0.35;
          stamp(x, y, r, c, a * (1 - 0.35 * t));
      }
  }

  /* ───────────────────────────── волоски ───────────────────────────── */

  const NLASH = 74, NLOW = 34, NBROW = 700;
  const LASH = [], LOWL = [], BROWH = [];
  for (let i = 0; i < NLASH; i++) LASH.push({});
  for (let i = 0; i < NLOW; i++) LOWL.push({});
  for (let i = 0; i < NBROW; i++) BROWH.push({});

  function init_hair() {
      rng_state = 9001;
      for (let i = 0; i < NLASH; i++) {
          let q = (i + 0.2 + 0.6 * frand()) / NLASH;
          let u = -0.86 + 1.82 * powf(q, 0.9);
          let bell = expf(-sq((u - 0.35) / 0.55));
          LASH[i].u = u;
          LASH[i].len = (0.05 + 0.15 * bell) * (0.6 + 0.7 * frand()) * (0.55 + 0.45 * sat(u + 1.0));
          LASH[i].lean = 1.15 * u + 0.10 + 0.12 * sinf(i * 1.7) + 0.15 * (frand() - 0.5);
          LASH[i].curl = 0.6 + 0.6 * frand();
          LASH[i].w = 0.0075 + 0.004 * frand();
          LASH[i].ph = frand() * 6.28;
      }
      for (let i = 0; i < NLOW; i++) {
          let u = -0.62 + 1.55 * (i + frand()) / NLOW;
          LOWL[i].u = u;
          LOWL[i].len = (0.03 + 0.04 * frand()) * (0.6 + 0.6 * sat(u + 0.6));
          LOWL[i].lean = 0.7 * u + 0.2 * (frand() - 0.5);
          LOWL[i].curl = 0.3 * frand();
          LOWL[i].w = 0.004 + 0.002 * frand();
      }
      for (let i = 0; i < NBROW; i++) {
          let s = powf(frand(), 0.85);
          BROWH[i].s = s;
          BROWH[i].off = (frand() * 2 - 1);
          BROWH[i].ang = mixf(-1.35, -0.22, sstep(0.0, 0.65, s)) + 0.22 * (frand() - 0.5);
          BROWH[i].len = (0.045 + 0.05 * frand()) * (1.1 - 0.4 * s);
          BROWH[i].a = 0.45 + 0.45 * frand();
          BROWH[i].shade = 0.7 + 0.6 * frand();
      }
  }

  function draw_hair(s) {
      let browc = SKIN[s.skin].brow;
      for (let i = 0; i < NBROW; i++) {
          let h = BROWH[i];
          let u = -1.02 + 2.08 * h.s;
          let th = 0.028 + 0.055 * powf(1 - h.s, 0.8);
          let v = brow_y(u, s) + h.off * th;
          let slope = (brow_y(u + 0.02, s) - brow_y(u - 0.02, s)) / 0.04;
          let a = h.ang + 0.6 * atanf(slope) * (1 - h.s * 0.3);
          let du = cosf(a) * h.len, dv = sinf(a) * h.len;
          let c = cmul(browc, h.shade);
          stroke(u, v, u + du * 0.5, v + dv * 0.5 - 0.004, u + du, v + dv, 0.0055, 0.0025, c, h.a);
      }
      let f = sstep(0.12, 0.5, s.o) * 2 - 1;
      let sway = 0.02 * sinf(s.t * 1.3);
      for (let i = 0; i < NLASH; i++) {
          let l = LASH[i];
          let u = l.u, up, lo, up2, lo2;
          [up, lo] = lids(u, s);
          [up2, lo2] = lids(u + 0.01, s);
          let slope = (up2 - up) / 0.01;
          let nx = slope, ny = -1, nl = sqrtf(nx * nx + ny * ny);
          nx /= nl; ny /= nl;
          let a0 = atan2(ny, nx);
          let lean = l.lean + sway * sinf(l.ph + s.t * 0.7);
          let a1 = a0 + lean * 1.1, a2 = a0 + lean * 0.25 - 0.15 * lean * l.curl;
          let L = l.len * (0.55 + 0.45 * fabsf(f)) * (s.makeup ? 1.3 : 1.0);
          let p1u = u + cosf(a1) * L * 0.55, p1v = up + sinf(a1) * L * 0.55;
          let p2u = p1u + cosf(a2) * L * 0.5 * l.curl + cosf(a1) * L * 0.2;
          let p2v = p1v + sinf(a2) * L * 0.55;
          p1v = up + (p1v - up) * f;
          p2v = up + (p2v - up) * f;
          stroke(u, up - 0.004, p1u, p1v, p2u, p2v, l.w * (s.makeup ? 1.3 : 1.0), 0.0018, s.makeup ? C3(0.02, 0.015, 0.02) : C3(0.06, 0.045, 0.045), 0.95);
      }
      if (s.o > 0.25)
          for (let i = 0; i < NLOW; i++) {
              let l = LOWL[i];
              let u = l.u, up, lo, up2, lo2;
              [up, lo] = lids(u, s);
              [up2, lo2] = lids(u + 0.01, s);
              let slope = (lo2 - lo) / 0.01;
              let nx = -slope, ny = 1, nl = sqrtf(nx * nx + ny * ny);
              nx /= nl; ny /= nl;
              let a0 = atan2(ny, nx) - l.lean;
              let L = l.len;
              let r0 = lo + 0.018;
              stroke(u, r0, u + cosf(a0) * L * 0.5, r0 + sinf(a0) * L * 0.5,
                     u + cosf(a0 - l.curl) * L, r0 + sinf(a0 - l.curl) * L,
                     l.w, 0.0015, C3(0.22, 0.16, 0.15), 0.7);
          }
  }

  /* ───────────────────────────── слёзы ───────────────────────────── */

  const NTEAR = 6;
  const TEARS = [];
  for (let i = 0; i < NTEAR; i++) TEARS.push({on: 0});

  function draw_tears(eye) {
      for (let i = 0; i < NTEAR; i++) {
          let t = TEARS[i];
          if (!t.on || t.eye != eye) continue;
          let grow = sat(t.age / 0.9);
          let r = 0.018 + 0.022 * grow;
          if (t.v > t.v0 + 0.02) {
              let n = __i(((t.v - t.v0) / 0.01));
              for (let k = 0; k < n; k++) {
                  let vv = t.v0 + (t.v - t.v0) * k / n;
                  let x, y;
                  [x, y] = world_to_sp(t.u, vv);
                  stamp(x, y, fmaxf(0.4, 0.008 * S), C3(1, 0.97, 0.97), 0.05);
              }
          }
          stamp_drop(t.u, t.v, r, 0.9);
      }
  }

  /* ───────────────────────────── шейдинг ───────────────────────────── */

  function spot_light(u, v, s) {
      if (s.flash <= 0.001) return 1;
      let sp = expf(-(sq(u - s.spu) + sq(v - s.spv)) / 0.55);
      return mixf(1, 0.22 + 1.15 * sp, s.flash);
  }

  function shade_skin(u, v, up, lo, s) {
      let ax = fabsf(u);
      let base = SKIN[s.skin].skin;
      let pores = 0.06 * (vnoise(u * 70, v * 70, 1.7) - 0.5) + 0.08 * (vnoise(u * 12, v * 12, 4.1) - 0.5);
      let light = 1.0 + (TWO_EYES ? 0.08 : 0.13) * ((u + MIR * UOFF) * s.lx + v * s.ly) / 0.75;
      let cy = crease_y(u, s);
      let inside_x = ax < 1 ? 1.0 : 0.0;

      let de = sqrtf(sq(u / 1.12) + sq((v + 0.06) / 0.62));
      light *= 0.72 + 0.28 * sstep(0.85, 1.35, de);

      if (inside_x > 0 && v < up && v > cy - 0.02) {
          let t = sat((up - v) / fmaxf(up - cy, 0.02));
          let lw = sstep(1.0, 0.75, ax);
          light *= 1 + lw * (-0.18 + 0.34 * sinf(3.14159 * sqrtf(t)) * (1 - 0.3 * ax));
      }
      light *= 1 - 0.45 * expf(-sq((v - cy) / 0.028)) * sat(1 - ax * 1.1);
      let by = brow_y(u, s);
      light *= 1 + 0.12 * expf(-sq((v - (by + cy) * 0.5) / 0.12));
      light *= 1 - 0.25 * expf(-sq((v - by) / 0.07)) * sat(1.1 - ax);
      {
          let lw = sstep(1.05, 0.7, ax);
          let lov = inside_x > 0 ? lo : corner_y(u);
          if (v > lov) {
              let t = (v - lov) / 0.14;
              light *= 1 + lw * (0.16 * sinf(3.14159 * sat(t)) - 0.10 * sstep(0.0, 0.15, v - lov) * sstep(0.45, 0.2, v - lov));
              light *= 1 - 0.10 * lw * expf(-sq((v - lov - 0.24) / 0.07));
          }
      }
      if (u > 0.95) {
          let wx = u - 1.06, wy = v;
          let ang = atan2(wy, wx), rr = sqrtf(wx * wx + wy * wy);
          let lines = sstep(0.75, 1.0, sinf(ang * 9 + rr * 5));
          let fan = sstep(1.0, 0.3, fabsf(ang));
          light *= 1 - lines * fan * 0.12 * expf(-sq((rr - 0.08) / 0.12)) * sat(s.squint * 1.3) * sstep(1.0, 1.12, u);
      }
      if (TWO_EYES) {
          let su = MIR * u + UOFF; /* переносица посередине */
          light *= 1 + 0.10 * expf(-sq(su / 0.10)) * sstep(-0.9, -0.2, v) - 0.10 * expf(-sq(su / 0.45));
      }

      light *= spot_light(u, v, s);
      let c = cmul(base, light * (1 + pores));
      let sh = sat(1 - light);
      c = cadd(c, C3(0.07 * sh * light * 2, 0.0, -0.02 * sh));

      let rim = expf(-sq((v - lo) / 0.07)) * sat(1.1 - ax) * (v > lo);
      c = cmix(c, cmulc(base, C3(1.05, 0.62, 0.62)), rim * 0.35);

      if (s.makeup > 0) {
          let mk = s.makeup;
          let k = fmaxf(0, 1 - u * u);
          let amt = 0;
          let mc;
          if (inside_x > 0 && v < up) {
              let span = fmaxf(up - cy + 0.20, 0.08);
              let tl = sat((up - v) / span);
              amt = powf(1 - tl, 0.45) * sat(k * 2.0) * (0.75 + 0.45 * sstep(-0.4, 0.9, u));
          }
          if (u > 0.7) {
              let ex = expf(-(sq((u - 1.04) / 0.17) + sq((v + 0.13) / 0.11)));
              amt = fmaxf(amt, ex * 0.75);
          }
          let strength = 0.75;
          switch (mk) {
              case 1: mc = C3(0.13, 0.11, 0.14); strength = 0.85; break;
              case 2: mc = cmix(C3(0.98, 0.78, 0.32), C3(0.62, 0.33, 0.10), sat((u + 0.3) * 0.8)); strength = 0.9; break;
              case 3: mc = cmix(C3(1.0, 0.15, 0.6), C3(0.1, 0.85, 1.0), sat((u + 0.6) * 0.7)); strength = 0.92; break;
              case 4: mc = cmix(C3(0.03, 0.02, 0.04), C3(0.38, 0.02, 0.09), sstep(0.35, 0.9, 1 - amt)); strength = 0.92; break;
              default: mc = cmix(C3(0.82, 0.62, 0.98), C3(1.0, 0.70, 0.80), sat((u + 0.5) * 0.8)); strength = 0.75; break;
          }
          c = cmix(c, cmul(mc, mixf(1.0, light, 0.5) * 1.1), sat(amt * strength));
          if (mk == 2 || mk == 3 || mk == 5) {
              let gi = __i(floorf(u * 110)), gj = __i(floorf(v * 110));
              let hh = hash3(gi, gj, 77);
              if (hh > 0.9 && amt > 0.2) {
                  let tw = powf(0.5 + 0.5 * sinf(s.t * 5 + hh * 60), 6);
                  c = cadd(c, cmul(C3(1, 0.95, 0.85), tw * amt * 0.9));
              }
          }
          if (mk <= 4) {
              let liner = 0;
              if (inside_x > 0) {
                  let th = 0.022 + 0.03 * sstep(0.1, 0.95, u);
                  let dm = up - v;
                  liner = sstep(th, th * 0.6, dm) * sstep(-0.004, 0.002, dm) * sat(k * 6 + (u > 0 ? 1.0 : 0.0));
              }
              let ax0 = 0.97, ay0 = corner_y(0.97) - 0.02, ax1 = 1.25, ay1 = -0.21;
              let px = u - ax0, py = v - ay0, bx = ax1 - ax0, byy = ay1 - ay0;
              let hh = sat((px * bx + py * byy) / (bx * bx + byy * byy));
              let dd = sqrtf(sq(px - bx * hh) + sq(py - byy * hh));
              let wt = mixf(0.032, 0.003, hh);
              liner = fmaxf(liner, sstep(wt, wt * 0.5, dd) * sstep(0.88, 0.97, u));
              if (mk == 4 && inside_x > 0 && v > lo) liner = fmaxf(liner, sstep(0.022, 0.01, v - lo) * sat(k * 4));
              c = cmix(c, C3(0.02, 0.015, 0.02), liner * 0.95);
          }
      }
      if (s.pain > 0.01) {
          let rr = expf(-sq((de - 0.95) / 0.22));
          c = cmix(c, cmulc(c, C3(1.25, 0.70, 0.70)), rr * s.pain * 0.55);
      }
      if (s.fear > 0.01) {
          let g = (c.r + c.g + c.b) / 3;
          c = cmix(c, C3(g * 0.95, g * 1.0, g * 1.06), s.fear * 0.35);
          let sheen = powf(sat(vnoise(u * 18, v * 18, 3.3) * 1.4 - 0.5), 3) * sstep(0.9, 1.3, de);
          c = cadd(c, cmul(C3(1, 1, 1), sheen * s.fear * 0.12));
      }
      if (s.blush > 0.01) {
          let bl = expf(-(sq((u - 0.25) / 0.6) + sq((v - 0.52) / 0.16)));
          c = cmix(c, C3(0.95, 0.42, 0.48), bl * s.blush * 0.45);
      }
      if (inside_x > 0) {
          let k = 1 - u * u;
          let dm = up - v;
          if (dm > -0.002 && dm < 0.05) {
              let m = sstep(0.045, 0.005, dm) * sstep(-0.003, 0.004, dm) * sat(k * 3);
              c = cmix(c, C3(0.10, 0.06, 0.06), m * 0.9);
          }
          let dl = v - lo;
          if (dl > -0.002 && dl < 0.03) {
              let m = sstep(0.028, 0.006, dl) * sat(k * 4);
              c = cmix(c, cmulc(base, C3(1.1, 0.65, 0.65)), m * 0.8);
              c = cadd(c, cmul(C3(1, 1, 1), 0.10 * m * expf(-sq((dl - 0.012) / 0.004))));
          }
      }
      let r = sqrtf(sq((MIR * u + UOFF) / VIGX) + sq((v + 0.12) / 1.05));
      c = cmul(c, 1 - 0.94 * sstep(0.62, 1.12, r));
      return c;
  }

  function shade_eye(u, v, up, lo, s) {
      let P = PAL[s.pal];
      let Rb = 1.08;
      let x = u / Rb, y = (v - 0.04) / Rb;
      let zz = 1 - x * x - y * y;
      let z = zz > 0 ? sqrtf(zz) : 0;
      let nx = x, ny = y, nz = z;

      let cyaw = cosf(s.yaw), syaw = sinf(s.yaw), cp = cosf(s.pitch), sp = sinf(s.pitch);
      let gx = syaw * cp, gy = sp, gz = cyaw * cp;
      let cth = nx * gx + ny * gy + nz * gz;
      let th = acosf(clampf(cth, -1, 1));
      let thI = 0.37;
      let t = th / thI;

      let diff = fmaxf(0, nx * s.lx + ny * s.ly + nz * s.lz);
      let sc = C3(0.94, 0.91, 0.88);
      let per = sstep(0.5, 1.0, fabsf(u));
      sc = cmix(sc, C3(0.93, 0.70, 0.68), sat(per * (0.55 + 0.5 * s.fatigue)));
      let vn = vnoise(nx * 6 + 3, ny * 6, nz * 6);
      let vn2 = vnoise(nx * 14, ny * 14 + 7, nz * 14);
      let ridge = 1 - fabsf(vn * 2 - 1), ridge2 = 1 - fabsf(vn2 * 2 - 1);
      let vmask = sstep(1.25, 2.3, t) * (0.35 + 0.65 * per);
      let vw = 0.035 + 0.03 * s.fatigue;
      let vein = (sstep(0.99 - vw, 0.99, ridge) * 0.8 + sstep(0.995 - vw * 0.8, 0.995, ridge2) * 0.5) * vmask;
      sc = cmix(sc, C3(0.80, 0.28, 0.28), sat(vein) * (0.38 + 0.4 * s.fatigue));
      if (s.pain > 0.01) {
          let P = s.pain;
          let beat = 0.85 + 0.15 * powf(0.5 + 0.5 * sinf(s.t * 7.5), 6);
          /* общее покраснение белка, сильнее к краям */
          sc = cmix(sc, C3(0.92, 0.55, 0.52), P * (0.25 + 0.45 * per) * beat);
          /* ветвящиеся капилляры: растут от краёв к радужке по мере боли */
          let wx = vnoise(nx * 3 + 11, ny * 3, nz * 3) - 0.5, wy = vnoise(nx * 3, ny * 3 + 17, nz * 3) - 0.5;
          let qx = nx + 0.35 * wx, qy = ny + 0.35 * wy, qz = nz;
          let n1 = vnoise(qx * 5 + 1, qy * 5, qz * 5), n2 = vnoise(qx * 11, qy * 11 + 3, qz * 11);
          let n3 = vnoise(qx * 23 + 9, qy * 23, qz * 23);
          let r1 = 1 - fabsf(n1 * 2 - 1), r2 = 1 - fabsf(n2 * 2 - 1), r3 = 1 - fabsf(n3 * 2 - 1);
          let reach = mixf(2.6, 1.12, P);               /* до куда дотянулись сосуды */
          let grow = sstep(reach, reach + 0.35, t + 0.25 * (vnoise(nx * 9, ny * 9, 5.5) - 0.5));
          let thick = 0.03 + 0.05 * P;
          let cap = sstep(1 - thick, 1, r1) * 1.0 + sstep(1 - thick * 0.8, 1, r2) * 0.8 * sat(r1 * 1.6 - 0.5)
                    + sstep(1 - thick * 0.6, 1, r3) * 0.55 * sat(r2 * 1.5 - 0.6);
          cap *= grow * sstep(1.04, 1.2, t);
          let vc = cmix(C3(0.78, 0.12, 0.12), C3(0.55, 0.04, 0.06), sat(r1 * r1));
          sc = cmix(sc, vc, sat(cap * (0.55 + 0.45 * P) * beat));
          /* лопнувший сосуд — кровоизлияние пятном */
          if (s.burst > 0.01) {
              let bx = nx + 0.62, by = ny - 0.16, bz = nz - 0.72;
              let bd = sqrtf(bx * bx + by * by * 1.6 + bz * bz) + 0.12 * (vnoise(nx * 7, ny * 7, nz * 7 + 2) - 0.5);
              let blob = sstep(0.30 * s.burst, 0.30 * s.burst - 0.10, bd);
              let inner = 0.6 + 0.4 * vnoise(nx * 20, ny * 20, 8.0);
              sc = cmix(sc, cmul(C3(0.72, 0.06, 0.07), inner), blob * 0.92);
          }
      }
      sc = cmul(sc, 0.66 + 0.34 * diff);
      sc = cmul(sc, 1 - 0.18 * expf(-sq((t - 1.06) / 0.09)));

      let c = sc;
      let pupil = 0;
      if (t < 1.03) {
          let e1x = gz, e1y = 0, e1z = -gx;
          let l1 = sqrtf(e1x * e1x + e1z * e1z) + 1e-6;
          e1x /= l1; e1z /= l1;
          let e2x = gy * e1z - gz * e1y, e2y = gz * e1x - gx * e1z, e2z = gx * e1y - gy * e1x;
          let a1 = nx * e1x + ny * e1y + nz * e1z;
          let a2 = nx * e2x + ny * e2y + nz * e2z;
          let phi = atan2(a2, a1);
          let c1 = cosf(phi), s1 = sinf(phi);

          let rc = 0.43 + 0.07 * (vnoise(c1 * 3 + 5, s1 * 3, 2.0) - 0.5) * 2;
          let tp = 0.30 * s.dil;
          let fib = fbm(c1 * 6, s1 * 6, t * 1.4, 4);
          let streak = vnoise(c1 * 34, s1 * 34, t * 0.9);
          let b = 0.62 + 0.75 * (fib - 0.5) + 0.45 * (streak - 0.5);
          let base = t < rc ? cmix(P.inner, P.mid, sstep(tp, rc + 0.05, t))
                            : cmix(P.mid, P.outer, sstep(rc, 1.0, t));
          let coll = expf(-sq((t - rc) / 0.05));
          base = cmix(base, P.inner, coll * 0.45);
          b += coll * 0.3;
          let cr = vnoise(c1 * 5 + 11, s1 * 5, t * 5);
          if (t > rc && t < 0.86) b *= 1 - 0.5 * sstep(0.62, 0.74, cr);
          if (t > rc) b *= 1 - 0.14 * sstep(0.6, 1.0, sinf(t * 30 + 3 * fib));
          if (!P.stars) {
              let fr = vnoise(c1 * 9 + 31, s1 * 9, t * 9);
              let frk = sstep(0.80, 0.86, fr) * sstep(0.2, 0.5, t) * sstep(0.95, 0.8, t);
              base = cmix(base, C3(0.45, 0.24, 0.08), frk * 0.6);
          }
          b *= 1 - 0.78 * sstep(0.78, 1.0, t);
          let phiL = atan2(-s.ly, -s.lx);
          let caus = fmaxf(0, cosf(phi - phiL)) * sstep(0.3, 0.95, t);
          b *= 0.8 + 0.5 * caus;
          let spiral = 0.5 + 0.5 * sinf(3 * phi + 26 * t - s.t * 9);
          if (s.dizzy > 0.01) b *= mixf(1, 0.35 + 1.0 * spiral, s.dizzy);
          let ic = cmul(base, clampf(b, 0.05, 1.6));
          if (P.type == 3) {
              let hc = hsv(phi / 6.28318 + t * 0.25 + s.t * 0.08, 0.8, 1.0);
              ic = cmul(cmix(C3(1, 1, 1), hc, sstep(0.1, 0.5, t)), clampf(b, 0.05, 1.6));
          } else if (P.type == 2) {
              let fl = fbm(c1 * 3 + 7, s1 * 3, t * 2.5 - s.t * 1.2, 3);
              let heat = sat(fl * 1.5 - 0.25 + (1 - t) * 0.5);
              ic = cmul(cmix(P.outer, cmix(P.mid, P.inner, sstep(0.55, 0.9, heat)), sstep(0.1, 0.6, heat)),
                        (0.7 + 0.6 * heat) * (0.9 + 0.1 * sinf(s.t * 7)));
              ic = cmul(ic, 1 - 0.6 * sstep(0.85, 1.0, t));
          } else if (P.type == 1) {
              let ring = 0.55 + 0.45 * sstep(0.35, 0.65, fabsf(fmodf(t * 7, 1.0) - 0.5) * 2);
              let tick = sstep(0.8, 1.0, cosf(phi * 60)) * sstep(0.76, 0.82, t) * sstep(0.97, 0.9, t);
              let metal = 0.55 + 0.45 * fmaxf(0, cosf(phi - 2.2));
              ic = cmul(P.mid, ring * metal);
              ic = cadd(ic, cmul(C3(1, 0.3, 0.2), tick * 0.8 * (0.7 + 0.3 * sinf(s.t * 3))));
              ic = cmul(ic, 1 - 0.6 * sstep(0.9, 1.0, t));
          }
          if (s.dizzy > 0.01)
              ic = cmix(ic, cmix(C3(0.9, 0.2, 0.9), C3(0.2, 0.9, 0.9), spiral), s.dizzy * 0.35);

          if (P.stars) {
              let st = hash3(__i((c1 * 40 + 100)), __i((s1 * 40 + 100)), __i((t * 18)));
              let tw = 0.5 + 0.5 * sinf(s.t * 3 + st * 40);
              if (st > 0.965 && t > tp + 0.05) ic = cadd(ic, cmul(C3(1, 0.95, 1), 0.9 * tw));
          }

          let pa = t * c1, pb = t * s1;
          let pd;
          if (s.love > 0.5) {
              let hx = pa / (tp * 1.15), hy = -pb / (tp * 1.15) + 0.25;
              let fh = powf(hx * hx + hy * hy - 1, 3) - hx * hx * hy * hy * hy;
              pupil = sstep(0.03, -0.03, fh);
              pd = fh < 0 ? tp * 0.9 : tp * 1.05;
              ic = cmix(ic, C3(0.95, 0.35, 0.45), s.love * 0.35 * sstep(0.2, 0.8, t));
          } else if (P.type == 1) {
              let rot = s.dil * 2.5;
              let seg = 6.28318 / 8;
              let a = fmodf(phi - rot + 62.8318, seg) - seg * 0.5;
              let rpoly = tp * 1.08 * cosf(seg * 0.5) / cosf(a);
              pd = t * tp / rpoly;
              pupil = sstep(tp + 0.01, tp - 0.01, pd);
              let blade = sstep(0.07, 0.0, fabsf(sinf(4 * (phi - rot) + (t - tp) * 9))) * sstep(tp, tp + 0.02, t) * sstep(0.62, 0.5, t);
              ic = cmul(ic, 1 - 0.6 * blade);
          } else if (P.slit) {
              let wx = 0.10 + 0.40 * sat(s.dil - 0.6);
              pd = sqrtf(sq(pa / wx) + sq(pb / 1.0)) / (0.92 / 0.30);
              pupil = sstep(tp + 0.012, tp - 0.012, pd);
          } else {
              pd = t * (1 - 0.06 * (vnoise(c1 * 7, s1 * 7, 9) - 0.5));
              pupil = sstep(tp + 0.012, tp - 0.012, pd);
          }
          let ruff = sstep(tp + 0.09, tp, pd);
          ic = cmul(ic, 1 - 0.55 * ruff);
          let pc = C3(0.012, 0.010, 0.016);
          if (s.love > 0.5) pc = C3(0.55, 0.04, 0.10);
          else if (P.type == 1) pc = cadd(C3(0.02, 0.02, 0.03), cmul(C3(1, 0.12, 0.06), 0.95 * expf(-sq(pd / (tp * 0.4))) * (0.75 + 0.25 * sinf(s.t * 4))));
          else if (P.glow > 0.3) pc = cmul(P.outer, 0.25);
          ic = cmix(ic, pc, pupil);

          let alpha = sstep(1.03, 0.97, t);
          c = cmix(sc, ic, alpha);
          if (P.glow > 0) c = cadd(c, cmul(P.mid, P.glow * 0.25 * alpha * (1 - pupil)));
      }

      let cu = u + 0.93, cv = v - corner_y(-0.93) - 0.015;
      let car = expf(-(sq(cu / 0.07) + sq(cv / 0.05)));
      c = cmix(c, C3(0.85, 0.45, 0.45), car * 0.85);

      let shadow = (0.30 + 0.70 * sstep(0.0, 0.19, v - up)) * (0.55 + 0.45 * sstep(0.0, 0.06, lo - v));
      shadow *= 1 - 0.45 * powf(fabsf(u), 4);
      let glowkeep = PAL[s.pal].glow;
      let spl = spot_light(u, v, s);
      c = cmul(c, mixf(shadow, 1.0, glowkeep * 0.5) * mixf(spl, 1.0, glowkeep * 0.6));

      let wl = expf(-sq((lo - v - 0.012) / 0.008)) * sat((1 - u * u) * 3);
      c = cadd(c, cmul(C3(1, 0.85, 0.82), wl * 0.35));

      let icx = sinf(s.yaw) * cosf(s.pitch) * Rb, icy = sinf(s.pitch) * Rb + 0.04;
      let hcx = icx * 0.72 + s.lx * 0.24, hcy = icy * 0.72 + s.ly * 0.22;
      let du = u - hcx, dv = v - hcy;
      let ws = 1.0;
      let qx = fabsf(du) - 0.058 * ws, qy = fabsf(dv) - 0.046 * ws;
      let d = sqrtf(sq(fmaxf(qx, 0)) + sq(fmaxf(qy, 0))) + fminf(fmaxf(qx, qy), 0) - 0.012;
      let win = sstep(0.008, -0.006, d);
      if (fabsf(du) < 0.0065 || fabsf(dv) < 0.0065) win *= 0.25;
      let disc = sstep(0.05, 0.03, sqrtf(du * du + dv * dv)) + 0.4 * expf(-(du * du + dv * dv) / 0.012);
      win = mixf(win, disc, s.flash);
      let tw = 0.92 + 0.08 * sinf(s.t * 2.3);
      let dot = expf(-(sq(u - icx + s.lx * 0.27) + sq(v - icy + s.ly * 0.19)) / sq(0.022));
      let curs = expf(-(sq(u - icx - s.ru * 0.17) + sq(v - icy - s.rv * 0.17)) / sq(0.011));
      let hx = s.lx, hy = s.ly, hz = s.lz + 1;
      let hl = sqrtf(hx * hx + hy * hy + hz * hz);
      let sheen = powf(fmaxf(0, (nx * hx + ny * hy + nz * hz) / hl), 70) * 0.35;
      let corn = sstep(1.25, 0.9, t);
      let env = corn * 0.07 * sstep(0.3, -0.6, ny);
      let love_sp = 0;
      if (s.love > 0.5) {
          let sx = u - icx + 0.14, sy = v - icy + 0.02;
          love_sp = expf(-(sx * sx + sy * sy) / sq(0.02)) * (0.6 + 0.4 * sinf(s.t * 5));
      }
      let spec = (win * 0.95 * tw + dot * 0.9 + curs * 0.55 * corn + sheen + env + love_sp) * (0.45 + 0.55 * shadow);
      c = cadd(c, C3(spec, spec, spec * 1.02));
      return c;
  }

  function render_rows(s, j0, j1) {
      for (let j = j0; j < j1; j++) {
          let v = (j + 0.5 - OY) * PA / S + VMID;
          for (let i = VX0; i < VX1; i++) {
              let u = MIR * (i + 0.5 - OX) / S;
              let c;
              let up = 0, lo = -1;
              if (fabsf(u) < 1) [up, lo] = lids(u, s);
              if (fabsf(u) < 1 && v > up && v < lo)
                  c = shade_eye(u, v, up, lo, s);
              else
                  c = shade_skin(u, v, up, lo, s);
              let p = 3 * (j * SW + i);
              FB[p + 0] = c.r; FB[p + 1] = c.g; FB[p + 2] = c.b;
          }
      }
  }

  function set_view(eye) {
      OY = SH * 0.5 + SHAKEY * SH;
      if (!TWO_EYES) {
          S = fminf(SW / 2.25, SH * PA / 1.62);
          OX = SW * 0.5;
          UOFF = 0;
          MIR = 1;
          VX0 = 0; VX1 = SW;
          VIGX = 1.55;
      } else {
          S = fminf((SW * 0.5) / 2.3, SH * PA / 1.62);
          VIGX = 4.9;
          if (eye == 0) { OX = SW * 0.25; MIR = -1; VX0 = 0; VX1 = SW / 2; }
          else          { OX = SW * 0.75; MIR = 1;  VX0 = SW / 2; VX1 = SW; }
      }
      OX += SHAKEX * SW;
      UOFF = (OX - SW * 0.5) / S;
  }

  function draw_sweat(s, e) {
    if (s.sweat < 0.05) return;
    for (let i = 0; i < 3; i++) {
      const per = 5.0 + 2.0 * hash3(i, e, 11);
      const ph = (s.t / per + hash3(i, e, 5)) % 1;
      const u = 0.55 + 0.5 * hash3(i, e, 7) + 0.02 * Math.sin(ph * 9);
      const v = -0.80 + 0.70 * ph * ph;
      const a = s.sweat * sstep(0, 0.08, ph) * sstep(1, 0.8, ph) * 0.85;
      stamp_drop(u, v, 0.038 + 0.012 * hash3(i, e, 3), a);
    }
  }
  function setup_px(w, h) {
    SW = w; SH = h; PA = 1; TW = 1; TH = 1;
    FB = new Float32Array(3 * SW * SH);
  }
  const NB_BANDS = 1;
  function render_eyes(eyes) {
    const n = TWO_EYES ? 2 : 1;
    for (let e = 0; e < n; e++) {
      set_view(e);
      render_rows(eyes[e], 0, SH);
      draw_hair(eyes[e]);
      draw_tears(e);
      draw_sweat(eyes[e], e);
    }
  }
  init_hair();
  function spawn_tear(eye, s) {
    for (let i = 0; i < NTEAR; i++) if (!TEARS[i].on) {
      const t = TEARS[i];
      t.on = 1; t.eye = eye; t.u = -0.78 + 0.5 * Math.random();
      const [up, lo] = lids(t.u, s);
      t.v0 = t.v = lo + 0.012; t.vel = 0; t.age = 0; t.wob = Math.random() * 6.28;
      return;
    }
  }
  function update_tears(dt) {
    for (let i = 0; i < NTEAR; i++) {
      const t = TEARS[i];
      if (!t.on) continue;
      t.age += dt;
      if (t.age > 0.9) { t.vel = Math.min(t.vel + dt * 0.9, 0.55); t.v += t.vel * dt; t.u += 0.02 * Math.sin(t.age * 3 + t.wob) * dt; }
      if (t.v > 2.0) t.on = 0;
    }
  }
  /* RGB-кадр 0..255 */
  function to_rgba(out) {
    const n = SW * SH;
    for (let k = 0, q = 0; k < n; k++, q += 3) {
      out[k * 4] = FB[q] * 255; out[k * 4 + 1] = FB[q + 1] * 255; out[k * 4 + 2] = FB[q + 2] * 255; out[k * 4 + 3] = 255;
    }
  }
  return {
    setup_px, render_eyes, default_state, apply_emotion, spawn_tear, update_tears, to_rgba, lids,
    EMO, PAL, SKIN,
    setTwo: v => { TWO_EYES = v ? 1 : 0; },
    getTwo: () => TWO_EYES,
    fb: () => FB, size: () => [SW, SH],
  };

}


const IRIS_NAMES = ["изумруд", "лёд", "янтарь", "орех", "серый", "фиалка", "кошка", "демон", "космос", "робот", "дракон", "радуга"];
const SKIN_NAMES = ["светлая", "средняя", "оливковая", "тёмная", "бледная", "орк"];
const EMO_NAMES = ["обычный", "злой", "удивлён", "грустный", "подозрительный", "влюблён", "сонный", "больно", "страшно"];

function parseParams(str) {
  const p = {iris: -1, skin: -1, two: -1, emo: -1, awake: 0};
  const words = (str || "").toLowerCase().replace(/ё/g, "е").split(/[\s,;]+/).filter(Boolean);
  const norm = s => s.replace(/ё/g, "е");
  for (const w of words) {
    let i = IRIS_NAMES.findIndex(n => norm(n) === w); if (i >= 0) { p.iris = i; continue; }
    i = SKIN_NAMES.findIndex(n => norm(n) === w); if (i >= 0) { p.skin = i; continue; }
    i = EMO_NAMES.findIndex(n => norm(n).startsWith(w.slice(0, 5))); if (i >= 0) { p.emo = i; continue; }
    if (w === "два" || w === "2") p.two = 1;
    if (w === "один" || w === "1") p.two = 0;
    if (w === "бодрый" || w === "неспит") p.awake = 1;
  }
  return p;
}

function widgetState(api, family, params) {
  const now = new Date();
  const hour = now.getHours() + now.getMinutes() / 60;
  const night = !params.awake && (hour >= 23.5 || hour < 7);
  const R = Math.random;
  const two = params.two === 1 ? 1 : 0;
  api.setTwo(two);

  const s = api.default_state();
  let emo = params.emo;
  if (emo < 0) {
    const r = R();
    emo = r < 0.40 ? 0 : r < 0.50 ? 2 : r < 0.58 ? 5 : r < 0.66 ? 4 : r < 0.73 ? 1 : r < 0.80 ? 3 : r < 0.87 ? 6 : r < 0.94 ? 8 : 7;
  }
  api.apply_emotion(s, emo);
  s.pal = params.iris >= 0 ? params.iris : Math.floor(R() * 6);
  s.skin = params.skin >= 0 ? params.skin : 1;
  s.t = R() * 100;
  const look = R();
  if (look < 0.3) { s.yaw = 0; s.pitch = 0.02; }
  else { s.yaw = (R() * 2 - 1) * 0.5; s.pitch = (R() * 2 - 1) * 0.22; }
  if (emo === 3 || emo === 6) s.pitch += 0.1;
  s.dil = Math.max(0.55, Math.min(1.6, s.dil + (R() - 0.5) * 0.25));
  s.o = 1;
  if (emo === 6) s.o = 0.55;
  if (R() < 0.08) s.o = 0.15 + R() * 0.2;
  if (night) {
    s.o = 0; s.sleep = 1; s.squint = 0.15; s.droop = 0.3; s.fear = 0; s.pain = 0; s.burst = 0; s.sweat = 0;
  }
  if (emo === 7 || emo === 3) {
    api.spawn_tear(two ? (R() < 0.5 ? 1 : 0) : 0, s);
    api.update_tears(1.2 + R() * 1.5);
  }
  const s2 = Object.assign({}, s, {pal: s.pal});
  s2.t = s.t + 0.3;
  return {eyes: [s, s2], emo, night};
}

function encodeBMP(fb, W, H) {
  const rowSize = Math.ceil(W * 3 / 4) * 4;
  const size = 54 + rowSize * H;
  const b = new Uint8Array(size);
  const w32 = (o, v) => { b[o] = v & 255; b[o + 1] = (v >> 8) & 255; b[o + 2] = (v >> 16) & 255; b[o + 3] = (v >>> 24) & 255; };
  b[0] = 66; b[1] = 77; w32(2, size); w32(10, 54); w32(14, 40); w32(18, W); w32(22, H);
  b[26] = 1; b[28] = 24; w32(34, rowSize * H); w32(38, 2835); w32(42, 2835);
  for (let y = 0; y < H; y++) {
    const src = (H - 1 - y) * W * 3;
    let o = 54 + y * rowSize;
    for (let x = 0; x < W; x++) {
      const q = src + x * 3;
      const r = fb[q], g = fb[q + 1], bl = fb[q + 2];
      b[o++] = bl <= 0 ? 0 : bl >= 1 ? 255 : (bl * 255 + 0.5) | 0;
      b[o++] = g <= 0 ? 0 : g >= 1 ? 255 : (g * 255 + 0.5) | 0;
      b[o++] = r <= 0 ? 0 : r >= 1 ? 255 : (r * 255 + 0.5) | 0;
    }
  }
  return b;
}
function base64(bytes) {
  const T = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
  const out = [];
  let chunk = "";
  const n = bytes.length;
  for (let i = 0; i < n; i += 3) {
    const a = bytes[i], b2 = i + 1 < n ? bytes[i + 1] : 0, c = i + 2 < n ? bytes[i + 2] : 0;
    const v = (a << 16) | (b2 << 8) | c;
    chunk += T[v >> 18] + T[(v >> 12) & 63] + (i + 1 < n ? T[(v >> 6) & 63] : "=") + (i + 2 < n ? T[v & 63] : "=");
    if (chunk.length > 8192) { out.push(chunk); chunk = ""; }
  }
  out.push(chunk);
  return out.join("");
}

const CRC_T = (() => { const t = new Int32Array(256); for (let n = 0; n < 256; n++) { let c = n; for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1; t[n] = c; } return t; })();
function crc32(b, s, e) { let c = -1; for (let i = s; i < e; i++) c = CRC_T[(c ^ b[i]) & 255] ^ (c >>> 8); return (c ^ -1) >>> 0; }
function encodePNG(fb, W, H) {
  const rowLen = W * 3 + 1, raw = rowLen * H;
  const nBlocks = Math.ceil(raw / 65535);
  const idatLen = 2 + raw + nBlocks * 5 + 4;
  const total = 8 + 25 + 12 + idatLen + 12;
  const b = new Uint8Array(total);
  let o = 0;
  const u32 = v => { b[o++] = (v >>> 24) & 255; b[o++] = (v >>> 16) & 255; b[o++] = (v >>> 8) & 255; b[o++] = v & 255; };
  [137, 80, 78, 71, 13, 10, 26, 10].forEach(x => b[o++] = x);
  u32(13); let cs = o; [73, 72, 68, 82].forEach(x => b[o++] = x); u32(W); u32(H); b[o++] = 8; b[o++] = 2; b[o++] = 0; b[o++] = 0; b[o++] = 0; u32(crc32(b, cs, o));
  u32(idatLen); cs = o; [73, 68, 65, 84].forEach(x => b[o++] = x);
  b[o++] = 0x78; b[o++] = 0x01;
  let a1 = 1, a2 = 0, left = raw, blockLeft = 0, pos = 0;
  const put = v => {
    if (blockLeft === 0) { const n = Math.min(65535, left); b[o++] = n === left ? 1 : 0; b[o++] = n & 255; b[o++] = n >> 8; b[o++] = ~n & 255; b[o++] = (~n >> 8) & 255; blockLeft = n; }
    b[o++] = v; blockLeft--; left--; a1 = (a1 + v) % 65521; a2 = (a2 + a1) % 65521;
  };
  for (let y = 0; y < H; y++) {
    put(0);
    for (let x = 0; x < W; x++) {
      const q = (y * W + x) * 3;
      for (let k = 0; k < 3; k++) { const v = fb[q + k]; put(v <= 0 ? 0 : v >= 1 ? 255 : (v * 255 + 0.5) | 0); }
    }
  }
  u32(((a2 << 16) | a1) >>> 0); u32(crc32(b, cs, o));
  u32(0); cs = o; [73, 69, 78, 68].forEach(x => b[o++] = x); u32(crc32(b, cs, o));
  return b;
}

function renderWidgetImage(family, params) {
  const api = EYECORE();
  const dims = {small: [200, 200], medium: [420, 198], large: [420, 440], extraLarge: [840, 440]};
  const [W, H] = dims[family] || dims.medium;
  api.setup_px(W, H);
  const st = widgetState(api, family, params);
  api.render_eyes(st.eyes);
  const png = encodePNG(api.fb(), W, H);
  return {png, W, H, st};
}


function buildHTML() {
  return `<!DOCTYPE html><html><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no, viewport-fit=cover">
<style>
  html, body { margin: 0; height: 100%; background: #000; overflow: hidden; touch-action: none;
    -webkit-user-select: none; user-select: none; font-family: -apple-system, system-ui, sans-serif; }
  canvas { position: fixed; inset: 0; width: 100vw; height: 100vh; image-rendering: auto; }
  #bar { position: fixed; left: 0; right: 0; bottom: 0; padding: 10px 8px calc(10px + env(safe-area-inset-bottom));
    display: flex; gap: 6px; overflow-x: auto; background: linear-gradient(transparent, rgba(0,0,0,.75));
    transition: opacity .4s; }
  #bar.hide { opacity: 0; pointer-events: none; }
  #bar button { flex: none; border: 0; border-radius: 16px; padding: 8px 12px; font-size: 14px; color: #eee;
    background: rgba(255,255,255,.14); -webkit-backdrop-filter: blur(10px); backdrop-filter: blur(10px); }
  #bar button.on { background: rgba(255,210,120,.35); color: #fff; }
  #toast { position: fixed; top: calc(14px + env(safe-area-inset-top)); left: 50%; transform: translateX(-50%);
    padding: 7px 14px; border-radius: 14px; background: rgba(20,20,28,.8); color: #f2f2f2; font-size: 14px;
    opacity: 0; transition: opacity .3s; pointer-events: none; white-space: nowrap; }
  #fps { position: fixed; top: calc(8px + env(safe-area-inset-top)); left: 8px; color: #8f8; font: 11px ui-monospace, monospace; display: none; }
</style></head><body>
<canvas id="c"></canvas><div id="toast"></div><div id="fps"></div><div id="bar"></div>
<script>
${EYECORE.toString()}
const api = EYECORE();
const cv = document.getElementById("c"), ctx = cv.getContext("2d");
const off = document.createElement("canvas"), octx = off.getContext("2d");
const toastEl = document.getElementById("toast"), fpsEl = document.getElementById("fps"), bar = document.getElementById("bar");
let img = null, RS = 0.6, W = 0, H = 0;

function resize() {
  const dpr = window.devicePixelRatio || 2;
  cv.width = innerWidth * dpr; cv.height = innerHeight * dpr;
  W = Math.max(80, Math.round(innerWidth * RS)); H = Math.max(60, Math.round(innerHeight * RS));
  if (innerHeight > innerWidth) H = Math.round(W * 0.85);
  api.setup_px(W, H);
  off.width = W; off.height = H;
  img = octx.createImageData(W, H);
}
addEventListener("resize", resize);

let toastT = 0;
function toast(t) { toastEl.textContent = t; toastEl.style.opacity = 1; toastT = performance.now() + 1600; }

let pal = 0, skin = 1, emo = 0, two = 0, auto = 1, showFps = 0;
const E = {BI: 0, BO: 0, Sq: 0, Wi: 0, Dr: 0, Dil: 0, Love: 0, Blush: 0, GD: 0};
let yaw = [0, 0], pit = [0, 0], px = innerWidth / 2, py = innerHeight / 2, touching = 0;
let lastMove = performance.now() / 1000, blinkStart = -1, nextBlink = 2, dbl = 0;
let flinch = 0, pain = 0, burst = 0, pokes = 0, fear = 0, fearSpike = 0, sweat = 0, sleep = 0;
let wyaw = 0, wpit = 0, nextWander = 0, jx = 0, jy = 0, nextJit = 0, dartY = 0, dartP = 0, nextDart = 0;
let nextAuto = 4, nextTear = 0, prevDist = 1e9, prevT = 0, startT = performance.now() / 1000;
const eyes = [api.default_state(), api.default_state()];

function blinkCurve(t) {
  if (t < 0.07) return [1 - t / 0.07, 0];
  if (t < 0.11) return [0, 0];
  if (t < 0.27) { const k = (t - 0.11) / 0.16; return [k * k * (3 - 2 * k), 0]; }
  return [1, 1];
}
const sst = (a, b, x) => { let t = Math.min(1, Math.max(0, (x - a) / (b - a))); return t * t * (3 - 2 * t); };
const appr = (c, t, r, dt) => c + (t - c) * (1 - Math.exp(-dt * r));

const BTN = [];
function btn(label, fn, isOn) { const b = document.createElement("button"); b.textContent = label; b.onclick = e => { e.stopPropagation(); fn(); refresh(); }; bar.appendChild(b); BTN.push([b, isOn]); }
function refresh() { for (const [b, f] of BTN) b.classList.toggle("on", !!(f && f())); }
const EMO_NAMES = ${JSON.stringify(EMO_NAMES)};
EMO_NAMES.forEach((n, i) => btn(n, () => { emo = i; toast("эмоция: " + n); lastMove = now(); }, () => emo === i));
btn("👁 радужка", () => { pal = (pal + 1) % api.PAL.length; toast("радужка: " + api.PAL[pal].name); });
btn("🎨 кожа", () => { skin = (skin + 1) % api.SKIN.length; toast("кожа: " + api.SKIN[skin].name); });
btn("👀 1/2", () => { two = 1 - two; api.setTwo(two); toast(two ? "два глаза" : "один глаз"); });
btn("🤖 сам", () => { auto = 1 - auto; toast("автопилот: " + (auto ? "вкл" : "выкл")); }, () => auto);
btn("💧 слеза", () => api.spawn_tear(two ? (Math.random() < 0.5 ? 1 : 0) : 0, eyes[0]));
btn("fps", () => { showFps = 1 - showFps; fpsEl.style.display = showFps ? "block" : "none"; }, () => showFps);
refresh();
let barHideT = 0;
function showBar() { bar.classList.remove("hide"); barHideT = now() + 5; }

function now() { return performance.now() / 1000; }

function eyeCenters() {
  const r = cv.getBoundingClientRect();
  const cy = r.height / 2;
  return two ? [[r.width * 0.25, cy], [r.width * 0.75, cy]] : [[r.width * 0.5, cy]];
}
function pointer(e) {
  const t = e.touches ? e.touches[0] : e;
  if (!t) return;
  const t0 = now();
  const dx = t.clientX - innerWidth / 2, dy = t.clientY - innerHeight / 2, dist = Math.hypot(dx, dy);
  const dt = Math.max(0.008, t0 - prevT);
  if ((prevDist - dist) / dt > 2600 && dist < innerHeight * 0.6) { fearSpike = 1; toast("😱 испугался!"); }
  prevDist = dist; prevT = t0;
  px = t.clientX; py = t.clientY; lastMove = t0;
}
cv.addEventListener("touchstart", e => {
  e.preventDefault(); pointer(e); touching = 1; showBar();
  const t = e.touches[0];
  const sz = Math.min(innerWidth / (two ? 2 : 1), innerHeight) * 0.28;
  const onEye = eyeCenters().some(([x, y]) => Math.hypot(t.clientX - x, t.clientY - y) < sz);
  if (onEye) {
    pokes += 1; pain = Math.min(1, pain + 0.38); if (pokes >= 3) burst = Math.min(1, burst + 0.45);
    api.spawn_tear(two ? (t.clientX > innerWidth / 2 ? 1 : 0) : 0, eyes[0]);
    toast(pokes >= 3 ? "АЙ!!! сосуд лопнул" : "ай! больно");
  }
  flinch = 1; if (blinkStart < 0) { blinkStart = now(); dbl = 0; }
  if (sleep > 0.5) toast("проснулся");
}, {passive: false});
cv.addEventListener("touchmove", e => { e.preventDefault(); pointer(e); }, {passive: false});
cv.addEventListener("touchend", () => { touching = 0; });
cv.addEventListener("mousemove", pointer);
cv.addEventListener("mousedown", e => { pointer(e); flinch = 1; showBar(); });

let frames = 0, fpsT = now(), fpsV = 0, emaWork = 10;
function frame() {
  const T = now(), dt = Math.min(0.1, T - (frame.last || T)); frame.last = T;
  const tt = T - startT;
  const idle = T - lastMove;
  const EM = api.EMO[emo];

  if (auto && T > nextAuto) {
    const r = Math.random();
    if (r < 0.45) { const pool = [0, 0, 0, 1, 2, 3, 4, 5, 7, 8]; emo = pool[Math.floor(Math.random() * pool.length)]; refresh(); }
    else if (r < 0.6) api.spawn_tear(two ? (Math.random() < 0.5 ? 1 : 0) : 0, eyes[0]);
    else if (r < 0.7) { pal = Math.floor(Math.random() * api.PAL.length); }
    nextAuto = T + 4 + 5 * Math.random();
  }

  E.BI = appr(E.BI, EM.browIn, 6, dt); E.BO = appr(E.BO, EM.browOut, 6, dt); E.Sq = appr(E.Sq, EM.squint, 6, dt);
  E.Wi = appr(E.Wi, EM.wide, 6, dt); E.Dr = appr(E.Dr, EM.droop, 5, dt); E.Dil = appr(E.Dil, EM.dil, 4, dt);
  E.Love = appr(E.Love, EM.love, 8, dt); E.Blush = appr(E.Blush, EM.blush, 3, dt); E.GD = appr(E.GD, EM.gazeDown, 4, dt);

  if (pain < EM.pain) pain = appr(pain, EM.pain, 0.6, dt); else pain = Math.max(EM.pain, pain - dt * 0.07);
  if (EM.pain > 0.5) burst = Math.min(1, burst + dt * 0.08 * sst(0.7, 1, pain)); else burst = Math.max(0, burst - dt * 0.03);
  pokes = Math.max(0, pokes - dt * 0.15);
  fearSpike = Math.max(0, fearSpike - dt * 0.35);
  const fearT = Math.max(EM.fear, fearSpike);
  fear = appr(fear, fearT, fearT > fear ? 6 : 0.8, dt);
  sweat = appr(sweat, fear > 0.5 ? 1 : 0, fear > 0.5 ? 0.25 : 0.1, dt);
  if ((pain > 0.4 || emo === 3) && T > nextTear && sleep < 0.5) {
    api.spawn_tear(two ? (Math.random() < 0.5 ? 1 : 0) : 0, eyes[0]);
    nextTear = T + 1.2 + 2 * Math.random() / Math.max(pain, 0.4);
  }
  api.update_tears(dt);
  flinch = Math.max(0, flinch - dt * 2.5);
  const sleepT = (!auto && idle > 25) ? 1 : 0;
  sleep = appr(sleep, sleepT, sleepT > sleep ? 0.45 : 8, dt);

  let bf = 1;
  if (blinkStart < 0 && T >= nextBlink) { blinkStart = T; dbl = Math.random() < 0.18; }
  if (blinkStart >= 0) {
    const [v, done] = blinkCurve((T - blinkStart) / (1 + 1.3 * sleep));
    bf = v;
    if (done) { if (dbl) { blinkStart = T + 0.05; dbl = 0; } else { blinkStart = -1; nextBlink = T + 2 + 4 * Math.random(); } }
  }
  if (T > nextJit) { jx = 0.012 * (Math.random() + Math.random() + Math.random() - 1.5); jy = 0.009 * (Math.random() + Math.random() + Math.random() - 1.5); nextJit = T + 0.25 + Math.random(); }
  const curious = (idle > 2.5 || (auto && !touching && idle > 1.2)) && sleep < 0.3;
  if (curious && T > nextWander) { wyaw = (Math.random() * 2 - 1) * 0.5; wpit = (Math.random() * 2 - 1) * 0.22; nextWander = T + 0.7 + 1.8 * Math.random(); }
  if (fear > 0.3 && T > nextDart) { dartY = (Math.random() * 2 - 1) * 0.45; dartP = (Math.random() * 2 - 1) * 0.18; nextDart = T + 0.18 + 0.5 * Math.random(); }

  const base = (1 - 0.9 * sleep) * sst(0.3, 1.2, tt);
  const centers = eyeCenters();
  const D = Math.min(innerWidth, innerHeight) * 1.1;
  for (let e = 0; e < (two ? 2 : 1); e++) {
    const s = eyes[e];
    const [ex, ey] = centers[e];
    let ty, tp;
    if (curious) { ty = wyaw; tp = wpit; }
    else { ty = Math.atan2(px - ex, D) * 0.95; tp = Math.atan2(py - ey, D) * 0.85; }
    if (fear > 0.3) { const dm = sst(0.3, 0.9, fear) * 0.65; ty += (dartY - ty) * dm; tp += (dartP - tp) * dm; }
    ty += fear * (0.022 * Math.sin(tt * 53 + e) + 0.012 * Math.sin(tt * 89)) + pain * 0.012 * Math.sin(tt * 31 + e) + jx;
    tp += fear * (0.016 * Math.sin(tt * 67 + 2 * e) + 0.010 * Math.sin(tt * 101)) + pain * 0.01 * Math.sin(tt * 43) + jy + 0.12 * sleep + E.GD;
    ty = Math.max(-0.62, Math.min(0.62, ty)); tp = Math.max(-0.34, Math.min(0.30, tp));
    const k = 1 - Math.exp(-dt * (26 + 30 * fear));
    yaw[e] += (ty - yaw[e]) * k; pit[e] += (tp - pit[e]) * k;
    const mir = two && e === 0 ? -1 : 1;
    s.yaw = yaw[e] * mir; s.pitch = pit[e];
    s.pal = pal; s.skin = skin; s.t = tt;
    const spasm = pain * 0.35 * Math.pow(0.5 + 0.5 * Math.sin(tt * 2.3 + e), 8);
    s.o = Math.max(0, Math.min(1.1, base * bf * (1 - spasm)));
    s.squint = Math.min(1, Math.max(0, 0.8 * flinch + 0.15 * sleep + E.Sq + pain * 0.45 * (1 - EM.pain) - fear * 0.3));
    s.wide = Math.min(1, E.Wi + fear * 0.9);
    s.droop = E.Dr;
    s.browIn = E.BI + 0.10 * pain * (1 - EM.pain) - 0.12 * fear * (1 - EM.fear) + 0.01 * fear * Math.sin(tt * 40) + 0.05 * sleep;
    s.browOut = E.BO + 0.06 * pain * (1 - EM.pain) - 0.05 * fear * (1 - EM.fear) + 0.05 * sleep;
    s.love = E.Love; s.blush = E.Blush; s.sleep = sleep;
    s.fatigue = Math.min(1, (emo === 1) * 0.6 + (emo === 3) * 0.5);
    s.pain = pain; s.burst = burst; s.fear = fear; s.sweat = sweat;
    s.dil = Math.max(0.5, Math.min(1.65, 1 + 0.05 * Math.sin(tt * 1.1) + 0.22 * sleep + 0.35 * fear - 0.25 * pain - 0.2 * flinch + E.Dil));
    const rl = Math.hypot(px - ex, py - ey) / D + 1e-3, rs = Math.min(1, rl / 1.5);
    s.ru = mir * (px - ex) / D / rl * rs; s.rv = (py - ey) / D / rl * rs;
  }
  const tr = fear * (0.6 + 0.4 * Math.sin(tt * 1.7));
  const shx = tr * (0.0035 * Math.sin(tt * 61) + 0.0025 * Math.sin(tt * 97 + 1));
  const shy = tr * (0.004 * Math.sin(tt * 73 + 2) + 0.003 * Math.sin(tt * 113));

  const w0 = performance.now();
  api.render_eyes(eyes);
  api.to_rgba(img.data);
  octx.putImageData(img, 0, 0);
  ctx.imageSmoothingEnabled = true; ctx.imageSmoothingQuality = "high";
  ctx.fillStyle = "#000"; ctx.fillRect(0, 0, cv.width, cv.height);
  const sc = innerHeight > innerWidth ? cv.width / W : Math.max(cv.width / W, cv.height / H);
  const dw = W * sc, dh = H * sc;
  const ox = (cv.width - dw) / 2 + shx * cv.width, oy = (cv.height - dh) / 2 + shy * cv.height;
  ctx.drawImage(off, ox, oy, dw, dh);
  if (dh < cv.height * 0.98) {
    const f = dh * 0.22;
    let g = ctx.createLinearGradient(0, oy, 0, oy + f);
    g.addColorStop(0, "rgba(0,0,0,1)"); g.addColorStop(1, "rgba(0,0,0,0)");
    ctx.fillStyle = g; ctx.fillRect(0, oy - 2, cv.width, f + 2);
    g = ctx.createLinearGradient(0, oy + dh, 0, oy + dh - f);
    g.addColorStop(0, "rgba(0,0,0,1)"); g.addColorStop(1, "rgba(0,0,0,0)");
    ctx.fillStyle = g; ctx.fillRect(0, oy + dh - f, cv.width, f + 2);
  }
  const work = performance.now() - w0;
  emaWork = emaWork * 0.9 + work * 0.1;

  frames++;
  if (T - fpsT > 1) {
    fpsV = frames / (T - fpsT); frames = 0; fpsT = T;
    if (emaWork > 22 && RS > 0.22) { RS *= 0.85; resize(); }
    else if (emaWork < 10 && RS < 1.6) { RS *= 1.12; resize(); }
  }
  if (showFps) fpsEl.textContent = fpsV.toFixed(0) + " fps · " + W + "×" + H + " · " + emaWork.toFixed(1) + " мс";
  if (performance.now() > toastT) toastEl.style.opacity = 0;
  if (T > barHideT) bar.classList.add("hide");
  requestAnimationFrame(frame);
}
resize(); showBar(); toast("касайся экрана — глаз следит за пальцем");
requestAnimationFrame(frame);
</script></body></html>`;
}


async function run() {
  if (typeof config !== "undefined" && config.runsInWidget) {
    const w = new ListWidget();
    w.backgroundColor = Color.black();
    try {
      const params = parseParams(args.widgetParameter);
      const r = renderWidgetImage(config.widgetFamily || "medium", params);
      const image = Image.fromData(Data.fromBase64String(base64(r.png)));
      w.backgroundImage = image;
      if (r.st.night) {
        w.addSpacer();
        const z = w.addText("💤 спит до 7:00");
        z.font = Font.systemFont(11); z.textColor = new Color("#ffffff", 0.75);
      }
    } catch (e) {
      const t = w.addText("Ошибка: " + e);
      t.font = Font.systemFont(10); t.textColor = Color.red();
    }
    w.url = URLScheme.forRunningScript();
    w.refreshAfterDate = new Date(Date.now() + 5 * 60 * 1000);
    Script.setWidget(w);
  } else if (typeof config !== "undefined") {
    try {
      const m = new Alert();
      m.title = "Живой глаз";
      m.addAction("Живой глаз на весь экран");
      m.addAction("Предпросмотр виджета");
      m.addCancelAction("Отмена");
      const ch = await m.presentSheet();
      if (ch === 1) {
        const r = renderWidgetImage("medium", parseParams("бодрый"));
        const w = new ListWidget();
        w.backgroundColor = Color.black();
        w.backgroundImage = Image.fromData(Data.fromBase64String(base64(r.png)));
        await w.presentMedium();
        Script.complete();
        return;
      }
      if (ch !== 0) { Script.complete(); return; }
      const wv = new WebView();
      await wv.loadHTML(buildHTML());
      await wv.present(true);
    } catch (e) {
      const a = new Alert(); a.title = "Ошибка"; a.message = String(e); a.addAction("OK"); await a.present();
    }
  }
  if (typeof Script !== "undefined") Script.complete();
}

if (typeof module !== "undefined" && typeof config === "undefined") {
  module.exports = {EYECORE, buildHTML, renderWidgetImage, parseParams, base64, encodeBMP, encodePNG};
} else {
  await run();
}
