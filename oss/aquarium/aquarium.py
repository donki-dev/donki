#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
aquarium.py — живой аквариум в терминале (macOS, Windows, Linux).

Рыбы плавают и машут хвостами, водоросли качаются, сверху падают лучи света,
поднимаются пузыри, дрейфует медуза. Покорми рыб — они поплывут к корму.

Запуск:   python3 aquarium.py        (Windows: py aquarium.py, лучше в Windows Terminal)
Клавиши:  пробел — покормить   f — добавить рыбу   b — пузыри
          n — день / ночь       q или Esc — выход
Флаги:    --256  для терминалов без 24-битного цвета

Лицензия MIT. Автор: donki.
"""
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


# ─────────────────────────────── жители ───────────────────────────────

SPECIES = [
    # имя, тело, плавники, полоски
    ("клоун", (255, 120, 30), (255, 255, 255), True),
    ("неон", (40, 200, 255), (255, 60, 80), False),
    ("золотая", (255, 190, 40), (255, 140, 20), False),
    ("сиреневая", (190, 110, 255), (255, 170, 230), True),
    ("лайм", (150, 230, 60), (240, 255, 140), False),
    ("коралл", (255, 90, 110), (255, 200, 120), True),
]


class Fish:
    def __init__(self, W, H, sand):
        self.sp = random.choice(SPECIES)
        self.size = random.uniform(4.2, 6.5)
        self.x = random.uniform(8, W - 8)
        self.y = random.uniform(6, sand - 6)
        self.vx = random.choice((-1, 1)) * random.uniform(4, 9)
        self.vy = 0.0
        self.face = 1 if self.vx > 0 else -1
        self.phase = random.uniform(0, 6.28)
        self.tx, self.ty = self.x, self.y
        self.retarget = 0.0
        self.full = 0.0          # сытость: после еды рыба довольная и быстрая

    def update(self, dt, t, W, sand, food):
        self.phase += dt * (7 + abs(self.vx) * 0.6)
        self.full = max(0.0, self.full - dt * 0.08)
        target = None
        best = 1e9
        for f in food:
            d = (f.x - self.x) ** 2 + (f.y - self.y) ** 2
            if d < best and d < 60 ** 2:
                best, target = d, f
        if target:
            self.tx, self.ty = target.x, target.y
            speed = 16
        else:
            self.retarget -= dt
            if self.retarget <= 0 or abs(self.tx - self.x) < 3:
                self.tx = random.uniform(6, W - 6)
                self.ty = random.uniform(5, sand - 5)
                self.retarget = random.uniform(3, 8)
            speed = 7 + self.full * 6
        dx, dy = self.tx - self.x, self.ty - self.y
        d = math.hypot(dx, dy) or 1
        k = 1 - math.exp(-dt * 1.6)
        self.vx += (dx / d * speed - self.vx) * k
        self.vy += (dy / d * speed * 0.6 - self.vy) * k
        self.x += self.vx * dt
        self.y += self.vy * dt + math.sin(t * 1.3 + self.phase * 0.1) * dt * 0.8
        self.x = clamp(self.x, 3, W - 3)
        self.y = clamp(self.y, 3, sand - 3)
        if abs(self.vx) > 1.2:
            self.face = 1 if self.vx > 0 else -1
        if target and best < (self.size + 1.5) ** 2:
            food.remove(target)
            self.size = min(self.size + 0.12, 8.5)
            self.full = 1.0
            return True
        return False


class Bubble:
    def __init__(self, x, y, big=False):
        self.x, self.y = x, y
        self.r = random.uniform(1.0, 2.2) if big else random.uniform(0.4, 1.1)
        self.v = random.uniform(8, 14)
        self.ph = random.uniform(0, 6.28)


class Food:
    def __init__(self, x):
        self.x = x
        self.y = 1.0
        self.v = random.uniform(3, 5)
        self.life = 18.0
        self.c = random.choice(((170, 110, 60), (200, 140, 70), (140, 90, 50)))


class Jelly:
    def __init__(self, W, sand):
        self.x = W * 0.72
        self.y = sand * 0.4
        self.t = 0.0
        self.vx = 1.5

    def update(self, dt, W, sand):
        self.t += dt
        pulse = max(0.0, math.sin(self.t * 1.6))
        self.y -= pulse * dt * 6
        self.y += dt * 2.2
        self.x += self.vx * dt
        if self.x < 10 or self.x > W - 10:
            self.vx = -self.vx
        self.y = clamp(self.y, 8, sand - 14)


# ─────────────────────────────── мир ───────────────────────────────

class Tank:
    def __init__(self, W, H):
        self.resize(W, H)
        self.night = False
        self.t = 0.0
        self.fish = [Fish(W, H, self.sand) for _ in range(6)]
        self.bubbles = []
        self.food = []
        self.jelly = Jelly(W, self.sand)
        self.hearts = []

    def resize(self, W, H):
        self.W, self.H = W, H
        self.sand = int(H * 0.86)
        rnd = random.Random(7)
        self.weeds = [(rnd.uniform(0.03, 0.97) * W, rnd.uniform(0.35, 0.7) * H,
                       rnd.uniform(0, 6.28), rnd.choice(((40, 160, 70), (30, 130, 90), (90, 170, 50))))
                      for _ in range(max(4, W // 14))]
        self.rocks = [(rnd.uniform(0.05, 0.95) * W, rnd.uniform(5, 9), rnd.uniform(3, 5)) for _ in range(max(2, W // 40))]
        self.bubbler = rnd.uniform(0.1, 0.25) * W
        if hasattr(self, "jelly"):
            self.fish = [f for f in self.fish if f.x < W and f.y < self.sand] or [Fish(W, H, self.sand) for _ in range(4)]
            self.jelly.x = min(self.jelly.x, W - 10)

    def feed(self):
        cx = random.uniform(0.2, 0.8) * self.W
        for _ in range(7):
            self.food.append(Food(cx + random.uniform(-8, 8)))

    def step(self, dt):
        self.t += dt
        W, sand = self.W, self.sand
        for f in self.fish:
            if f.update(dt, self.t, W, sand, self.food):
                self.hearts.append([f.x + f.face * f.size, f.y - f.size, 1.2])
            if random.random() < dt * 0.25:
                self.bubbles.append(Bubble(f.x + f.face * f.size, f.y))
        if random.random() < dt * 5:
            self.bubbles.append(Bubble(self.bubbler + random.uniform(-1, 1), sand - 1, big=random.random() < 0.3))
        for b in self.bubbles:
            b.y -= b.v * dt
            b.x += math.sin(self.t * 3 + b.ph) * dt * 3
        self.bubbles = [b for b in self.bubbles if b.y > 0][-160:]
        for f in self.food:
            if f.y < sand - 1:
                f.y += f.v * dt
                f.x += math.sin(self.t * 2 + f.v * 3) * dt * 2
            f.life -= dt
        self.food = [f for f in self.food if f.life > 0]
        for h in self.hearts:
            h[1] -= dt * 6
            h[2] -= dt
        self.hearts = [h for h in self.hearts if h[2] > 0]
        self.jelly.update(dt, W, sand)

    # ── отрисовка в буфер пикселей W×H ──
    def render(self):
        W, H, t, sand = self.W, self.H, self.t, self.sand
        night = self.night
        top = (8, 30, 70) if night else (40, 150, 200)
        bot = (2, 8, 25) if night else (8, 40, 90)
        buf = []
        for y in range(H):
            k = y / max(1, H - 1)
            base = mix(top, bot, k)
            row = []
            fade = (1 - k) * (8 if night else 42)
            for x in range(W):
                ray = math.sin(x * 0.07 + y * 0.035 + t * 0.4) * math.sin(x * 0.043 - t * 0.25 + 1.3)
                ray = ray * ray * fade if ray > 0 else 0.0
                c = math.sin(x * 0.31 + t * 1.7) + math.sin(y * 0.47 - t * 1.3) + math.sin((x + y) * 0.23 + t)
                caus = max(0.0, c - 1.6) * (6 if night else 22) * (1 - k * 0.6)
                l = ray + caus
                row.append([base[0] + l * 0.8, base[1] + l, base[2] + l * 0.9])
            buf.append(row)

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

        dim = 0.35 if night else 1.0

        # водоросли (за песком)
        for wx, wh, ph, col in self.weeds:
            n = int(wh)
            for i in range(n):
                p = i / max(1, n)
                sway = math.sin(t * 1.4 + ph + i * 0.18) * p * p * 5
                x = wx + sway
                y = sand - i
                shade = 0.7 + 0.3 * math.sin(i * 0.9 + ph)
                c = (col[0] * shade * dim, col[1] * shade * dim, col[2] * shade * dim)
                put(x, y, c)
                put(x + 1, y, (c[0] * 0.75, c[1] * 0.75, c[2] * 0.75))
                if i % 6 == 3:
                    side = 1 if (i // 6) % 2 else -1
                    for j in range(1, 3):
                        put(x + side * (j + 1), y - j * 0.5, c)

        # песок и камни
        for x in range(W):
            h = sand + math.sin(x * 0.11) * 1.2 + math.sin(x * 0.037 + 2) * 1.5
            for y in range(max(0, int(h)), H):
                n = hsh(x, y)
                s = 0.75 + n * 0.35 - (y - h) * 0.02
                c = (194 * s * dim, 168 * s * dim, 118 * s * dim)
                put(x, y, c)
        for rx, rw, rh in self.rocks:
            for yy in range(-int(rh) - 1, 1):
                for xx in range(-int(rw) - 1, int(rw) + 2):
                    if (xx / rw) ** 2 + (yy / rh) ** 2 <= 1:
                        s = (0.55 + 0.25 * (-yy / rh) + hsh(int(rx) + xx, yy) * 0.12) * dim
                        put(rx + xx, sand + yy, (120 * s, 120 * s, 130 * s))

        # медуза
        j = self.jelly
        pulse = max(0.0, math.sin(j.t * 1.6))
        bw, bh = 6 + pulse * 1.5, 4 - pulse * 1.0
        jc = (255, 120, 220) if night else (255, 170, 230)
        ja = 0.85 if night else 0.55
        for yy in range(-int(bh) - 1, 1):
            for xx in range(-int(bw) - 1, int(bw) + 2):
                d = (xx / bw) ** 2 + (yy / bh) ** 2
                if d <= 1:
                    put(j.x + xx, j.y + yy, jc, ja * (0.6 + 0.4 * d))
                elif night and d < 2.4:
                    add(j.x + xx, j.y + yy, jc, 0.12 * (2.4 - d))
        for k in range(5):
            ox = (k - 2) * bw * 0.4
            for i in range(10):
                put(j.x + ox + math.sin(j.t * 2 + i * 0.5 + k) * (i * 0.25), j.y + 1 + i, jc, ja * (1 - i / 11))

        # корм
        for f in self.food:
            put(f.x, f.y, f.c)

        # рыбы
        for f in self.fish:
            a, b = f.size, f.size * 0.55
            body, fin, stripes = f.sp[1], f.sp[2], f.sp[3]
            wag = math.sin(f.phase)
            for yy in range(-int(b) - 3, int(b) + 4):
                for xx in range(-int(a) - int(a * 0.8) - 2, int(a) + 2):
                    lx = xx * f.face           # >0 — к голове
                    col = None
                    ey = yy - wag * (max(0.0, -lx) / a) * 1.2
                    d = (lx / a) ** 2 + (ey / b) ** 2
                    if d <= 1:
                        sh = 1.15 - (ey / b) * 0.35 - d * 0.25
                        col = (body[0] * sh, body[1] * sh, body[2] * sh)
                        if stripes and abs(math.sin(lx * 1.25 + 0.4)) > 0.86:
                            col = fin
                        if lx > a * 0.45 and abs(ey + b * 0.2) < 0.8 and abs(lx - a * 0.6) < 0.8:
                            col = (15, 15, 20)
                        if d > 0.82:
                            col = (col[0] * 0.75, col[1] * 0.75, col[2] * 0.75)
                    else:
                        tl = -lx - a * 0.8
                        if 0 <= tl <= a * 0.85 and abs(ey) <= 0.6 + tl * 0.9:
                            col = fin
                        elif -a * 0.2 < lx < a * 0.3 and -b - 2 < ey < -b + 0.6 and ey > -b - 2 + (lx + a * 0.2) * 0.8:
                            col = fin
                    if col:
                        fd = 0.8 if night else 1.0
                        put(f.x + xx, f.y + yy, (col[0] * fd, col[1] * fd, col[2] * fd))

        # пузыри
        for bb in self.bubbles:
            if bb.r < 1:
                put(bb.x, bb.y, (210, 240, 255), 0.7 if not night else 0.4)
            else:
                for ang in range(0, 360, 30):
                    put(bb.x + math.cos(math.radians(ang)) * bb.r, bb.y + math.sin(math.radians(ang)) * bb.r, (200, 235, 255), 0.6)
                put(bb.x - bb.r * 0.4, bb.y - bb.r * 0.4, (255, 255, 255), 0.9)

        # сердечки после еды
        for hx, hy, life in self.hearts:
            a = clamp(life)
            for dx, dy in ((-1, 0), (1, 0), (-1, -1), (1, -1), (0, 0), (0, 1)):
                put(hx + dx, hy + dy, (255, 80, 110), a)
        return buf


# ─────────────────────────────── вывод ───────────────────────────────

def encode(buf, cols, rows):
    out = ["\x1b[H"]
    lf = lb = None
    for r in range(rows):
        top, low = buf[2 * r], buf[2 * r + 1]
        for x in range(cols):
            a, b = top[x], low[x]
            ca = (min(255, int(a[0])) & 0xFC, min(255, int(a[1])) & 0xFC, min(255, int(a[2])) & 0xFC)
            cb = (min(255, int(b[0])) & 0xFC, min(255, int(b[1])) & 0xFC, min(255, int(b[2])) & 0xFC)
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
                line += bytes((min(255, int(p[0])), min(255, int(p[1])), min(255, int(p[2])))) * scale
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
    if "--shot" in sys.argv:            # кадр в картинку: --shot файл.ppm [ночь]
        i = sys.argv.index("--shot")
        path = sys.argv[i + 1]
        random.seed(3)
        tank = Tank(160, 90)
        tank.night = "night" in sys.argv
        feast = "feast" in sys.argv
        if feast:
            for _ in range(5):
                tank.fish.append(Fish(tank.W, tank.H, tank.sand))
        for n in range(240):
            if n in ((150, 175, 200, 215) if feast else (150, 190)):
                tank.feed()
            tank.step(1 / 24)
        save_ppm(tank.render(), path)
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
    rows = max(6, lines - 1)
    tank = Tank(cols, rows * 2)
    last = time.monotonic()
    try:
        while True:
            now = time.monotonic()
            dt = min(0.1, now - last)
            last = now
            c2, l2 = shutil.get_terminal_size((100, 32))
            if (c2, l2) != (cols, lines):
                cols, lines = c2, l2
                rows = max(6, lines - 1)
                tank.resize(cols, rows * 2)
                w("\x1b[0m\x1b[2J")
            tank.step(dt)
            frame = encode(tank.render(), cols, rows)
            status = " пробел — покормить   f — рыба   b — пузыри   n — %s   q — выход   рыб: %d " % (
                "день" if tank.night else "ночь", len(tank.fish))
            w(frame + "\x1b[0m\r\n" + "\x1b[38;2;150;160;170m" + status[:cols - 1] + "\x1b[K\x1b[0m")
            sys.stdout.flush()
            key = read(max(0.0, 1 / FPS - (time.monotonic() - now)))
            if not key:
                continue
            if "q" in key or "Q" in key or key == "\x1b":
                break
            if " " in key:
                tank.feed()
            if "f" in key or "F" in key:
                if len(tank.fish) < 20:
                    tank.fish.append(Fish(tank.W, tank.H, tank.sand))
            if "b" in key or "B" in key:
                for _ in range(25):
                    tank.bubbles.append(Bubble(random.uniform(0, tank.W), tank.sand - 1, big=True))
            if "n" in key or "N" in key:
                tank.night = not tank.night
    except KeyboardInterrupt:
        pass
    finally:
        restore()
        sys.stdout.write("\x1b[0m\x1b[?25h\x1b[?1049l")
        sys.stdout.flush()


if __name__ == "__main__":
    main()
