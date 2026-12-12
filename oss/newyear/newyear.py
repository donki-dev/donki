#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
newyear.py — новогодняя ночь в терминале (macOS, Windows, Linux).

Идёт снег, на ёлке мигает гирлянда, в окне домика горит свет, из трубы
поднимается дым. Внизу тикает отсчёт до Нового года, а по пробелу в небо
взлетает салют. В полночь 1 января салют запускается сам.

Запуск:   python3 newyear.py         (Windows: py newyear.py, лучше в Windows Terminal)
Клавиши:  пробел — салют        g — режим гирлянды
          s — сила снегопада    q или Esc — выход
Флаги:    --party  праздничный салют прямо сейчас
          --256    для терминалов без 24-битного цвета

Лицензия MIT. Автор: donki.
"""
import datetime
import math
import os
import random
import shutil
import sys
import time

IS_WIN = sys.platform == "win32"
if not IS_WIN:
    import select

FPS = 24

# ─────────────────────────────── цвет ───────────────────────────────

TRUECOLOR = "--256" not in sys.argv


def to256(r, g, b):
    if abs(r - g) < 10 and abs(g - b) < 10:
        v = (r + g + b) // 3
        if v < 8:
            return 16
        if v > 246:
            return 231
        return 232 + (v - 8) * 24 // 239
    return 16 + 36 * (r * 6 // 256) + 6 * (g * 6 // 256) + (b * 6 // 256)


def fg(c):
    if TRUECOLOR:
        return "\x1b[38;2;%d;%d;%dm" % c
    return "\x1b[38;5;%dm" % to256(*c)


def bg(c):
    if TRUECOLOR:
        return "\x1b[48;2;%d;%d;%dm" % c
    return "\x1b[48;5;%dm" % to256(*c)


def mix(a, b, t):
    return (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t)


def clamp(v, lo=0.0, hi=1.0):
    return lo if v < lo else hi if v > hi else v


def hsh(x, y):
    h = (x * 374761393 + y * 668265263) & 0xFFFFFFFF
    h = ((h ^ (h >> 13)) * 1274126177) & 0xFFFFFFFF
    return (h & 0xFFFF) / 65535.0


def hue(h):
    h = (h % 1.0) * 6
    i, f = int(h), h - int(h)
    return [(255, 255 * f, 60), (255 * (1 - f), 255, 60), (60, 255, 255 * f),
            (60, 255 * (1 - f), 255), (255 * f, 60, 255), (255, 60, 255 * (1 - f))][i]


# цифры 3×5 для года в небе
FONT = {
    "0": ("111", "101", "101", "101", "111"), "1": ("010", "110", "010", "010", "111"),
    "2": ("111", "001", "111", "100", "111"), "3": ("111", "001", "111", "001", "111"),
    "4": ("101", "101", "111", "001", "001"), "5": ("111", "100", "111", "001", "111"),
    "6": ("111", "100", "111", "101", "111"), "7": ("111", "001", "010", "010", "010"),
    "8": ("111", "101", "111", "101", "111"), "9": ("111", "101", "111", "001", "111"),
}

BULBS = [(255, 60, 60), (255, 200, 40), (60, 200, 255), (90, 255, 110), (255, 90, 220)]
GARLAND = ["мигает", "бегущий огонь", "радуга", "тёплый свет"]
SNOW = ["лёгкий снег", "снегопад", "метель"]

# ─────────────────────────────── салют ───────────────────────────────


class Rocket:
    def __init__(self, x, H, ground):
        self.x = x
        self.y = float(ground)
        self.top = random.uniform(H * 0.12, H * 0.38)
        self.vy = -random.uniform(42, 55)
        self.vx = random.uniform(-4, 4)
        self.kind = random.choice(("шар", "шар", "кольцо", "ива", "двойной"))
        self.c = random.choice(((255, 80, 80), (255, 210, 60), (90, 200, 255), (120, 255, 120),
                                (255, 110, 230), (255, 255, 255), (255, 150, 60)))


class Spark:
    __slots__ = ("x", "y", "vx", "vy", "life", "max", "c", "drag")

    def __init__(self, x, y, vx, vy, life, c, drag=1.6):
        self.x, self.y, self.vx, self.vy = x, y, vx, vy
        self.life = self.max = life
        self.c = c
        self.drag = drag


# ─────────────────────────────── мир ───────────────────────────────


class Scene:
    def __init__(self, W, H):
        self.t = 0.0
        self.garland = 0
        self.snow_level = 1
        self.flakes = []
        self.smoke = []
        self.rockets = []
        self.sparks = []
        self.flash = 0.0
        self.party = False
        self.auto = 0.0
        self.resize(W, H)
        for _ in range(int(self.W * self.H * 0.012)):
            self.flakes.append(self.new_flake(random.uniform(0, self.H)))

    def resize(self, W, H):
        self.W, self.H = W, H
        self.ground = int(H * 0.82)
        rnd = random.Random(11)
        self.stars = [(rnd.uniform(0, W), rnd.uniform(0, H * 0.6), rnd.uniform(0, 6.28), rnd.random())
                      for _ in range(max(20, W * H // 90))]
        # ёлка
        self.tx = W * 0.32
        self.th = H * 0.56
        self.ttop = self.ground - self.th
        self.tw = self.th * 0.66
        self.bulbs = []
        for k in range(int(self.th * 1.1)):
            p = rnd.uniform(0.1, 0.92)
            self.bulbs.append((p, rnd.uniform(-0.88, 0.88), k % len(BULBS), rnd.random()))
        # домик
        self.hw = max(18, W * 0.17)
        self.hx = min(W * 0.72, W - self.hw * 0.6 - 2)
        self.hh = H * 0.17
        # дальние ели на холмах
        self.pines = [(rnd.uniform(0, W), rnd.uniform(3, 6)) for _ in range(max(4, W // 12))]

    def tree_hw(self, p):
        """Полуширина ёлки на высоте p (0 — макушка, 1 — низ кроны)."""
        n = 4
        i = min(n - 1, int(p * n))
        q = p * n - i
        return self.tw / 2 * (0.3 + 0.7 * (i + 1) / n) * (0.35 + 0.65 * q), q

    def new_flake(self, y=-1.0):
        return [random.uniform(-10, self.W + 10), y, random.uniform(5, 11), random.uniform(0, 6.28),
                random.random() < 0.18]

    def launch(self, x=None):
        if x is None:
            x = random.uniform(0.08, 0.92) * self.W
        self.rockets.append(Rocket(x, self.H, self.ground))

    def explode(self, r):
        n = random.randint(55, 85)
        self.flash = max(self.flash, 1.0)
        for i in range(n):
            a = random.uniform(0, 6.283)
            if r.kind == "кольцо":
                sp = 24
            else:
                sp = random.uniform(6, 30)
            c = r.c
            if r.kind == "двойной" and i % 2:
                c = (255, 255, 255)
            if r.kind == "ива":
                self.sparks.append(Spark(r.x, r.y, math.cos(a) * sp * 0.8, math.sin(a) * sp * 0.8,
                                         random.uniform(2.2, 3.2), (255, 190, 80), drag=1.0))
            else:
                self.sparks.append(Spark(r.x, r.y, math.cos(a) * sp, math.sin(a) * sp * 0.9,
                                         random.uniform(1.2, 2.1), c))

    def step(self, dt):
        self.t += dt
        W, H = self.W, self.H
        wind = math.sin(self.t * 0.15) * 4 + (6 if self.snow_level == 2 else 0)
        speed = (0.7, 1.0, 1.7)[self.snow_level]
        want = int(W * H * (0.006, 0.012, 0.024)[self.snow_level])
        while len(self.flakes) < want:
            self.flakes.append(self.new_flake())
        for f in self.flakes:
            f[1] += f[2] * speed * dt
            f[0] += (wind + math.sin(self.t * 1.3 + f[3]) * 3) * dt
        self.flakes = [f for f in self.flakes if f[1] < self.ground + 3 and -12 < f[0] < W + 12][:want + 50]

        # дым из трубы
        cx, cy = self.chimney()
        if random.random() < dt * 9:
            self.smoke.append([cx + random.uniform(-0.5, 0.5), cy, random.uniform(0.8, 1.6), 0.0])
        for s in self.smoke:
            s[3] += dt
            s[1] -= dt * 3.5
            s[0] += dt * (1.5 + wind * 0.15) + math.sin(self.t * 2 + s[3] * 3) * dt
            s[2] += dt * 0.45
        self.smoke = [s for s in self.smoke if s[3] < 3.8]

        # салют
        self.auto -= dt
        if self.party and self.auto <= 0:
            self.launch()
            self.auto = random.uniform(0.35, 0.9)
        elif not self.party and self.auto <= 0:
            if random.random() < 0.5:
                self.launch()
            self.auto = random.uniform(6, 12)
        for r in self.rockets:
            r.y += r.vy * dt
            r.x += r.vx * dt
            r.vy += 14 * dt
            if random.random() < 0.9:
                self.sparks.append(Spark(r.x, r.y + 1, random.uniform(-2, 2), random.uniform(2, 6), 0.45, (255, 200, 120)))
        for r in [r for r in self.rockets if r.y <= r.top or r.vy >= -4]:
            self.rockets.remove(r)
            self.explode(r)
        for s in self.sparks:
            k = math.exp(-dt * s.drag)
            s.vx *= k
            s.vy = s.vy * k + 13 * dt
            s.x += s.vx * dt
            s.y += s.vy * dt
            s.life -= dt
        self.sparks = [s for s in self.sparks if s.life > 0 and s.y < self.ground][-2500:]
        self.flash = max(0.0, self.flash - dt * 2.5)

    def chimney(self):
        return self.hx + self.hw * 0.22, self.ground - self.hh - self.hw * 0.42 - 2

    # ── отрисовка в буфер пикселей W×H ──
    def render(self, year):
        W, H, t, gy = self.W, self.H, self.t, self.ground
        fl = self.flash * 14
        top, low = (6, 8, 28), (40, 32, 78)
        buf = []
        for y in range(H):
            k = clamp(y / (H * 0.85))
            c = mix(top, low, k * k)
            buf.append([[c[0] + fl, c[1] + fl * 0.8, c[2] + fl * 1.1] for _ in range(W)])

        def put(x, y, col, a=1.0):
            xi, yi = int(x), int(y)
            if 0 <= xi < W and 0 <= yi < H:
                p = buf[yi][xi]
                p[0] += (col[0] - p[0]) * a
                p[1] += (col[1] - p[1]) * a
                p[2] += (col[2] - p[2]) * a

        def add(x, y, col, a):
            xi, yi = int(x), int(y)
            if 0 <= xi < W and 0 <= yi < H:
                p = buf[yi][xi]
                p[0] += col[0] * a
                p[1] += col[1] * a
                p[2] += col[2] * a

        def glow(x, y, col, r, a):
            ri = int(r) + 1
            for yy in range(-ri, ri + 1):
                for xx in range(-ri, ri + 1):
                    d = math.hypot(xx, yy)
                    if d < r:
                        add(x + xx, y + yy, col, a * (1 - d / r) ** 2)

        # звёзды
        for sx, sy, ph, b in self.stars:
            tw = 0.5 + 0.5 * math.sin(t * (1 + b * 2) + ph)
            v = 90 + 165 * b * tw
            put(sx, sy, (v, v, v * 0.95 + 10), 0.9)

        # луна
        mx, my, mr = W * 0.88, H * 0.15, max(3.0, H * 0.065)
        glow(mx, my, (60, 60, 80), mr * 3.2, 0.5)
        for yy in range(-int(mr) - 1, int(mr) + 2):
            for xx in range(-int(mr) - 1, int(mr) + 2):
                d = math.hypot(xx, yy) / mr
                if d <= 1:
                    s = 0.92 - 0.12 * d - (0.12 if hsh(xx + 50, yy + 50) > 0.8 else 0)
                    put(mx + xx, my + yy, (245 * s, 240 * s, 215 * s))

        # год в небе
        sc = max(1, int(H / 45))
        text = str(year)
        tw_ = (len(text) * 4 - 1) * sc
        ox, oy = W * 0.5 - tw_ / 2, H * 0.08
        gold = (255, 205, 90)
        pulse = 0.85 + 0.15 * math.sin(t * 2)
        for i, ch in enumerate(text):
            for ry, line in enumerate(FONT[ch]):
                for rx, bit in enumerate(line):
                    if bit == "1":
                        px, py = ox + (i * 4 + rx) * sc, oy + ry * sc
                        for a_ in range(sc):
                            for b_ in range(sc):
                                put(px + a_, py + b_, (gold[0] * pulse, gold[1] * pulse, gold[2] * pulse))
                        glow(px + sc / 2, py + sc / 2, (90, 60, 10), sc * 2.2, 0.35)

        # салют
        for r in self.rockets:
            put(r.x, r.y, (255, 240, 200))
        for s in self.sparks:
            a = clamp(s.life / s.max)
            flick = 1.0 if a > 0.3 else (0.4 + 0.6 * hsh(int(s.x * 7), int(t * 30)))
            add(s.x, s.y, s.c, a * flick * 0.9)
            if a > 0.55:
                glow(s.x, s.y, s.c, 1.8, 0.18 * a)

        # дальние холмы и ели
        for x in range(W):
            h1 = gy - H * 0.11 - math.sin(x * 0.035 + 1) * H * 0.04 - math.sin(x * 0.09) * H * 0.015
            h2 = gy - H * 0.05 - math.sin(x * 0.05 + 4) * H * 0.03
            for y in range(max(0, int(h1)), gy):
                if y < h2:
                    put(x, y, (70 + fl, 78 + fl, 120 + fl))
                else:
                    put(x, y, (100 + fl, 110 + fl, 155 + fl))
        for px, ph in self.pines:
            base = gy - H * 0.05 - math.sin(px * 0.05 + 4) * H * 0.03
            for i in range(int(ph)):
                hw = (ph - i) * 0.35
                for xx in range(-int(hw), int(hw) + 1):
                    put(px + xx, base - i, (25, 40, 55))

        # снег на земле, тёплый свет из окна
        wx, wy = self.hx - self.hw * 0.18, gy - self.hh * 0.5
        for y in range(gy, H):
            for x in range(W):
                n = hsh(x, y)
                s = 0.78 + 0.1 * n - (y - gy) * 0.004
                c = [200 * s + fl, 212 * s + fl, 240 * s + fl]
                d = math.hypot((x - wx) * 0.5, (y - gy) * 1.2)
                warm = max(0.0, 1 - d / (self.hw * 0.7)) ** 2 * 0.6
                c[0] += 70 * warm
                c[1] += 35 * warm
                c[2] -= 20 * warm
                if n > 0.985 and math.sin(t * 3 + x) > 0.3:
                    c = [255, 255, 255]
                put(x, y, c)

        # домик
        hx, hw, hh = self.hx, self.hw, self.hh
        x0, x1 = int(hx - hw / 2), int(hx + hw / 2)
        y0 = int(gy - hh)
        for y in range(y0, gy + 1):
            for x in range(x0, x1 + 1):
                log = 0.8 + 0.2 * ((y - y0) % 3 == 0) * -1 + 0.08 * hsh(x // 3, y)
                put(x, y, (110 * log, 62 * log, 38 * log))
        cx, cy = self.chimney()
        for y in range(int(cy), int(gy - hh)):
            for x in range(int(cx - 1.5), int(cx + 2)):
                put(x, y, (120, 55, 45) if (y + x // 2) % 3 else (90, 40, 35))
        for x in range(int(cx - 2), int(cx + 3)):
            put(x, int(cy) - 1, (235, 240, 250))
        rh = hw * 0.42
        for i in range(int(rh) + 1):
            half = (hw / 2 + 3) * (i / rh)
            y = y0 - rh + i
            for x in range(int(hx - half), int(hx + half) + 1):
                edge = half - abs(x - hx)
                col = (240, 245, 255) if (i < 2 or edge < 1.6 or i > rh - 2) else (130, 40, 40)
                put(x, y, col)
        for x in range(int(hx - hw / 2 - 3), int(hx + hw / 2 + 4)):
            if hsh(x, 7) > 0.55:
                put(x, y0 + 1, (230, 238, 252))
        # окна и дверь
        for wcx in (hx - hw * 0.18,):
            ww, wh = max(3, hw * 0.16), max(3, hh * 0.32)
            glow(wcx, wy, (120, 80, 20), ww * 1.6, 0.6)
            for y in range(int(wy - wh / 2), int(wy + wh / 2) + 1):
                for x in range(int(wcx - ww / 2), int(wcx + ww / 2) + 1):
                    frame = abs(x - wcx) < 0.6 or abs(y - wy) < 0.6
                    flick = 0.92 + 0.08 * math.sin(t * 9 + x)
                    put(x, y, (70, 40, 25) if frame else (255 * flick, 196 * flick, 100 * flick))
        dx_ = hx + hw * 0.2
        for y in range(int(gy - hh * 0.62), gy + 1):
            for x in range(int(dx_ - hw * 0.08), int(dx_ + hw * 0.08) + 1):
                put(x, y, (70, 38, 24))
        put(dx_ + hw * 0.05, gy - hh * 0.3, (255, 210, 100))

        # дым
        for sx, sy, sr, age in self.smoke:
            a = clamp(1 - age / 3.8) * 0.3
            for yy in range(-int(sr), int(sr) + 1):
                for xx in range(-int(sr), int(sr) + 1):
                    if xx * xx + yy * yy <= sr * sr:
                        put(sx + xx, sy + yy, (150, 150, 170), a)

        # ёлка
        tx, th, tt = self.tx, self.th, self.ttop
        crown = th * 0.9
        for i in range(int(crown) + 1):
            p = i / crown
            hw, q = self.tree_hw(p)
            y = tt + i
            for x in range(int(tx - hw), int(tx + hw) + 1):
                dx = (x - tx) / max(1.0, hw)
                n = hsh(x, int(y))
                s = 0.75 - dx * 0.25 + n * 0.2 - q * 0.15
                col = (18 * s, 95 * s, 48 * s)
                if q > 0.78 and abs(dx) > 0.35 and n > 0.3:
                    col = (225, 235, 250)
                elif q < 0.1 and n > 0.6:
                    col = (200, 215, 235)
                put(x, y, col)
        for y in range(int(tt + crown), gy + 1):
            for x in range(int(tx - th * 0.035), int(tx + th * 0.035) + 1):
                put(x, y, (80, 48, 28))
        # подарки
        for gx, gw, gh, gc, rc in ((-0.17, 0.09, 0.07, (200, 40, 50), (255, 210, 70)),
                                   (0.13, 0.11, 0.06, (40, 110, 200), (240, 240, 255)),
                                   (0.24, 0.07, 0.09, (230, 170, 30), (200, 40, 60))):
            bx, bw, bh = tx + gx * th, gw * th, gh * th
            for y in range(int(gy - bh), gy + 1):
                for x in range(int(bx - bw / 2), int(bx + bw / 2) + 1):
                    rib = abs(x - bx) < max(0.6, bw * 0.09) or abs(y - (gy - bh / 2)) < 0.6
                    put(x, y, rc if rib else gc)
            put(bx - 1, gy - bh - 1, rc)
            put(bx + 1, gy - bh - 1, rc)
        # гирлянда
        mode = self.garland
        for k, (p, side, ci, r) in enumerate(self.bulbs):
            hw, _ = self.tree_hw(p)
            x, y = tx + side * hw, tt + p * crown
            col = BULBS[ci]
            if mode == 0:
                on = 1.0 if hsh(k, int(t * 2.5 + r * 3)) > 0.35 else 0.15
            elif mode == 1:
                on = clamp(0.5 + 0.8 * math.sin(t * 5 - p * 14))
            elif mode == 2:
                col = hue(t * 0.25 + p * 0.8)
                on = 1.0
            else:
                col = (255, 190, 90)
                on = 0.75 + 0.25 * math.sin(t * 1.5 + r * 6)
            put(x, y, (col[0] * (0.3 + 0.7 * on), col[1] * (0.3 + 0.7 * on), col[2] * (0.3 + 0.7 * on)))
            if on > 0.5:
                glow(x, y, col, 2.6, 0.22 * on)
        # звезда на макушке
        sr = max(2.5, th * 0.07) * (1 + 0.06 * math.sin(t * 3))
        sx, sy = tx, tt - sr * 0.4
        glow(sx, sy, (110, 80, 10), sr * 3, 0.45)
        for yy in range(-int(sr) - 1, int(sr) + 2):
            for xx in range(-int(sr) - 1, int(sr) + 2):
                d = math.hypot(xx, yy)
                a = math.atan2(xx, -yy)
                f = 0.5 + 0.5 * math.cos(5 * a)
                if d <= sr * (0.42 + 0.58 * f ** 3):
                    put(sx + xx, sy + yy, (255, 220, 80) if d > sr * 0.3 else (255, 250, 200))

        # снежинки
        for x, y, v, ph, big in self.flakes:
            a = 0.55 + 0.45 * (v - 5) / 6
            put(x, y, (240, 245, 255), a)
            if big:
                for ddx, ddy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                    put(x + ddx, y + ddy, (230, 238, 255), a * 0.45)
        return buf


# ─────────────────────────────── время ───────────────────────────────


def countdown():
    """Год для неба, текст отсчёта и признак праздника."""
    now = datetime.datetime.now()
    if now.month == 1 and now.day == 1:
        return now.year, "С Новым %d годом!" % now.year, True
    target = datetime.datetime(now.year + 1, 1, 1)
    left = int((target - now).total_seconds())
    d, rem = divmod(left, 86400)
    h, rem = divmod(rem, 3600)
    m, s = divmod(rem, 60)
    return now.year + 1, "До Нового года: %d дн %02d:%02d:%02d" % (d, h, m, s), False


# ─────────────────────────────── вывод ───────────────────────────────


def encode(buf, cols, rows):
    out = ["\x1b[H"]
    lf = lb = None
    for r in range(rows):
        top, low = buf[2 * r], buf[2 * r + 1]
        for x in range(cols):
            a, b = top[x], low[x]
            ca = (min(255, max(0, int(a[0]))) & 0xFC, min(255, max(0, int(a[1]))) & 0xFC, min(255, max(0, int(a[2]))) & 0xFC)
            cb = (min(255, max(0, int(b[0]))) & 0xFC, min(255, max(0, int(b[1]))) & 0xFC, min(255, max(0, int(b[2]))) & 0xFC)
            if ca != lf:
                out.append(fg(ca))
                lf = ca
            if cb != lb:
                out.append(bg(cb))
                lb = cb
            out.append("▀")
        if r < rows - 1:
            out.append("\r\n")
    return "".join(out)


def save_ppm(buf, path, scale=4):
    H, W = len(buf), len(buf[0])
    with open(path, "wb") as fh:
        fh.write(b"P6 %d %d 255\n" % (W * scale, H * scale))
        for row in buf:
            line = bytearray()
            for p in row:
                line += bytes((min(255, max(0, int(p[0]))), min(255, max(0, int(p[1]))), min(255, max(0, int(p[2]))))) * scale
            fh.write(bytes(line) * scale)


def keys_reader():
    if IS_WIN:
        import msvcrt

        def read(wait):
            end = time.monotonic() + wait
            while time.monotonic() < end and not msvcrt.kbhit():
                time.sleep(0.004)
            s = ""
            while msvcrt.kbhit():
                s += msvcrt.getwch()
            return s
        return read, lambda: None
    import termios
    import tty
    fd = sys.stdin.fileno()
    old = termios.tcgetattr(fd)
    tty.setcbreak(fd)

    def read(wait):
        r, _, _ = select.select([sys.stdin], [], [], wait)
        return os.read(fd, 32).decode(errors="ignore") if r else ""
    return read, lambda: termios.tcsetattr(fd, termios.TCSADRAIN, old)


def main():
    if "--shot" in sys.argv:            # кадр в картинку: --shot файл.ppm [party|rainbow|blizzard]
        path = sys.argv[sys.argv.index("--shot") + 1]
        random.seed(5)
        sc = Scene(160, 90)
        sc.party = "party" in sys.argv
        sc.garland = 2 if "rainbow" in sys.argv else 0
        sc.snow_level = 2 if "blizzard" in sys.argv else 1
        for n in range(200):
            if n in (120, 138, 150):
                sc.launch(sc.W * (0.15 + 0.3 * (n % 3)))
            sc.step(1 / 24)
        year = countdown()[0]
        save_ppm(sc.render(year), path)
        return

    if IS_WIN:
        import ctypes
        k32 = ctypes.windll.kernel32
        h = k32.GetStdHandle(-11)
        mode = ctypes.c_uint32()
        k32.GetConsoleMode(h, ctypes.byref(mode))
        k32.SetConsoleMode(h, mode.value | 0x0004)
        try:
            sys.stdout.reconfigure(encoding="utf-8")
        except AttributeError:
            pass

    read, restore = keys_reader()
    w = sys.stdout.write
    w("\x1b[?1049h\x1b[?25l\x1b[2J")
    cols, lines = shutil.get_terminal_size((100, 32))
    rows = max(8, lines - 1)
    sc = Scene(cols, rows * 2)
    force_party = "--party" in sys.argv
    last = time.monotonic()
    try:
        while True:
            now = time.monotonic()
            dt = min(0.1, now - last)
            last = now
            c2, l2 = shutil.get_terminal_size((100, 32))
            if (c2, l2) != (cols, lines):
                cols, lines = c2, l2
                rows = max(8, lines - 1)
                sc.resize(cols, rows * 2)
                w("\x1b[0m\x1b[2J")
            year, left, party = countdown()
            sc.party = party or force_party
            sc.step(dt)
            frame = encode(sc.render(year), cols, rows)
            status = " %s   пробел — салют   g — гирлянда (%s)   s — %s   q — выход " % (
                left, GARLAND[sc.garland], SNOW[sc.snow_level])
            w(frame + "\x1b[0m\r\n" + "\x1b[38;2;255;205;90m" + status[:cols - 1] + "\x1b[K\x1b[0m")
            sys.stdout.flush()
            key = read(max(0.0, 1 / FPS - (time.monotonic() - now)))
            if not key:
                continue
            if "q" in key or "Q" in key or key == "\x1b":
                break
            if " " in key:
                sc.launch()
            if "g" in key or "G" in key:
                sc.garland = (sc.garland + 1) % len(GARLAND)
            if "s" in key or "S" in key:
                sc.snow_level = (sc.snow_level + 1) % len(SNOW)
    except KeyboardInterrupt:
        pass
    finally:
        restore()
        sys.stdout.write("\x1b[0m\x1b[?25h\x1b[?1049l")
        sys.stdout.flush()


if __name__ == "__main__":
    main()
