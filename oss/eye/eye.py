#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
eye.py — живой ASCII-глаз для терминала macOS и Windows.

Следит за курсором мыши по всему экрану, моргает, засыпает,
если мышь долго не двигается, и вздрагивает, когда вы возвращаетесь.

Запуск:   python3 eye.py        (Windows: py eye.py, лучше в Windows Terminal)
Клавиши:  q / Esc — выход   пробел — моргнуть   c — сменить цвет радужки
"""
import ctypes
import math
import os
import random
import shutil
import sys
import time

IS_WIN = sys.platform == "win32"
if IS_WIN:
    import ctypes.wintypes
else:
    import select

# ─────────────────────────── мышь (CoreGraphics через ctypes) ───────────────────────────


class CGPoint(ctypes.Structure):
    _fields_ = [("x", ctypes.c_double), ("y", ctypes.c_double)]


class CGSize(ctypes.Structure):
    _fields_ = [("w", ctypes.c_double), ("h", ctypes.c_double)]


class CGRect(ctypes.Structure):
    _fields_ = [("origin", CGPoint), ("size", CGSize)]


class Mouse:
    """Глобальная позиция курсора. Никаких разрешений не требует."""

    def __init__(self):
        self.ok = False
        if IS_WIN:
            try:
                self.u32 = ctypes.windll.user32
                self.ok = True
            except (OSError, AttributeError):
                pass
            return
        try:
            cg = ctypes.cdll.LoadLibrary(
                "/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices")
            cg.CGEventCreate.restype = ctypes.c_void_p
            cg.CGEventCreate.argtypes = [ctypes.c_void_p]
            cg.CGEventGetLocation.restype = CGPoint
            cg.CGEventGetLocation.argtypes = [ctypes.c_void_p]
            cg.CFRelease.argtypes = [ctypes.c_void_p]
            cg.CGMainDisplayID.restype = ctypes.c_uint32
            cg.CGDisplayBounds.restype = CGRect
            cg.CGDisplayBounds.argtypes = [ctypes.c_uint32]
            self.cg = cg
            self.ok = True
        except (OSError, AttributeError):
            pass

    def pos(self):
        if IS_WIN:
            p = ctypes.wintypes.POINT()
            self.u32.GetCursorPos(ctypes.byref(p))
            return float(p.x), float(p.y)
        ev = self.cg.CGEventCreate(None)
        p = self.cg.CGEventGetLocation(ev)
        self.cg.CFRelease(ev)
        return p.x, p.y

    def screen(self):
        if IS_WIN:
            # SM_XVIRTUALSCREEN=76, SM_YVIRTUALSCREEN=77, SM_CXVIRTUALSCREEN=78, SM_CYVIRTUALSCREEN=79
            g = self.u32.GetSystemMetrics
            return float(g(76)), float(g(77)), float(g(78) or 1920), float(g(79) or 1080)
        r = self.cg.CGDisplayBounds(self.cg.CGMainDisplayID())
        return r.origin.x, r.origin.y, r.size.w, r.size.h


# ─────────────────────────────────── цвет ───────────────────────────────────

TRUECOLOR = (os.environ.get("COLORTERM", "") in ("truecolor", "24bit")
             or os.environ.get("TERM_PROGRAM", "") in ("iTerm.app", "WezTerm", "ghostty", "vscode")
             or (IS_WIN and bool(os.environ.get("WT_SESSION"))))
if "--truecolor" in sys.argv:
    TRUECOLOR = True
if "--256" in sys.argv:
    TRUECOLOR = False

_code_cache = {}


def _to256(r, g, b):
    if abs(r - g) < 12 and abs(g - b) < 12:
        if r < 8:
            return 16
        if r > 246:
            return 231
        return 232 + int(round((r - 8) / 238 * 23))
    return 16 + 36 * int(round(r / 255 * 5)) + 6 * int(round(g / 255 * 5)) + int(round(b / 255 * 5))


def color_code(rgb):
    code = _code_cache.get(rgb)
    if code is None:
        r, g, b = rgb
        if TRUECOLOR:
            code = "\x1b[38;2;%d;%d;%dm" % (r, g, b)
        else:
            code = "\x1b[38;5;%dm" % _to256(r, g, b)
        _code_cache[rgb] = code
    return code


def clamp(v, a=0.0, b=1.0):
    return a if v < a else b if v > b else v


def smooth(t):
    t = clamp(t)
    return t * t * (3 - 2 * t)


def mix(c1, c2, t):
    t = clamp(t)
    return (c1[0] + (c2[0] - c1[0]) * t,
            c1[1] + (c2[1] - c1[1]) * t,
            c1[2] + (c2[2] - c1[2]) * t)


def shade(c, k):
    # квантуем, чтобы реже переключать цвет в выводе
    return (int(clamp(c[0] * k, 0, 255)) & ~3,
            int(clamp(c[1] * k, 0, 255)) & ~3,
            int(clamp(c[2] * k, 0, 255)) & ~3)


def hash2(i, j):
    n = math.sin(i * 12.9898 + j * 78.233) * 43758.5453
    return n - math.floor(n)


PALETTES = [
    ("изумруд", [(250, 200, 90), (70, 180, 120), (20, 85, 70)]),
    ("лёд",     [(210, 235, 255), (70, 145, 225), (20, 45, 120)]),
    ("янтарь",  [(255, 210, 100), (200, 115, 40), (90, 40, 15)]),
    ("фиалка",  [(245, 190, 255), (155, 85, 215), (55, 20, 100)]),
    ("демон",   [(255, 235, 130), (235, 60, 30), (100, 8, 8)]),
]

RAMP = " .:-=+*#%@"
SCLERA = (238, 234, 228)
SCLERA_PINK = (240, 185, 180)
VEIN = (215, 85, 85)
SKIN = (230, 180, 155)
LASH = (165, 130, 120)
CREASE = (140, 105, 95)
BROW = (150, 108, 85)
PUPIL = (22, 20, 26)
WHITE = (255, 255, 255)


def ramp(b):
    return RAMP[int(clamp(b) * (len(RAMP) - 1) + 0.5)]


# ─────────────────────────────── геометрия глаза ───────────────────────────────

ASP = 2.05      # высота символа / ширина символа
YOFF = -0.23    # какая «y» глаза приходится на центр экрана
IRIS_R = 0.36


def lids(x, o, gy):
    """Верхнее и нижнее веко в точке x при открытости o (0…1+)."""
    k = max(0.0, 1 - x * x)
    up_open = -(0.50 - 0.30 * gy) * (k ** 0.85) * (1 + 0.10 * x)
    lo_open = 0.36 * (k ** 1.15) * (1 - 0.08 * x)
    closed = 0.10 * k
    up = closed + (up_open - closed) * o
    lo = closed + (lo_open - closed) * min(1.0, clamp(o) ** 0.35)
    return up, lo, up_open


rng = random.Random(7)
VEINS = []
for side in (-1, 1):
    for _ in range(2):
        VEINS.append((side,
                      rng.uniform(0.92, 0.98),            # откуда
                      rng.uniform(0.50, 0.66),            # докуда
                      rng.uniform(-0.12, 0.18),           # y0
                      rng.uniform(0.03, 0.07),            # амплитуда
                      rng.uniform(9, 16),                 # частота
                      rng.uniform(0, 6.28)))              # фаза


def render(W, H, st):
    rows = H - 1
    chars = [[" "] * W for _ in range(rows)]
    cols = [[None] * W for _ in range(rows)]
    if W < 24 or rows < 8:
        msg = "окно маловато :)"
        r = rows // 2
        for i, ch in enumerate(msg[:W]):
            chars[max(r, 0)][i] = ch
            cols[max(r, 0)][i] = WHITE
        return chars, cols

    s = min((W - 2) / 2.12, (rows - 1) * ASP / 1.34, 80.0)
    cx = (W - 1) / 2.0
    cy = (rows - 1) / 2.0

    def to_row(y):
        return cy + (y - YOFF) * s / ASP

    def to_y(r):
        return (r - cy) * ASP / s + YOFF

    def put(r, c, ch, col):
        if 0 <= r < rows and 0 <= c < W:
            chars[r][c] = ch
            cols[r][c] = col

    o, gx, gy = st["o"], st["gx"], st["gy"]
    pr = 0.14 * st["dil"]
    iris = PALETTES[st["pal"]][1]

    c0 = max(0, int(cx - 1.08 * s))
    c1 = min(W - 1, int(cx + 1.08 * s) + 1)

    # ── брови ──
    for c in range(c0, c1 + 1):
        x = (c - cx) / s
        if not (-0.95 < x < 0.98):
            continue
        yb = -0.80 + 0.22 * x * x - 0.05 * x + st["brow"]
        th = max(0.02, 0.025 + 0.05 * (1 - ((x + 0.2) / 1.1) ** 2))
        rb = to_row(yb)
        half = th * s / ASP
        for r in range(int(math.floor(rb - half + 0.5)), int(math.floor(rb + half + 0.5)) + 1):
            d = 1 - abs(r - rb) / max(half, 0.5)
            if d <= 0:
                continue
            n = hash2(c, r)
            ch = "~=#"[min(2, int(d * 2.2 + n * 0.6))] if half > 0.7 else "~"
            put(r, c, ch, shade(BROW, 0.75 + 0.35 * d))

    # ── линии век по колонкам ──
    upper = {}
    lower = {}
    for c in range(c0, c1 + 1):
        x = (c - cx) / s
        if abs(x) >= 1:
            continue
        up, lo, upo = lids(x, o, gy)
        xl, xr = max(-0.9999, x - 0.5 / s), min(0.9999, x + 0.5 / s)
        ul, ll, _ = lids(xl, o, gy)
        ur, lr, _ = lids(xr, o, gy)
        upper[c] = (to_row(up), to_row(ul), to_row(ur))
        lower[c] = (to_row(lo), to_row(ll), to_row(lr))

        # складка века (не двигается при моргании)
        k = 1 - x * x
        if abs(x) < 0.72:
            rcr = to_row(upo - 0.10 * k ** 0.6)
            ir = int(math.floor(rcr + 0.5))
            frac = rcr + 0.5 - ir
            if ir < int(math.floor(to_row(up) + 0.5)) - 1:
                put(ir, c, "¯" if frac < 0.34 else "-" if frac < 0.67 else "_",
                    shade(CREASE, 0.6 + 0.4 * k))

    # ── глазное яблоко ──
    hx1, hy1 = gx - 0.12, gy - 0.11
    hx2, hy2 = gx + 0.10, gy + 0.09
    for c, (ru, _, _) in upper.items():
        rl = lower[c][0]
        iu = int(math.floor(ru + 0.5))
        il = int(math.floor(rl + 0.5))
        if il - iu < 2:
            continue
        x = (c - cx) / s
        ax = abs(x)
        span = max(rl - ru, 1e-6)
        for r in range(max(0, iu + 1), min(rows, il)):
            y = to_y(r)
            v = (r - ru) / span
            light = (0.50 + 0.50 * smooth(v / 0.5)) * (1 - 0.35 * ax ** 3)
            dx, dy = x - gx, y - gy
            d = math.hypot(dx, dy)

            if math.hypot(x - hx1, y - hy1) < 0.065:
                put(r, c, "@", WHITE)
            elif math.hypot(x - hx2, y - hy2) < 0.035:
                put(r, c, "o", (235, 240, 255))
            elif d < pr:
                edge = d / pr
                put(r, c, "%" if edge > 0.85 else "#", shade(PUPIL, 1.0 + 0.8 * edge))
            elif d < IRIS_R:
                t = (d - pr) / (IRIS_R - pr)
                a = math.atan2(dy, dx)
                fiber = 0.5 + 0.5 * math.sin(a * 23 + 3 * math.sin(a * 5) + t * 5)
                b = 0.40 + 0.40 * fiber
                b += 0.25 * math.exp(-((t - 0.28) / 0.08) ** 2)     # воротничок
                if t > 0.84:
                    b *= 0.55                                         # лимбальное кольцо
                colr = mix(iris[0], iris[1], t / 0.4) if t < 0.4 else mix(iris[1], iris[2], (t - 0.4) / 0.6)
                k = light * (0.75 + 0.45 * fiber) * (0.6 if t > 0.84 else 1.0)
                put(r, c, ramp(b * light + 0.08), shade(colr, k))
            else:
                # склера
                vein = False
                for side, xs, xe, y0, amp, fr, ph in VEINS:
                    if side * x > xe and side * x < xs:
                        vy = y0 + amp * math.sin(fr * x + ph) - 0.05 * (side * x - xe)
                        if abs(to_row(vy) - r) < 0.5 and hash2(c, r) < 0.8:
                            fade = (side * x - xe) / (xs - xe)
                            if hash2(c, 3) < 0.35 + 0.65 * fade:
                                vein = True
                                break
                if vein:
                    put(r, c, "~", shade(VEIN, 0.6 + 0.4 * light))
                    continue
                b = 0.5 * light
                if d < IRIS_R + 0.05:
                    b *= 0.82
                col = mix(SCLERA, SCLERA_PINK, ax ** 2.2)
                put(r, c, ramp(b), shade(col, 0.55 + 0.45 * light))

    # ── контуры век ──
    def draw_line(data, col):
        for c, (rc, ra, rb) in data.items():
            lo_r = min(ra, rb, rc)
            hi_r = max(ra, rb, rc)
            i0 = int(math.floor(lo_r + 0.5))
            i1 = int(math.floor(hi_r + 0.5))
            if i0 == i1:
                frac = rc + 0.5 - i0
                ch = "¯" if frac < 0.34 else "-" if frac < 0.67 else "_"
                put(i0, c, ch, col)
            else:
                ch = "\\" if rb > ra else "/"
                for r in range(i0, i1 + 1):
                    put(r, c, ch, col)

    draw_line(lower, shade(SKIN, 0.85))
    draw_line(upper, shade(SKIN, 1.0))

    # ── ресницы ──
    lash_len = 1 if s < 30 else 2
    ccx = int(round(cx))
    for c, (ru, ra, rb) in upper.items():
        x = (c - cx) / s
        if not (0.12 < abs(x) < 0.78) or (c - ccx) % 4:
            continue
        iu = int(math.floor(ru + 0.5))
        n = lash_len if abs(x) < 0.55 and hash2(c, 11) > 0.3 else 1
        side = -1 if x < 0 else 1
        if o > 0.25:
            ch = "\\" if side < 0 else "/"
            for i in range(1, n + 1):
                put(iu - i, c + side * (i - 1), ch, LASH)
        else:
            ch = "/" if side < 0 else "\\"
            for i in range(1, n + 1):
                put(iu + i, c + side * (i - 1), ch, LASH)

    # ── Zzz ──
    if st["sleep"] > 0.75:
        tt = st["t"]
        for i in range(3):
            ph = (tt * 0.35 + i / 3.0) % 1.0
            zr = to_row(-0.55) - ph * (s / ASP) * 0.5
            zc = cx + s * (0.75 + 0.25 * ph) + math.sin(ph * 6 + i) * 2
            col = shade((190, 200, 255), 1.0 - ph * 0.7)
            put(int(zr), int(zc), "Z" if ph > 0.5 else "z", col)

    return chars, cols


# ─────────────────────────────────── анимация ───────────────────────────────────

def blink_factor(t, ds):
    c, hold, op = 0.07 * ds, 0.035 * ds, 0.17 * ds
    if t < c:
        return 1 - smooth(t / c)
    t -= c
    if t < hold:
        return 0.0
    t -= hold
    if t < op:
        return smooth(t / op)
    return None


def frame_bytes(chars, cols, W):
    out = []
    last = None
    for r, row in enumerate(chars):
        out.append("\x1b[%d;1H" % (r + 1))
        crow = cols[r]
        for c in range(W):
            ch = row[c]
            col = crow[c]
            if col is not None and col != last:
                out.append(color_code(col))
                last = col
            out.append(ch)
    return "".join(out)


def main():
    if "--frame" in sys.argv:          # отладка: один кадр в stdout
        W, H = shutil.get_terminal_size((120, 40))
        st = dict(o=1.0, gx=0.25, gy=-0.05, dil=1.0, pal=0, brow=0.0, sleep=0.0, t=0.0)
        chars, _ = render(W, H, st)
        print("\n".join("".join(r) for r in chars))
        return

    mouse = Mouse()
    if IS_WIN:
        import msvcrt
        k32 = ctypes.windll.kernel32
        h = k32.GetStdHandle(-11)                     # STD_OUTPUT_HANDLE
        mode = ctypes.c_uint32()
        k32.GetConsoleMode(h, ctypes.byref(mode))
        k32.SetConsoleMode(h, mode.value | 0x0004)    # ENABLE_VIRTUAL_TERMINAL_PROCESSING
        try:
            sys.stdout.reconfigure(encoding="utf-8")
        except AttributeError:
            pass
    else:
        import termios
        import tty
        fd = sys.stdin.fileno()
        old = termios.tcgetattr(fd)
        tty.setcbreak(fd)
    w = sys.stdout.write
    w("\x1b[?1049h\x1b[?25l\x1b[2J")
    sys.stdout.flush()

    st = dict(o=1.0, gx=0.0, gy=0.0, dil=1.0, pal=0, brow=0.0, sleep=0.0, t=0.0)
    now = time.monotonic()
    last_t = now
    lmx, lmy = mouse.pos() if mouse.ok else (0, 0)
    last_move = now
    startle = excite = 0.0
    jit = (0.0, 0.0)
    next_jit = now + 0.5
    blink_start = None
    double_pending = False
    next_blink = now + random.uniform(1.5, 4)
    wander = (0.0, 0.0)
    next_wander = now
    last_size = None
    FPS = 30.0

    try:
        while True:
            now = time.monotonic()
            dt = min(0.1, now - last_t)
            last_t = now
            st["t"] = now

            # ── мышь → цель взгляда ──
            if mouse.ok:
                mx, my = mouse.pos()
                sx, sy, sw, sh = mouse.screen()
                moved = math.hypot(mx - lmx, my - lmy)
                speed = moved / max(dt, 1e-3)
                lmx, lmy = mx, my
                nx = (mx - (sx + sw / 2)) / (sw / 2)
                ny = (my - (sy + sh / 2)) / (sh / 2)
            else:  # не macOS — глаз просто бродит взглядом
                if now > next_wander:
                    wander = (random.uniform(-1, 1), random.uniform(-1, 1))
                    next_wander = now + random.uniform(0.6, 2.5)
                nx, ny = wander
                moved = 1.0 if random.random() < 0.02 else 0.0
                speed = 0.0

            if moved > 0.5:
                if st["sleep"] > 0.5:
                    startle = 1.0
                last_move = now
            idle = now - last_move
            tgt_sleep = 1.0 if idle > 8 else 0.0
            rate = 0.5 if tgt_sleep > st["sleep"] else 7.0
            st["sleep"] += (tgt_sleep - st["sleep"]) * (1 - math.exp(-dt * rate))
            sleep = st["sleep"]
            startle = max(0.0, startle - dt * 1.1)
            excite = max(excite * math.exp(-dt * 1.5), min(1.0, speed / 3500.0))

            if now > next_jit:
                jit = (random.gauss(0, 0.012), random.gauss(0, 0.008))
                next_jit = now + random.uniform(0.25, 1.3)

            tgx = 0.52 * math.tanh(1.7 * nx) + jit[0]
            tgy = 0.15 * math.tanh(1.7 * ny) + jit[1] + 0.07 * sleep
            tgy = clamp(tgy, -0.17, 0.14)
            k = 1 - math.exp(-dt * 20)
            st["gx"] += (tgx - st["gx"]) * k
            st["gy"] += (tgy - st["gy"]) * k

            # ── зрачок ──
            st["dil"] = (1.0 + 0.05 * math.sin(now * 1.1) + 0.03 * math.sin(now * 2.7 + 1)
                         + 0.18 * sleep + 0.22 * excite - 0.30 * startle)

            # ── моргание ──
            bf = 1.0
            ds = 1.0 + 1.2 * sleep
            if blink_start is None and now >= next_blink:
                blink_start = now
                double_pending = random.random() < 0.18
            if blink_start is not None:
                f = blink_factor(now - blink_start, ds)
                if f is None:
                    if double_pending:
                        blink_start = now + 0.06
                        double_pending = False
                    else:
                        blink_start = None
                        next_blink = now + random.uniform(2.0, 6.0) * (1 + sleep)
                else:
                    bf = f if now >= blink_start else 1.0

            base = 1.0 - 0.62 * sleep + 0.12 * startle
            if sleep > 0.3:
                base -= 0.18 * sleep * (0.5 + 0.5 * math.sin(now * 0.9))
            st["o"] = clamp(base * bf, 0.0, 1.12)
            st["brow"] = -0.07 * startle + 0.05 * sleep - 0.03 * excite

            # ── отрисовка ──
            W, H = shutil.get_terminal_size((80, 24))
            if (W, H) != last_size:
                w("\x1b[2J")
                last_size = (W, H)
            chars, cols = render(W, H, st)
            frame = frame_bytes(chars, cols, W)
            status = "  q — выход   пробел — моргнуть   c — цвет: %s" % PALETTES[st["pal"]][0]
            if not mouse.ok:
                status += "   (мышь недоступна — режим блуждания)"
            frame += "\x1b[%d;1H%s%s\x1b[K\x1b[0m" % (H, color_code((110, 110, 120)), status[:W - 1])
            w(frame)
            sys.stdout.flush()

            # ── клавиши + пауза до следующего кадра ──
            wait = max(0.0, 1.0 / FPS - (time.monotonic() - now))
            key = ""
            if IS_WIN:
                end = time.monotonic() + wait
                while time.monotonic() < end and not msvcrt.kbhit():
                    time.sleep(0.004)
                while msvcrt.kbhit():
                    key += msvcrt.getwch()
            else:
                r, _, _ = select.select([sys.stdin], [], [], wait)
                if r:
                    key = os.read(fd, 32).decode(errors="ignore")
            if key:
                if "q" in key or "Q" in key or key == "\x1b":
                    break
                if " " in key and blink_start is None:
                    next_blink = now
                if "c" in key or "C" in key:
                    st["pal"] = (st["pal"] + 1) % len(PALETTES)
    except KeyboardInterrupt:
        pass
    finally:
        if not IS_WIN:
            termios.tcsetattr(fd, termios.TCSADRAIN, old)
        sys.stdout.write("\x1b[0m\x1b[?25h\x1b[?1049l")
        sys.stdout.flush()


if __name__ == "__main__":
    main()
