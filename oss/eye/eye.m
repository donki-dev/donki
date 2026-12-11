/*
 * eye.c — живые глаза в терминале macOS.
 *
 * Сборка:  clang -O3 -ffast-math -fobjc-arc -o eye eye.m -framework Cocoa -framework QuartzCore -framework ApplicationServices
 * Окно без ascii (реалистично):  ./eye --window   (или клавиша g в терминале)
 * Запуск:  ./eye            (./eye --256 — для терминалов без 24-битного цвета)
 *
 * Клавиши:
 *   q/Esc выход   пробел моргнуть   h подсказка
 *   c цвет радужки   x гетерохромия   s цвет кожи   m стиль отрисовки
 *   e один/два глаза   f фонарик (свет за мышкой)   t слеза
 *   1..7 эмоции: обычный, злой, удивлён, грустный, подозрительный, влюблён, сонный
 * Мышь:
 *   следит за курсором; клик — вздрагивает; правый клик — подмигивает;
 *   курсор на глазу — злится и плачет; круги мышью — гипноз и головокружение;
 *   10 секунд без движения — засыпает.
 */
#ifdef __OBJC__
#import <Cocoa/Cocoa.h>
#endif
#include <ApplicationServices/ApplicationServices.h>
#include <dispatch/dispatch.h>
#include <mach-o/dyld.h>
#include <pthread.h>
#include <spawn.h>
#include <math.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/select.h>
#include <sys/sysctl.h>
#include <termios.h>
#include <time.h>
#include <unistd.h>

/* ───────────────────────────── утилиты ───────────────────────────── */

typedef struct { float r, g, b; } col;
static inline col C3(float r, float g, float b) { col c = {r, g, b}; return c; }
static inline col cadd(col a, col b) { return C3(a.r + b.r, a.g + b.g, a.b + b.b); }
static inline col cmul(col a, float k) { return C3(a.r * k, a.g * k, a.b * k); }
static inline col cmulc(col a, col b) { return C3(a.r * b.r, a.g * b.g, a.b * b.b); }
static inline col cmix(col a, col b, float t) {
    return C3(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t);
}
static inline float clampf(float v, float a, float b) { return v < a ? a : v > b ? b : v; }
static inline float sat(float v) { return clampf(v, 0.f, 1.f); }
static inline float sstep(float a, float b, float x) {
    float t = sat((x - a) / (b - a));
    return t * t * (3 - 2 * t);
}
static inline float sq(float x) { return x * x; }
static inline float mixf(float a, float b, float t) { return a + (b - a) * t; }
static inline float approach(float cur, float tgt, float rate, float dt) {
    return cur + (tgt - cur) * (1 - expf(-dt * rate));
}

static double now_s(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec + ts.tv_nsec * 1e-9;
}

static unsigned rng_state = 12345u;
static float frand(void) {
    rng_state ^= rng_state << 13; rng_state ^= rng_state >> 17; rng_state ^= rng_state << 5;
    return (rng_state & 0xffffff) / 16777216.0f;
}
static float urand(void) { return (float)arc4random() / 4294967296.0f; }

static inline float hash3(int x, int y, int z) {
    unsigned h = (unsigned)x * 374761393u + (unsigned)y * 668265263u + (unsigned)z * 2246822519u;
    h = (h ^ (h >> 13)) * 1274126177u;
    h ^= h >> 16;
    return (h & 0xffffff) / 16777215.0f;
}
static float vnoise(float x, float y, float z) {
    int xi = (int)floorf(x), yi = (int)floorf(y), zi = (int)floorf(z);
    float xf = x - xi, yf = y - yi, zf = z - zi;
    float u = xf * xf * (3 - 2 * xf), v = yf * yf * (3 - 2 * yf), w = zf * zf * (3 - 2 * zf);
    float c000 = hash3(xi, yi, zi), c100 = hash3(xi + 1, yi, zi);
    float c010 = hash3(xi, yi + 1, zi), c110 = hash3(xi + 1, yi + 1, zi);
    float c001 = hash3(xi, yi, zi + 1), c101 = hash3(xi + 1, yi, zi + 1);
    float c011 = hash3(xi, yi + 1, zi + 1), c111 = hash3(xi + 1, yi + 1, zi + 1);
    float x00 = mixf(c000, c100, u), x10 = mixf(c010, c110, u);
    float x01 = mixf(c001, c101, u), x11 = mixf(c011, c111, u);
    return mixf(mixf(x00, x10, v), mixf(x01, x11, v), w);
}
static float fbm(float x, float y, float z, int oct) {
    float s = 0, a = 0.5f, n = 0;
    for (int i = 0; i < oct; i++) {
        s += a * vnoise(x, y, z);
        n += a;
        x *= 2.03f; y *= 2.03f; z *= 2.03f;
        a *= 0.5f;
    }
    return s / n;
}

/* ───────────────────────────── палитры ───────────────────────────── */

typedef struct {
    const char *name;
    col inner, mid, outer;
    int slit;
    float glow;
    int stars;
    int type;   /* 0 обычная, 1 робот, 2 дракон, 3 радуга */
} Palette;

static const Palette PAL[] = {
    {"изумруд", {0.98f, 0.78f, 0.32f}, {0.22f, 0.62f, 0.40f}, {0.05f, 0.26f, 0.22f}, 0, 0.0f, 0},
    {"лёд",     {0.88f, 0.95f, 1.00f}, {0.30f, 0.60f, 0.95f}, {0.06f, 0.17f, 0.45f}, 0, 0.0f, 0},
    {"янтарь",  {1.00f, 0.82f, 0.38f}, {0.80f, 0.45f, 0.13f}, {0.32f, 0.13f, 0.04f}, 0, 0.0f, 0},
    {"орех",    {0.85f, 0.62f, 0.25f}, {0.45f, 0.42f, 0.18f}, {0.18f, 0.20f, 0.10f}, 0, 0.0f, 0},
    {"серый",   {0.80f, 0.78f, 0.62f}, {0.52f, 0.60f, 0.66f}, {0.18f, 0.22f, 0.28f}, 0, 0.0f, 0},
    {"фиалка",  {0.98f, 0.78f, 1.00f}, {0.62f, 0.32f, 0.88f}, {0.20f, 0.06f, 0.40f}, 0, 0.0f, 0},
    {"кошка",   {0.95f, 1.00f, 0.40f}, {0.72f, 0.80f, 0.12f}, {0.28f, 0.36f, 0.04f}, 1, 0.15f, 0},
    {"демон",   {1.00f, 0.95f, 0.55f}, {0.98f, 0.25f, 0.08f}, {0.40f, 0.02f, 0.02f}, 1, 0.55f, 0},
    {"космос",  {0.95f, 0.65f, 1.00f}, {0.25f, 0.30f, 0.95f}, {0.03f, 0.03f, 0.22f}, 0, 0.35f, 1},
    {"робот",   {1.00f, 0.25f, 0.15f}, {0.55f, 0.60f, 0.66f}, {0.12f, 0.14f, 0.18f}, 0, 0.25f, 0, 1},
    {"дракон",  {1.00f, 0.95f, 0.50f}, {1.00f, 0.50f, 0.05f}, {0.45f, 0.05f, 0.00f}, 1, 0.55f, 0, 2},
    {"радуга",  {1.00f, 1.00f, 1.00f}, {1.00f, 1.00f, 1.00f}, {0.20f, 0.20f, 0.20f}, 0, 0.12f, 0, 3},
};

static col hsv(float h, float s, float v) {
    h = h - floorf(h);
    float r = sat(fabsf(h * 6 - 3) - 1), g = sat(2 - fabsf(h * 6 - 2)), b = sat(2 - fabsf(h * 6 - 4));
    return cmul(cmix(C3(1, 1, 1), C3(r, g, b), s), v);
}
#define NPAL ((int)(sizeof(PAL) / sizeof(PAL[0])))

typedef struct { const char *name; col skin; col brow; } SkinTone;
static const SkinTone SKIN[] = {
    {"светлая",  {0.90f, 0.70f, 0.60f}, {0.30f, 0.20f, 0.14f}},
    {"средняя",  {0.78f, 0.55f, 0.46f}, {0.20f, 0.13f, 0.10f}},
    {"оливковая",{0.66f, 0.48f, 0.34f}, {0.14f, 0.10f, 0.07f}},
    {"тёмная",   {0.42f, 0.28f, 0.21f}, {0.07f, 0.05f, 0.04f}},
    {"бледная",  {0.92f, 0.82f, 0.80f}, {0.55f, 0.42f, 0.30f}},
    {"орк",      {0.42f, 0.60f, 0.36f}, {0.10f, 0.12f, 0.06f}},
};
#define NSKIN ((int)(sizeof(SKIN) / sizeof(SKIN[0])))

typedef struct {
    const char *name;
    float browIn, browOut, squint, wide, droop, dil, love, blush, gazeDown, pain, fear;
} Emotion;
static const Emotion EMO[] = {
    {"обычный",        0.00f,  0.00f, 0.00f, 0.00f, 0.00f,  0.00f, 0, 0, 0.00f},
    {"злой",           0.12f, -0.05f, 0.50f, 0.00f, 0.22f, -0.22f, 0, 0, 0.00f},
    {"удивлён",       -0.14f, -0.12f, 0.00f, 1.00f, 0.00f, -0.25f, 0, 0, 0.00f},
    {"грустный",      -0.13f,  0.08f, 0.10f, 0.00f, 0.32f,  0.10f, 0, 0, 0.10f},
    {"подозрительный", 0.07f,  0.05f, 0.70f, 0.00f, 0.30f, -0.10f, 0, 0, 0.00f},
    {"влюблён",       -0.06f, -0.04f, 0.15f, 0.25f, 0.00f,  0.35f, 1, 1, 0.00f},
    {"сонный",         0.00f,  0.04f, 0.10f, 0.00f, 0.58f,  0.20f, 0, 0, 0.06f},
    {"больно",         0.16f,  0.10f, 0.55f, 0.00f, 0.12f, -0.30f, 0, 0, 0.04f, 1, 0},
    {"страшно",       -0.17f, -0.07f, 0.00f, 1.00f, 0.00f,  0.45f, 0, 0, 0.00f, 0, 1},
};
#define NEMO ((int)(sizeof(EMO) / sizeof(EMO[0])))

static const char *MAKEUPNAME[] = {"нет", "дымчатый", "золото", "неон", "готика", "пастель"};
#define NMAKEUP 6

/* ───────────────────────────── состояние ───────────────────────────── */

typedef struct {
    float o, yaw, pitch;
    int pal;
    float lx, ly, lz;
    float spu, spv;
    float ru, rv;
    float dil, squint, wide, droop, browIn, browOut;
    float sleep, fatigue, dizzy, love, blush, flash;
    float pain, burst, fear, sweat;
    int skin;
    int makeup;
    double t;
} State;

/* ───────────────────────────── геометрия ───────────────────────────── */

static inline float corner_y(float u) { return 0.05f + (-0.045f - 0.05f) * (u + 1) * 0.5f; }

static void lids(float u, const State *s, float *up, float *lo) {
    float k = 1 - u * u;
    if (k < 0) k = 0;
    float yc = corner_y(u);
    float Hu = 0.56f * (1 - 0.95f * s->pitch) * (1 - 0.28f * s->squint) * (1 + 0.14f * s->wide)
               * (1 - 0.38f * s->droop);
    float up_open = yc - Hu * powf(k, 0.78f) * (1 + 0.12f * u);
    float Hl = 0.30f * (1 - 0.5f * s->squint) * (1 + 0.8f * fmaxf(0, s->pitch)) * (1 + 0.1f * s->wide);
    float lo_open = yc + Hl * powf(k, 1.15f) * (1 - 0.12f * u);
    float cl = yc + 0.21f * powf(k, 1.1f);
    if (cl > lo_open) cl = lo_open;
    float o = s->o;
    *up = cl + (up_open - cl) * o;
    *lo = cl + (lo_open - cl) * powf(sat(o), 0.3f);
}

static inline float crease_y(float u, const State *s) {
    float k = fmaxf(0, 1 - u * u);
    return corner_y(u) - 0.56f * (1 - 0.4f * s->pitch) * (1 + 0.08f * s->wide) * powf(k, 0.78f) * (1 + 0.12f * u)
           - 0.15f * powf(k, 0.55f);
}

static inline float brow_y(float u, const State *s) {
    float y = -0.86f + 0.16f * sq(u - 0.12f);
    if (u > 0.55f) y += 0.35f * sq(u - 0.55f);
    float w = sat((u + 1.0f) * 0.5f);
    return y + mixf(s->browIn, s->browOut, w);
}

/* ───────────────────────────── буфер кадра и вид ───────────────────────────── */

static int TW, TH;
static int SW, SH;
static float *FB;
static float PA;
static float VMID = -0.17f;
static int TWO_EYES = 0;

static float S, OX, OY, MIR = 1;
static int VX0, VX1;
static float VIGX = 1.55f;
static float UOFF = 0;  /* смещение глаза от центра экрана (в единицах мира) */

static inline void world_to_sp(float u, float v, float *x, float *y) {
    *x = MIR * u * S + OX - 0.5f;
    *y = (v - VMID) * S / PA + OY - 0.5f;
}

static __thread int CLIP0 = 0, CLIP1 = 1 << 30;
static void stamp(float x, float y, float r, col c, float a) {
    int x0 = (int)floorf(x - r - 1), x1 = (int)ceilf(x + r + 1);
    int y0 = (int)floorf(y - r / PA - 1), y1 = (int)ceilf(y + r / PA + 1);
    if (y1 < CLIP0 || y0 >= CLIP1) return;
    if (x0 < VX0) x0 = VX0;
    if (y0 < CLIP0) y0 = CLIP0;
    if (y0 < 0) y0 = 0;
    if (x1 >= VX1) x1 = VX1 - 1;
    if (y1 >= CLIP1) y1 = CLIP1 - 1;
    if (y1 >= SH) y1 = SH - 1;
    for (int j = y0; j <= y1; j++)
        for (int i = x0; i <= x1; i++) {
            float d = sqrtf(sq(i - x) + sq((j - y) * PA));
            float cov = sat(r + 0.5f - d) * a;
            if (cov <= 0) continue;
            float *p = FB + 3 * (j * SW + i);
            p[0] += (c.r - p[0]) * cov;
            p[1] += (c.g - p[1]) * cov;
            p[2] += (c.b - p[2]) * cov;
        }
}

static void stamp_drop(float u, float v, float r, float a) {
    float x, y;
    world_to_sp(u, v, &x, &y);
    float R = r * S;
    int x0 = (int)floorf(x - R - 2), x1 = (int)ceilf(x + R + 2);
    int y0 = (int)floorf(y - R * 1.7f / PA - 2), y1 = (int)ceilf(y + R / PA + 2);
    if (x0 < VX0) x0 = VX0;
    if (y0 < 0) y0 = 0;
    if (x1 >= VX1) x1 = VX1 - 1;
    if (y1 >= SH) y1 = SH - 1;
    for (int j = y0; j <= y1; j++)
        for (int i = x0; i <= x1; i++) {
            float dx = (i - x) / R, dy = (j - y) * PA / R;
            float dyy = dy < 0 ? dy / 1.6f : dy;
            float d = sqrtf(dx * dx + dyy * dyy);
            float cov = sat((1 - d) * R + 0.5f) * a;
            if (cov <= 0) continue;
            float *p = FB + 3 * (j * SW + i);
            float edge = sstep(0.55f, 1.0f, d);
            float spec = expf(-(sq(dx + 0.35f) + sq(dy + 0.35f)) / 0.04f);
            for (int k = 0; k < 3; k++) {
                float base = p[k];
                float nv = base * (0.85f - 0.35f * edge) + 0.10f + 0.9f * spec + 0.12f * (dy > 0.3f ? dy : 0);
                p[k] += (nv - base) * cov;
            }
        }
}

static void stroke(float u0, float v0, float u1, float v1, float u2, float v2,
                   float w0, float w1, col c, float a) {
    float x0, y0, x1, y1, x2, y2;
    world_to_sp(u0, v0, &x0, &y0);
    world_to_sp(u1, v1, &x1, &y1);
    world_to_sp(u2, v2, &x2, &y2);
    {
        float rm = (fmaxf(w0, w1) * S + 2) / PA;
        float ymin = fminf(y0, fminf(y1, y2)) - rm, ymax = fmaxf(y0, fmaxf(y1, y2)) + rm;
        if (ymax < CLIP0 || ymin >= CLIP1) return;
    }
    float len = sqrtf(sq(x1 - x0) + sq(y1 - y0)) + sqrtf(sq(x2 - x1) + sq(y2 - y1));
    int n = (int)(len / 0.45f) + 2;
    for (int i = 0; i <= n; i++) {
        float t = (float)i / n, it = 1 - t;
        float x = it * it * x0 + 2 * it * t * x1 + t * t * x2;
        float y = it * it * y0 + 2 * it * t * y1 + t * t * y2;
        float r = mixf(w0, w1, t) * S;
        if (r < 0.35f) r = 0.35f;
        stamp(x, y, r, c, a * (1 - 0.35f * t));
    }
}

/* ───────────────────────────── волоски ───────────────────────────── */

#define NLASH 74
#define NLOW 34
#define NBROW 700
typedef struct { float u, len, lean, curl, w, ph; } Lash;
typedef struct { float s, off, ang, len, a, shade; } Hair;
static Lash LASH[NLASH], LOWL[NLOW];
static Hair BROWH[NBROW];

static void init_hair(void) {
    rng_state = 9001u;
    for (int i = 0; i < NLASH; i++) {
        float q = (i + 0.2f + 0.6f * frand()) / NLASH;
        float u = -0.86f + 1.82f * powf(q, 0.9f);
        float bell = expf(-sq((u - 0.35f) / 0.55f));
        LASH[i].u = u;
        LASH[i].len = (0.05f + 0.15f * bell) * (0.6f + 0.7f * frand()) * (0.55f + 0.45f * sat(u + 1.0f));
        LASH[i].lean = 1.15f * u + 0.10f + 0.12f * sinf(i * 1.7f) + 0.15f * (frand() - 0.5f);
        LASH[i].curl = 0.6f + 0.6f * frand();
        LASH[i].w = 0.0075f + 0.004f * frand();
        LASH[i].ph = frand() * 6.28f;
    }
    for (int i = 0; i < NLOW; i++) {
        float u = -0.62f + 1.55f * (i + frand()) / NLOW;
        LOWL[i].u = u;
        LOWL[i].len = (0.03f + 0.04f * frand()) * (0.6f + 0.6f * sat(u + 0.6f));
        LOWL[i].lean = 0.7f * u + 0.2f * (frand() - 0.5f);
        LOWL[i].curl = 0.3f * frand();
        LOWL[i].w = 0.004f + 0.002f * frand();
    }
    for (int i = 0; i < NBROW; i++) {
        float s = powf(frand(), 0.85f);
        BROWH[i].s = s;
        BROWH[i].off = (frand() * 2 - 1);
        BROWH[i].ang = mixf(-1.35f, -0.22f, sstep(0.0f, 0.65f, s)) + 0.22f * (frand() - 0.5f);
        BROWH[i].len = (0.045f + 0.05f * frand()) * (1.1f - 0.4f * s);
        BROWH[i].a = 0.45f + 0.45f * frand();
        BROWH[i].shade = 0.7f + 0.6f * frand();
    }
}

static void draw_hair(const State *s) {
    col browc = SKIN[s->skin].brow;
    for (int i = 0; i < NBROW; i++) {
        Hair *h = &BROWH[i];
        float u = -1.02f + 2.08f * h->s;
        float th = 0.028f + 0.055f * powf(1 - h->s, 0.8f);
        float v = brow_y(u, s) + h->off * th;
        float slope = (brow_y(u + 0.02f, s) - brow_y(u - 0.02f, s)) / 0.04f;
        float a = h->ang + 0.6f * atanf(slope) * (1 - h->s * 0.3f);
        float du = cosf(a) * h->len, dv = sinf(a) * h->len;
        col c = cmul(browc, h->shade);
        stroke(u, v, u + du * 0.5f, v + dv * 0.5f - 0.004f, u + du, v + dv, 0.0055f, 0.0025f, c, h->a);
    }
    float f = sstep(0.12f, 0.5f, s->o) * 2 - 1;
    float sway = 0.02f * sinf((float)s->t * 1.3f);
    for (int i = 0; i < NLASH; i++) {
        Lash *l = &LASH[i];
        float u = l->u, up, lo, up2, lo2;
        lids(u, s, &up, &lo);
        lids(u + 0.01f, s, &up2, &lo2);
        float slope = (up2 - up) / 0.01f;
        float nx = slope, ny = -1, nl = sqrtf(nx * nx + ny * ny);
        nx /= nl; ny /= nl;
        float a0 = atan2f(ny, nx);
        float lean = l->lean + sway * sinf(l->ph + (float)s->t * 0.7f);
        float a1 = a0 + lean * 1.1f, a2 = a0 + lean * 0.25f - 0.15f * lean * l->curl;
        float L = l->len * (0.55f + 0.45f * fabsf(f)) * (s->makeup ? 1.3f : 1.0f);
        float p1u = u + cosf(a1) * L * 0.55f, p1v = up + sinf(a1) * L * 0.55f;
        float p2u = p1u + cosf(a2) * L * 0.5f * l->curl + cosf(a1) * L * 0.2f;
        float p2v = p1v + sinf(a2) * L * 0.55f;
        p1v = up + (p1v - up) * f;
        p2v = up + (p2v - up) * f;
        stroke(u, up - 0.004f, p1u, p1v, p2u, p2v, l->w * (s->makeup ? 1.3f : 1.0f), 0.0018f, s->makeup ? C3(0.02f, 0.015f, 0.02f) : C3(0.06f, 0.045f, 0.045f), 0.95f);
    }
    if (s->o > 0.25f)
        for (int i = 0; i < NLOW; i++) {
            Lash *l = &LOWL[i];
            float u = l->u, up, lo, up2, lo2;
            lids(u, s, &up, &lo);
            lids(u + 0.01f, s, &up2, &lo2);
            float slope = (lo2 - lo) / 0.01f;
            float nx = -slope, ny = 1, nl = sqrtf(nx * nx + ny * ny);
            nx /= nl; ny /= nl;
            float a0 = atan2f(ny, nx) - l->lean;
            float L = l->len;
            float r0 = lo + 0.018f;
            stroke(u, r0, u + cosf(a0) * L * 0.5f, r0 + sinf(a0) * L * 0.5f,
                   u + cosf(a0 - l->curl) * L, r0 + sinf(a0 - l->curl) * L,
                   l->w, 0.0015f, C3(0.22f, 0.16f, 0.15f), 0.7f);
        }
}

/* ───────────────────────────── слёзы ───────────────────────────── */

#define NTEAR 6
typedef struct { int on, eye; float u, v0, v, vel, age, wob; } Tear;
static Tear TEARS[NTEAR];

static void spawn_tear(int eye, const State *s) {
    for (int i = 0; i < NTEAR; i++)
        if (!TEARS[i].on) {
            Tear *t = &TEARS[i];
            float up, lo;
            t->on = 1;
            t->eye = eye;
            t->u = -0.78f + 0.5f * urand();
            lids(t->u, s, &up, &lo);
            t->v0 = t->v = lo + 0.012f;
            t->vel = 0;
            t->age = 0;
            t->wob = urand() * 6.28f;
            return;
        }
}

static void update_tears(float dt) {
    for (int i = 0; i < NTEAR; i++) {
        Tear *t = &TEARS[i];
        if (!t->on) continue;
        t->age += dt;
        if (t->age > 0.9f) {
            t->vel = fminf(t->vel + dt * 0.9f, 0.55f);
            t->v += t->vel * dt;
            t->u += 0.02f * sinf(t->age * 3 + t->wob) * dt;
        }
        if (t->v > 2.0f) t->on = 0;
    }
}

static void draw_tears(int eye) {
    for (int i = 0; i < NTEAR; i++) {
        Tear *t = &TEARS[i];
        if (!t->on || t->eye != eye) continue;
        float grow = sat(t->age / 0.9f);
        float r = 0.018f + 0.022f * grow;
        if (t->v > t->v0 + 0.02f) {
            int n = (int)((t->v - t->v0) / 0.01f);
            for (int k = 0; k < n; k++) {
                float vv = t->v0 + (t->v - t->v0) * k / n;
                float x, y;
                world_to_sp(t->u, vv, &x, &y);
                stamp(x, y, fmaxf(0.4f, 0.008f * S), C3(1, 0.97f, 0.97f), 0.05f);
            }
        }
        stamp_drop(t->u, t->v, r, 0.9f);
    }
}

/* ───────────────────────────── шейдинг ───────────────────────────── */

static float spot_light(float u, float v, const State *s) {
    if (s->flash <= 0.001f) return 1;
    float sp = expf(-(sq(u - s->spu) + sq(v - s->spv)) / 0.55f);
    return mixf(1, 0.22f + 1.15f * sp, s->flash);
}

static col shade_skin(float u, float v, float up, float lo, const State *s) {
    float ax = fabsf(u);
    col base = SKIN[s->skin].skin;
    float pores = 0.06f * (vnoise(u * 70, v * 70, 1.7f) - 0.5f) + 0.08f * (vnoise(u * 12, v * 12, 4.1f) - 0.5f);
    float light = 1.0f + (TWO_EYES ? 0.08f : 0.13f) * ((u + MIR * UOFF) * s->lx + v * s->ly) / 0.75f;
    float cy = crease_y(u, s);
    float inside_x = ax < 1 ? 1.f : 0.f;

    float de = sqrtf(sq(u / 1.12f) + sq((v + 0.06f) / 0.62f));
    light *= 0.72f + 0.28f * sstep(0.85f, 1.35f, de);

    if (inside_x > 0 && v < up && v > cy - 0.02f) {
        float t = sat((up - v) / fmaxf(up - cy, 0.02f));
        float lw = sstep(1.0f, 0.75f, ax);
        light *= 1 + lw * (-0.18f + 0.34f * sinf(3.14159f * sqrtf(t)) * (1 - 0.3f * ax));
    }
    light *= 1 - 0.45f * expf(-sq((v - cy) / 0.028f)) * sat(1 - ax * 1.1f);
    float by = brow_y(u, s);
    light *= 1 + 0.12f * expf(-sq((v - (by + cy) * 0.5f) / 0.12f));
    light *= 1 - 0.25f * expf(-sq((v - by) / 0.07f)) * sat(1.1f - ax);
    {
        float lw = sstep(1.05f, 0.7f, ax);
        float lov = inside_x > 0 ? lo : corner_y(u);
        if (v > lov) {
            float t = (v - lov) / 0.14f;
            light *= 1 + lw * (0.16f * sinf(3.14159f * sat(t)) - 0.10f * sstep(0.0f, 0.15f, v - lov) * sstep(0.45f, 0.2f, v - lov));
            light *= 1 - 0.10f * lw * expf(-sq((v - lov - 0.24f) / 0.07f));
        }
    }
    if (u > 0.95f) {
        float wx = u - 1.06f, wy = v;
        float ang = atan2f(wy, wx), rr = sqrtf(wx * wx + wy * wy);
        float lines = sstep(0.75f, 1.0f, sinf(ang * 9 + rr * 5));
        float fan = sstep(1.0f, 0.3f, fabsf(ang));
        light *= 1 - lines * fan * 0.12f * expf(-sq((rr - 0.08f) / 0.12f)) * sat(s->squint * 1.3f) * sstep(1.0f, 1.12f, u);
    }
    if (TWO_EYES) {
        float su = MIR * u + UOFF; /* переносица посередине */
        light *= 1 + 0.10f * expf(-sq(su / 0.10f)) * sstep(-0.9f, -0.2f, v) - 0.10f * expf(-sq(su / 0.45f));
    }

    light *= spot_light(u, v, s);
    col c = cmul(base, light * (1 + pores));
    float sh = sat(1 - light);
    c = cadd(c, C3(0.07f * sh * light * 2, 0.0f, -0.02f * sh));

    float rim = expf(-sq((v - lo) / 0.07f)) * sat(1.1f - ax) * (v > lo);
    c = cmix(c, cmulc(base, C3(1.05f, 0.62f, 0.62f)), rim * 0.35f);

    if (s->makeup > 0) {
        int mk = s->makeup;
        float k = fmaxf(0, 1 - u * u);
        float amt = 0;
        col mc;
        if (inside_x > 0 && v < up) {
            float span = fmaxf(up - cy + 0.20f, 0.08f);
            float tl = sat((up - v) / span);
            amt = powf(1 - tl, 0.45f) * sat(k * 2.0f) * (0.75f + 0.45f * sstep(-0.4f, 0.9f, u));
        }
        if (u > 0.7f) {
            float ex = expf(-(sq((u - 1.04f) / 0.17f) + sq((v + 0.13f) / 0.11f)));
            amt = fmaxf(amt, ex * 0.75f);
        }
        float strength = 0.75f;
        switch (mk) {
            case 1: mc = C3(0.13f, 0.11f, 0.14f); strength = 0.85f; break;
            case 2: mc = cmix(C3(0.98f, 0.78f, 0.32f), C3(0.62f, 0.33f, 0.10f), sat((u + 0.3f) * 0.8f)); strength = 0.9f; break;
            case 3: mc = cmix(C3(1.0f, 0.15f, 0.6f), C3(0.1f, 0.85f, 1.0f), sat((u + 0.6f) * 0.7f)); strength = 0.92f; break;
            case 4: mc = cmix(C3(0.03f, 0.02f, 0.04f), C3(0.38f, 0.02f, 0.09f), sstep(0.35f, 0.9f, 1 - amt)); strength = 0.92f; break;
            default: mc = cmix(C3(0.82f, 0.62f, 0.98f), C3(1.0f, 0.70f, 0.80f), sat((u + 0.5f) * 0.8f)); strength = 0.75f; break;
        }
        c = cmix(c, cmul(mc, mixf(1.0f, light, 0.5f) * 1.1f), sat(amt * strength));
        if (mk == 2 || mk == 3 || mk == 5) {
            int gi = (int)floorf(u * 110), gj = (int)floorf(v * 110);
            float hh = hash3(gi, gj, 77);
            if (hh > 0.9f && amt > 0.2f) {
                float tw = powf(0.5f + 0.5f * sinf((float)s->t * 5 + hh * 60), 6);
                c = cadd(c, cmul(C3(1, 0.95f, 0.85f), tw * amt * 0.9f));
            }
        }
        if (mk <= 4) {
            float liner = 0;
            if (inside_x > 0) {
                float th = 0.022f + 0.03f * sstep(0.1f, 0.95f, u);
                float dm = up - v;
                liner = sstep(th, th * 0.6f, dm) * sstep(-0.004f, 0.002f, dm) * sat(k * 6 + (u > 0 ? 1.f : 0.f));
            }
            float ax0 = 0.97f, ay0 = corner_y(0.97f) - 0.02f, ax1 = 1.25f, ay1 = -0.21f;
            float px = u - ax0, py = v - ay0, bx = ax1 - ax0, byy = ay1 - ay0;
            float hh = sat((px * bx + py * byy) / (bx * bx + byy * byy));
            float dd = sqrtf(sq(px - bx * hh) + sq(py - byy * hh));
            float wt = mixf(0.032f, 0.003f, hh);
            liner = fmaxf(liner, sstep(wt, wt * 0.5f, dd) * sstep(0.88f, 0.97f, u));
            if (mk == 4 && inside_x > 0 && v > lo) liner = fmaxf(liner, sstep(0.022f, 0.01f, v - lo) * sat(k * 4));
            c = cmix(c, C3(0.02f, 0.015f, 0.02f), liner * 0.95f);
        }
    }
    if (s->pain > 0.01f) {
        float rr = expf(-sq((de - 0.95f) / 0.22f));
        c = cmix(c, cmulc(c, C3(1.25f, 0.70f, 0.70f)), rr * s->pain * 0.55f);
    }
    if (s->fear > 0.01f) {
        float g = (c.r + c.g + c.b) / 3;
        c = cmix(c, C3(g * 0.95f, g * 1.0f, g * 1.06f), s->fear * 0.35f);
        float sheen = powf(sat(vnoise(u * 18, v * 18, 3.3f) * 1.4f - 0.5f), 3) * sstep(0.9f, 1.3f, de);
        c = cadd(c, cmul(C3(1, 1, 1), sheen * s->fear * 0.12f));
    }
    if (s->blush > 0.01f) {
        float bl = expf(-(sq((u - 0.25f) / 0.6f) + sq((v - 0.52f) / 0.16f)));
        c = cmix(c, C3(0.95f, 0.42f, 0.48f), bl * s->blush * 0.45f);
    }
    if (inside_x > 0) {
        float k = 1 - u * u;
        float dm = up - v;
        if (dm > -0.002f && dm < 0.05f) {
            float m = sstep(0.045f, 0.005f, dm) * sstep(-0.003f, 0.004f, dm) * sat(k * 3);
            c = cmix(c, C3(0.10f, 0.06f, 0.06f), m * 0.9f);
        }
        float dl = v - lo;
        if (dl > -0.002f && dl < 0.03f) {
            float m = sstep(0.028f, 0.006f, dl) * sat(k * 4);
            c = cmix(c, cmulc(base, C3(1.1f, 0.65f, 0.65f)), m * 0.8f);
            c = cadd(c, cmul(C3(1, 1, 1), 0.10f * m * expf(-sq((dl - 0.012f) / 0.004f))));
        }
    }
    float r = sqrtf(sq((MIR * u + UOFF) / VIGX) + sq((v + 0.12f) / 1.05f));
    c = cmul(c, 1 - 0.94f * sstep(0.62f, 1.12f, r));
    return c;
}

static col shade_eye(float u, float v, float up, float lo, const State *s) {
    const Palette *P = &PAL[s->pal];
    float Rb = 1.08f;
    float x = u / Rb, y = (v - 0.04f) / Rb;
    float zz = 1 - x * x - y * y;
    float z = zz > 0 ? sqrtf(zz) : 0;
    float nx = x, ny = y, nz = z;

    float cyaw = cosf(s->yaw), syaw = sinf(s->yaw), cp = cosf(s->pitch), sp = sinf(s->pitch);
    float gx = syaw * cp, gy = sp, gz = cyaw * cp;
    float cth = nx * gx + ny * gy + nz * gz;
    float th = acosf(clampf(cth, -1, 1));
    const float thI = 0.37f;
    float t = th / thI;

    float diff = fmaxf(0, nx * s->lx + ny * s->ly + nz * s->lz);
    col sc = C3(0.94f, 0.91f, 0.88f);
    float per = sstep(0.5f, 1.0f, fabsf(u));
    sc = cmix(sc, C3(0.93f, 0.70f, 0.68f), sat(per * (0.55f + 0.5f * s->fatigue)));
    float vn = vnoise(nx * 6 + 3, ny * 6, nz * 6);
    float vn2 = vnoise(nx * 14, ny * 14 + 7, nz * 14);
    float ridge = 1 - fabsf(vn * 2 - 1), ridge2 = 1 - fabsf(vn2 * 2 - 1);
    float vmask = sstep(1.25f, 2.3f, t) * (0.35f + 0.65f * per);
    float vw = 0.035f + 0.03f * s->fatigue;
    float vein = (sstep(0.99f - vw, 0.99f, ridge) * 0.8f + sstep(0.995f - vw * 0.8f, 0.995f, ridge2) * 0.5f) * vmask;
    sc = cmix(sc, C3(0.80f, 0.28f, 0.28f), sat(vein) * (0.38f + 0.4f * s->fatigue));
    if (s->pain > 0.01f) {
        float P = s->pain;
        float beat = 0.85f + 0.15f * powf(0.5f + 0.5f * sinf((float)s->t * 7.5f), 6);
        /* общее покраснение белка, сильнее к краям */
        sc = cmix(sc, C3(0.92f, 0.55f, 0.52f), P * (0.25f + 0.45f * per) * beat);
        /* ветвящиеся капилляры: растут от краёв к радужке по мере боли */
        float wx = vnoise(nx * 3 + 11, ny * 3, nz * 3) - 0.5f, wy = vnoise(nx * 3, ny * 3 + 17, nz * 3) - 0.5f;
        float qx = nx + 0.35f * wx, qy = ny + 0.35f * wy, qz = nz;
        float n1 = vnoise(qx * 5 + 1, qy * 5, qz * 5), n2 = vnoise(qx * 11, qy * 11 + 3, qz * 11);
        float n3 = vnoise(qx * 23 + 9, qy * 23, qz * 23);
        float r1 = 1 - fabsf(n1 * 2 - 1), r2 = 1 - fabsf(n2 * 2 - 1), r3 = 1 - fabsf(n3 * 2 - 1);
        float reach = mixf(2.6f, 1.12f, P);               /* до куда дотянулись сосуды */
        float grow = sstep(reach, reach + 0.35f, t + 0.25f * (vnoise(nx * 9, ny * 9, 5.5f) - 0.5f));
        float thick = 0.03f + 0.05f * P;
        float cap = sstep(1 - thick, 1, r1) * 1.0f + sstep(1 - thick * 0.8f, 1, r2) * 0.8f * sat(r1 * 1.6f - 0.5f)
                  + sstep(1 - thick * 0.6f, 1, r3) * 0.55f * sat(r2 * 1.5f - 0.6f);
        cap *= grow * sstep(1.04f, 1.2f, t);
        col vc = cmix(C3(0.78f, 0.12f, 0.12f), C3(0.55f, 0.04f, 0.06f), sat(r1 * r1));
        sc = cmix(sc, vc, sat(cap * (0.55f + 0.45f * P) * beat));
        /* лопнувший сосуд — кровоизлияние пятном */
        if (s->burst > 0.01f) {
            float bx = nx + 0.62f, by = ny - 0.16f, bz = nz - 0.72f;
            float bd = sqrtf(bx * bx + by * by * 1.6f + bz * bz) + 0.12f * (vnoise(nx * 7, ny * 7, nz * 7 + 2) - 0.5f);
            float blob = sstep(0.30f * s->burst, 0.30f * s->burst - 0.10f, bd);
            float inner = 0.6f + 0.4f * vnoise(nx * 20, ny * 20, 8.0f);
            sc = cmix(sc, cmul(C3(0.72f, 0.06f, 0.07f), inner), blob * 0.92f);
        }
    }
    sc = cmul(sc, 0.66f + 0.34f * diff);
    sc = cmul(sc, 1 - 0.18f * expf(-sq((t - 1.06f) / 0.09f)));

    col c = sc;
    float pupil = 0;
    if (t < 1.03f) {
        float e1x = gz, e1y = 0, e1z = -gx;
        float l1 = sqrtf(e1x * e1x + e1z * e1z) + 1e-6f;
        e1x /= l1; e1z /= l1;
        float e2x = gy * e1z - gz * e1y, e2y = gz * e1x - gx * e1z, e2z = gx * e1y - gy * e1x;
        float a1 = nx * e1x + ny * e1y + nz * e1z;
        float a2 = nx * e2x + ny * e2y + nz * e2z;
        float phi = atan2f(a2, a1);
        float c1 = cosf(phi), s1 = sinf(phi);

        float rc = 0.43f + 0.07f * (vnoise(c1 * 3 + 5, s1 * 3, 2.0f) - 0.5f) * 2;
        float tp = 0.30f * s->dil;
        float fib = fbm(c1 * 6, s1 * 6, t * 1.4f, 4);
        float streak = vnoise(c1 * 34, s1 * 34, t * 0.9f);
        float b = 0.62f + 0.75f * (fib - 0.5f) + 0.45f * (streak - 0.5f);
        col base = t < rc ? cmix(P->inner, P->mid, sstep(tp, rc + 0.05f, t))
                          : cmix(P->mid, P->outer, sstep(rc, 1.0f, t));
        float coll = expf(-sq((t - rc) / 0.05f));
        base = cmix(base, P->inner, coll * 0.45f);
        b += coll * 0.3f;
        float cr = vnoise(c1 * 5 + 11, s1 * 5, t * 5);
        if (t > rc && t < 0.86f) b *= 1 - 0.5f * sstep(0.62f, 0.74f, cr);
        if (t > rc) b *= 1 - 0.14f * sstep(0.6f, 1.0f, sinf(t * 30 + 3 * fib));
        if (!P->stars) {
            float fr = vnoise(c1 * 9 + 31, s1 * 9, t * 9);
            float frk = sstep(0.80f, 0.86f, fr) * sstep(0.2f, 0.5f, t) * sstep(0.95f, 0.8f, t);
            base = cmix(base, C3(0.45f, 0.24f, 0.08f), frk * 0.6f);
        }
        b *= 1 - 0.78f * sstep(0.78f, 1.0f, t);
        float phiL = atan2f(-s->ly, -s->lx);
        float caus = fmaxf(0, cosf(phi - phiL)) * sstep(0.3f, 0.95f, t);
        b *= 0.8f + 0.5f * caus;
        float spiral = 0.5f + 0.5f * sinf(3 * phi + 26 * t - (float)s->t * 9);
        if (s->dizzy > 0.01f) b *= mixf(1, 0.35f + 1.0f * spiral, s->dizzy);
        col ic = cmul(base, clampf(b, 0.05f, 1.6f));
        if (P->type == 3) {
            col hc = hsv(phi / 6.28318f + t * 0.25f + (float)s->t * 0.08f, 0.8f, 1.0f);
            ic = cmul(cmix(C3(1, 1, 1), hc, sstep(0.1f, 0.5f, t)), clampf(b, 0.05f, 1.6f));
        } else if (P->type == 2) {
            float fl = fbm(c1 * 3 + 7, s1 * 3, t * 2.5f - (float)s->t * 1.2f, 3);
            float heat = sat(fl * 1.5f - 0.25f + (1 - t) * 0.5f);
            ic = cmul(cmix(P->outer, cmix(P->mid, P->inner, sstep(0.55f, 0.9f, heat)), sstep(0.1f, 0.6f, heat)),
                      (0.7f + 0.6f * heat) * (0.9f + 0.1f * sinf((float)s->t * 7)));
            ic = cmul(ic, 1 - 0.6f * sstep(0.85f, 1.0f, t));
        } else if (P->type == 1) {
            float ring = 0.55f + 0.45f * sstep(0.35f, 0.65f, fabsf(fmodf(t * 7, 1.0f) - 0.5f) * 2);
            float tick = sstep(0.8f, 1.0f, cosf(phi * 60)) * sstep(0.76f, 0.82f, t) * sstep(0.97f, 0.9f, t);
            float metal = 0.55f + 0.45f * fmaxf(0, cosf(phi - 2.2f));
            ic = cmul(P->mid, ring * metal);
            ic = cadd(ic, cmul(C3(1, 0.3f, 0.2f), tick * 0.8f * (0.7f + 0.3f * sinf((float)s->t * 3))));
            ic = cmul(ic, 1 - 0.6f * sstep(0.9f, 1.0f, t));
        }
        if (s->dizzy > 0.01f)
            ic = cmix(ic, cmix(C3(0.9f, 0.2f, 0.9f), C3(0.2f, 0.9f, 0.9f), spiral), s->dizzy * 0.35f);

        if (P->stars) {
            float st = hash3((int)(c1 * 40 + 100), (int)(s1 * 40 + 100), (int)(t * 18));
            float tw = 0.5f + 0.5f * sinf((float)s->t * 3 + st * 40);
            if (st > 0.965f && t > tp + 0.05f) ic = cadd(ic, cmul(C3(1, 0.95f, 1), 0.9f * tw));
        }

        float pa = t * c1, pb = t * s1;
        float pd;
        if (s->love > 0.5f) {
            float hx = pa / (tp * 1.15f), hy = -pb / (tp * 1.15f) + 0.25f;
            float fh = powf(hx * hx + hy * hy - 1, 3) - hx * hx * hy * hy * hy;
            pupil = sstep(0.03f, -0.03f, fh);
            pd = fh < 0 ? tp * 0.9f : tp * 1.05f;
            ic = cmix(ic, C3(0.95f, 0.35f, 0.45f), s->love * 0.35f * sstep(0.2f, 0.8f, t));
        } else if (P->type == 1) {
            float rot = s->dil * 2.5f;
            float seg = 6.28318f / 8;
            float a = fmodf(phi - rot + 62.8318f, seg) - seg * 0.5f;
            float rpoly = tp * 1.08f * cosf(seg * 0.5f) / cosf(a);
            pd = t * tp / rpoly;
            pupil = sstep(tp + 0.01f, tp - 0.01f, pd);
            float blade = sstep(0.07f, 0.0f, fabsf(sinf(4 * (phi - rot) + (t - tp) * 9))) * sstep(tp, tp + 0.02f, t) * sstep(0.62f, 0.5f, t);
            ic = cmul(ic, 1 - 0.6f * blade);
        } else if (P->slit) {
            float wx = 0.10f + 0.40f * sat(s->dil - 0.6f);
            pd = sqrtf(sq(pa / wx) + sq(pb / 1.0f)) / (0.92f / 0.30f);
            pupil = sstep(tp + 0.012f, tp - 0.012f, pd);
        } else {
            pd = t * (1 - 0.06f * (vnoise(c1 * 7, s1 * 7, 9) - 0.5f));
            pupil = sstep(tp + 0.012f, tp - 0.012f, pd);
        }
        float ruff = sstep(tp + 0.09f, tp, pd);
        ic = cmul(ic, 1 - 0.55f * ruff);
        col pc = C3(0.012f, 0.010f, 0.016f);
        if (s->love > 0.5f) pc = C3(0.55f, 0.04f, 0.10f);
        else if (P->type == 1) pc = cadd(C3(0.02f, 0.02f, 0.03f), cmul(C3(1, 0.12f, 0.06f), 0.95f * expf(-sq(pd / (tp * 0.4f))) * (0.75f + 0.25f * sinf((float)s->t * 4))));
        else if (P->glow > 0.3f) pc = cmul(P->outer, 0.25f);
        ic = cmix(ic, pc, pupil);

        float alpha = sstep(1.03f, 0.97f, t);
        c = cmix(sc, ic, alpha);
        if (P->glow > 0) c = cadd(c, cmul(P->mid, P->glow * 0.25f * alpha * (1 - pupil)));
    }

    float cu = u + 0.93f, cv = v - corner_y(-0.93f) - 0.015f;
    float car = expf(-(sq(cu / 0.07f) + sq(cv / 0.05f)));
    c = cmix(c, C3(0.85f, 0.45f, 0.45f), car * 0.85f);

    float shadow = (0.30f + 0.70f * sstep(0.0f, 0.19f, v - up)) * (0.55f + 0.45f * sstep(0.0f, 0.06f, lo - v));
    shadow *= 1 - 0.45f * powf(fabsf(u), 4);
    float glowkeep = PAL[s->pal].glow;
    float spl = spot_light(u, v, s);
    c = cmul(c, mixf(shadow, 1.0f, glowkeep * 0.5f) * mixf(spl, 1.0f, glowkeep * 0.6f));

    float wl = expf(-sq((lo - v - 0.012f) / 0.008f)) * sat((1 - u * u) * 3);
    c = cadd(c, cmul(C3(1, 0.85f, 0.82f), wl * 0.35f));

    float icx = sinf(s->yaw) * cosf(s->pitch) * Rb, icy = sinf(s->pitch) * Rb + 0.04f;
    float hcx = icx * 0.72f + s->lx * 0.24f, hcy = icy * 0.72f + s->ly * 0.22f;
    float du = u - hcx, dv = v - hcy;
    float ws = 1.0f;
    float qx = fabsf(du) - 0.058f * ws, qy = fabsf(dv) - 0.046f * ws;
    float d = sqrtf(sq(fmaxf(qx, 0)) + sq(fmaxf(qy, 0))) + fminf(fmaxf(qx, qy), 0) - 0.012f;
    float win = sstep(0.008f, -0.006f, d);
    if (fabsf(du) < 0.0065f || fabsf(dv) < 0.0065f) win *= 0.25f;
    float disc = sstep(0.05f, 0.03f, sqrtf(du * du + dv * dv)) + 0.4f * expf(-(du * du + dv * dv) / 0.012f);
    win = mixf(win, disc, s->flash);
    float tw = 0.92f + 0.08f * sinf((float)s->t * 2.3f);
    float dot = expf(-(sq(u - icx + s->lx * 0.27f) + sq(v - icy + s->ly * 0.19f)) / sq(0.022f));
    float curs = expf(-(sq(u - icx - s->ru * 0.17f) + sq(v - icy - s->rv * 0.17f)) / sq(0.011f));
    float hx = s->lx, hy = s->ly, hz = s->lz + 1;
    float hl = sqrtf(hx * hx + hy * hy + hz * hz);
    float sheen = powf(fmaxf(0, (nx * hx + ny * hy + nz * hz) / hl), 70) * 0.35f;
    float corn = sstep(1.25f, 0.9f, t);
    float env = corn * 0.07f * sstep(0.3f, -0.6f, ny);
    float love_sp = 0;
    if (s->love > 0.5f) {
        float sx = u - icx + 0.14f, sy = v - icy + 0.02f;
        love_sp = expf(-(sx * sx + sy * sy) / sq(0.02f)) * (0.6f + 0.4f * sinf((float)s->t * 5));
    }
    float spec = (win * 0.95f * tw + dot * 0.9f + curs * 0.55f * corn + sheen + env + love_sp) * (0.45f + 0.55f * shadow);
    c = cadd(c, C3(spec, spec, spec * 1.02f));
    return c;
}

static void render_rows(const State *s, int j0, int j1) {
    for (int j = j0; j < j1; j++) {
        float v = (j + 0.5f - OY) * PA / S + VMID;
        for (int i = VX0; i < VX1; i++) {
            float u = MIR * (i + 0.5f - OX) / S;
            col c;
            float up = 0, lo = -1;
            if (fabsf(u) < 1) lids(u, s, &up, &lo);
            if (fabsf(u) < 1 && v > up && v < lo)
                c = shade_eye(u, v, up, lo, s);
            else
                c = shade_skin(u, v, up, lo, s);
            float *p = FB + 3 * (j * SW + i);
            p[0] = c.r; p[1] = c.g; p[2] = c.b;
        }
    }
}

static void render_view(const State *s) {
    const int CH = 6;
    size_t n = (size_t)((SH + CH - 1) / CH);
    dispatch_apply(n, dispatch_get_global_queue(QOS_CLASS_USER_INTERACTIVE, 0), ^(size_t k) {
        int j0 = (int)k * CH, j1 = j0 + CH;
        if (j1 > SH) j1 = SH;
        render_rows(s, j0, j1);
    });
    const int NB = 16;
    int bh = (SH + NB - 1) / NB;
    dispatch_apply((size_t)NB, dispatch_get_global_queue(QOS_CLASS_USER_INTERACTIVE, 0), ^(size_t k) {
        CLIP0 = (int)k * bh; CLIP1 = CLIP0 + bh;
        draw_hair(s);
        CLIP0 = 0; CLIP1 = 1 << 30;
    });
}

static float SHAKEX = 0, SHAKEY = 0;
static void set_view(int eye) {
    OY = SH * 0.5f + SHAKEY * SH;
    if (!TWO_EYES) {
        S = fminf(SW / 2.25f, SH * PA / 1.62f);
        OX = SW * 0.5f;
        UOFF = 0;
        MIR = 1;
        VX0 = 0; VX1 = SW;
        VIGX = 1.55f;
    } else {
        S = fminf((SW * 0.5f) / 2.3f, SH * PA / 1.62f);
        VIGX = 4.9f;
        if (eye == 0) { OX = SW * 0.25f; MIR = -1; VX0 = 0; VX1 = SW / 2; }
        else          { OX = SW * 0.75f; MIR = 1;  VX0 = SW / 2; VX1 = SW; }
    }
    OX += SHAKEX * SW;
    UOFF = (OX - SW * 0.5f) / S;
}

/* ───────────────────────────── свет и погода ───────────────────────────── */

static int LIGHT = 0;
static const char *LIGHTNAME[] = {"студия", "закат", "луна", "неон", "костёр", "кино"};
#define NLIGHT 6

static void apply_light(double T) {
    if (!LIGHT) return;
    float Tq = floorf((float)T * 7) / 7;
    float fl = 0.88f + 0.08f * sinf(Tq * 13) * sinf(Tq * 7.3f) + 0.04f * sinf(Tq * 23);
    for (int j = 0; j < SH; j++) {
        float y = (float)j / SH;
        for (int i = 0; i < SW; i++) {
            float x = (float)i / SW;
            float *p = FB + 3 * (j * SW + i);
            col c = C3(p[0], p[1], p[2]);
            float L = 0.2126f * c.r + 0.7152f * c.g + 0.0722f * c.b;
            switch (LIGHT) {
            case 1: c = cmulc(c, C3(1.10f, 0.80f, 0.58f)); c = cadd(c, cmul(C3(0.28f, 0.11f, 0.02f), L * (1 - y) * (1 - x))); break;
            case 2: c = cmul(cmix(c, cmul(C3(0.55f, 0.72f, 1.0f), L), 0.65f), 0.85f); break;
            case 3: c = cmul(c, 0.5f);
                    c = cadd(c, cmul(C3(1.0f, 0.15f, 0.65f), L * sq(1 - x) * 1.2f));
                    c = cadd(c, cmul(C3(0.1f, 0.85f, 1.0f), L * sq(x) * 1.2f)); break;
            case 4: c = cmul(cmulc(c, C3(1.22f, 0.78f, 0.45f)), fl * (0.62f + 0.6f * y)); break;
            case 5: c = cadd(c, cmul(C3(-0.02f, 0.08f, 0.12f), L * (1 - L) * 1.6f));
                    c = cadd(c, cmul(C3(0.10f, 0.04f, -0.05f), L * L)); break;
            }
            p[0] = c.r; p[1] = c.g; p[2] = c.b;
        }
    }
}

static int TRIP = 0;
static float *FB2, *PREVFB;
static int PREV_OK = 0;

static void apply_trip(double T) {
    if (!TRIP) { PREV_OK = 0; return; }
    float t = (float)T;
    float cx = SW * 0.5f, cy = SH * 0.5f;
    float swirl = 0.45f * sinf(t * 0.6f);
    float z = 1 + 0.05f * sinf(t * 1.3f);
    int kal = TRIP == 2;
    dispatch_apply((size_t)SH, dispatch_get_global_queue(QOS_CLASS_USER_INTERACTIVE, 0), ^(size_t jj) {
        int j = (int)jj;
        for (int i = 0; i < SW; i++) {
            float dx = i - cx, dy = (j - cy) * PA;
            if (kal) { dx = fabsf(dx); dy = fabsf(dy); if (dy > dx) { float tmp = dx; dx = dy; dy = tmp; } }
            float r = sqrtf(dx * dx + dy * dy) / (SW * 0.5f);
            float ang = swirl * (1.2f - r) + (kal ? t * 0.3f : 0);
            float ca = cosf(ang), sa = sinf(ang);
            float sx = cx + (dx * ca - dy * sa) / z;
            float sy = cy + (dx * sa + dy * ca) / PA / z;
            sx += sinf(j * 0.07f + t * 2.1f) * 2.5f;
            sy += cosf(i * 0.05f + t * 1.7f) * 1.3f;
            int si = (int)clampf(sx, 0, SW - 1), sj = (int)clampf(sy, 0, SH - 1);
            float *q = FB + 3 * (sj * SW + si);
            float R = q[0], G = q[1], B = q[2];
            float hue = t * 1.3f + r * 5.0f + sinf(t * 0.5f + j * 0.02f) * 1.5f;
            float Y = 0.299f * R + 0.587f * G + 0.114f * B;
            float I = 0.596f * R - 0.274f * G - 0.322f * B;
            float Q = 0.211f * R - 0.523f * G + 0.312f * B;
            float ch = cosf(hue), sh = sinf(hue);
            float boost = 2.2f;
            float I2 = (I * ch - Q * sh) * boost + 0.12f * sinf(hue * 1.7f) * Y;
            float Q2 = (I * sh + Q * ch) * boost + 0.12f * cosf(hue * 1.3f) * Y;
            float nr = Y + 0.956f * I2 + 0.621f * Q2;
            float ng = Y - 0.272f * I2 - 0.647f * Q2;
            float nb = Y - 1.106f * I2 + 1.703f * Q2;
            float *o = FB2 + 3 * (j * SW + i);
            float *pv = PREVFB + 3 * (j * SW + i);
            if (PREV_OK) {
                nr = fmaxf(nr * 0.7f + pv[0] * 0.3f, pv[0] * 0.86f);
                ng = fmaxf(ng * 0.7f + pv[1] * 0.3f, pv[1] * 0.86f);
                nb = fmaxf(nb * 0.7f + pv[2] * 0.3f, pv[2] * 0.86f);
            }
            o[0] = pv[0] = nr; o[1] = pv[1] = ng; o[2] = pv[2] = nb;
        }
    });
    memcpy(FB, FB2, sizeof(float) * 3 * SW * SH);
    PREV_OK = 1;
}

static void glow(float x, float y, float r, col c, float a) {
    int R = (int)ceilf(r * 2.5f) + 1;
    int x0 = (int)x - R, x1 = (int)x + R, y0 = (int)(y - R / PA), y1 = (int)(y + R / PA);
    if (x0 < 0) x0 = 0;
    if (y0 < 0) y0 = 0;
    if (x1 >= SW) x1 = SW - 1;
    if (y1 >= SH) y1 = SH - 1;
    for (int j = y0; j <= y1; j++)
        for (int i = x0; i <= x1; i++) {
            float d2 = (sq(i - x) + sq((j - y) * PA)) / (r * r);
            float w = expf(-d2) * a;
            if (w < 0.003f) continue;
            float *p = FB + 3 * (j * SW + i);
            p[0] += c.r * w; p[1] += c.g * w; p[2] += c.b * w;
        }
}

#define NPART 260
typedef struct { float x, y, vx, vy, ph, sz; } Part;
static Part PART[NPART];
static int WEATHER = 0;
static const char *WEATHERNAME[] = {"нет", "снег", "дождь", "светлячки", "лепестки", "пыль в луче"};
#define NWEATHER 6

static int part_count(void) {
    static const int n[] = {0, 130, 110, 26, 38, 90};
    return n[WEATHER];
}
static void part_reset(Part *p, int top) {
    p->x = urand();
    p->y = top ? -0.03f - urand() * 0.1f : urand();
    p->ph = urand() * 6.28f;
    p->sz = 0.5f + urand();
    switch (WEATHER) {
    case 1: p->vx = 0; p->vy = 0.04f + 0.06f * p->sz; break;
    case 2: p->vx = 0.10f; p->vy = 1.1f + 0.6f * urand(); break;
    case 3: p->vx = (urand() - 0.5f) * 0.05f; p->vy = (urand() - 0.5f) * 0.05f; if (top) p->y = urand(); break;
    case 4: p->vx = 0.03f + 0.04f * urand(); p->vy = 0.05f + 0.05f * urand(); break;
    default: p->vx = (urand() - 0.5f) * 0.015f; p->vy = (urand() - 0.5f) * 0.015f; if (top) p->y = urand(); break;
    }
}
static void weather_init(void) { for (int i = 0; i < NPART; i++) part_reset(&PART[i], 0); }
static void weather_update(float dt, double T) {
    int n = part_count();
    for (int i = 0; i < n; i++) {
        Part *p = &PART[i];
        if (WEATHER == 1) p->x += 0.025f * sinf((float)T * 0.8f + p->ph) * dt;
        if (WEATHER == 3 || WEATHER == 5) {
            p->vx += (urand() - 0.5f) * dt * 0.08f; p->vy += (urand() - 0.5f) * dt * 0.08f;
            p->vx *= 0.99f; p->vy *= 0.99f;
        }
        if (WEATHER == 4) p->x += 0.04f * sinf((float)T * 1.5f + p->ph) * dt;
        p->x += p->vx * dt;
        p->y += p->vy * dt;
        if (WEATHER == 3 || WEATHER == 5) {
            if (p->x < 0) p->x += 1;
            if (p->x > 1) p->x -= 1;
            if (p->y < 0) p->y += 1;
            if (p->y > 1) p->y -= 1;
        } else if (p->y > 1.05f || p->x > 1.1f) part_reset(p, 1);
    }
}
static void weather_draw(double T) {
    VX0 = 0; VX1 = SW;
    int n = part_count();
    float unit = SH / 100.0f;
    for (int i = 0; i < n; i++) {
        Part *p = &PART[i];
        float x = p->x * SW, y = p->y * SH;
        switch (WEATHER) {
        case 1:
            stamp(x, y, 0.32f * unit * p->sz, C3(1, 1, 1), 0.9f);
            break;
        case 2: {
            float len = 3.2f * unit;
            float dx = p->vx / p->vy * PA, dy = 1;
            float dl = sqrtf(dx * dx + dy * dy);
            dx /= dl; dy /= dl;
            for (int k = 0; k < 8; k++) {
                float f = k / 8.0f;
                stamp(x - dx * len * f, y - dy * len * f / PA, 0.25f * unit, C3(0.75f, 0.85f, 1.0f), 0.35f * (1 - f));
            }
        } break;
        case 3: {
            float b = 0.5f + 0.5f * sinf((float)T * 2.2f + p->ph * 3);
            b = b * b * b;
            glow(x, y, 1.6f * unit, C3(0.75f, 1.0f, 0.3f), b * 0.9f);
            glow(x, y, 0.4f * unit, C3(1.0f, 1.0f, 0.7f), b * 1.2f);
        } break;
        case 4: {
            float a = (float)T * 2 + p->ph;
            float ca = cosf(a), sa = sinf(a) * fabsf(sinf((float)T * 1.3f + p->ph));
            for (int k = -2; k <= 2; k++) {
                float rr = 0.45f * unit * (1 - fabsf((float)k) * 0.2f) * p->sz;
                stamp(x + ca * k * 0.35f * unit * p->sz, y + sa * k * 0.35f * unit * p->sz / PA, rr,
                      k == 0 ? C3(1, 0.78f, 0.86f) : C3(1, 0.68f, 0.80f), 0.9f);
            }
        } break;
        case 5: {
            float tw = powf(0.5f + 0.5f * sinf((float)T * 3 + p->ph * 5), 4);
            float beam = expf(-sq((p->x - 0.25f - p->y * 0.35f) / 0.18f));
            glow(x, y, 0.35f * unit, C3(1, 0.95f, 0.8f), tw * (0.25f + 0.75f * beam));
        } break;
        }
    }
    if (WEATHER == 5) {
        /* сам луч света */
        for (int j = 0; j < SH; j++)
            for (int i = 0; i < SW; i++) {
                float xx = (float)i / SW, yy = (float)j / SH;
                float beam = expf(-sq((xx - 0.25f - yy * 0.35f) / 0.18f)) * 0.06f;
                float *q = FB + 3 * (j * SW + i);
                q[0] += beam; q[1] += beam * 0.95f; q[2] += beam * 0.8f;
            }
    }
}

/* ───────────────────────────── вывод в терминал ───────────────────────────── */

typedef struct { char ch[8]; int fg, bg; } Cell;
static Cell *CUR, *PREV;
static int TRUECOLOR = 1;
static int MODE = 0;
static const char *MODENAME[] = {"ascii+", "ascii", "пиксели", "квадранты", "брайль"};
#define NMODE 5
static const char *QUAD[16] = {" ", "\xe2\x96\x98", "\xe2\x96\x9d", "\xe2\x96\x80", "\xe2\x96\x96", "\xe2\x96\x8c", "\xe2\x96\x9e", "\xe2\x96\x9b", "\xe2\x96\x97", "\xe2\x96\x9a", "\xe2\x96\x90", "\xe2\x96\x9c", "\xe2\x96\x84", "\xe2\x96\x99", "\xe2\x96\x9f", "\xe2\x96\x88"};

static const char RAMP[] = " .'`^\",:;Il!i><~+_-?][}{1)(|\\/tfjrxnuvczXYUJCLQ0OZmwqpdbkhao*#MW&8%B@$";

static int QMASK = ~3, QTOL = 8, OUT256 = 0;
static inline int pack(col c) {
    int r = (int)(sat(c.r) * 255.f + 0.5f) & QMASK;
    int g = (int)(sat(c.g) * 255.f + 0.5f) & QMASK;
    int b = (int)(sat(c.b) * 255.f + 0.5f) & QMASK;
    return (r << 16) | (g << 8) | b;
}

static int to256(int rgb) {
    int r = rgb >> 16, g = (rgb >> 8) & 255, b = rgb & 255;
    if (abs(r - g) < 10 && abs(g - b) < 10) {
        if (r < 8) return 16;
        if (r > 246) return 231;
        return 232 + (r - 8) * 23 / 238;
    }
    return 16 + 36 * ((r * 5 + 127) / 255) + 6 * ((g * 5 + 127) / 255) + ((b * 5 + 127) / 255);
}

static void to_cells(void) {
    int nr = (int)sizeof(RAMP) - 2;
    for (int r = 0; r < TH; r++)
        for (int c = 0; c < TW; c++) {
            col top = {0, 0, 0}, bot = {0, 0, 0};
            for (int j = 0; j < 4; j++)
                for (int i = 0; i < 2; i++) {
                    float *p = FB + 3 * ((r * 4 + j) * SW + c * 2 + i);
                    col q = C3(p[0], p[1], p[2]);
                    if (j < 2) top = cadd(top, q); else bot = cadd(bot, q);
                }
            top = cmul(top, 0.25f);
            bot = cmul(bot, 0.25f);
            Cell *cl = &CUR[r * TW + c];
            if (MODE == 3 || MODE == 4) {
                col q[8];
                float lq[8];
                int nq = MODE == 3 ? 4 : 8;
                for (int k = 0; k < nq; k++) {
                    if (MODE == 3) {
                        int qi = k & 1, qj = k >> 1;
                        float *p1 = FB + 3 * ((r * 4 + qj * 2) * SW + c * 2 + qi);
                        float *p2 = p1 + 3 * SW;
                        q[k] = C3((p1[0] + p2[0]) * 0.5f, (p1[1] + p2[1]) * 0.5f, (p1[2] + p2[2]) * 0.5f);
                    } else {
                        int qi = k & 1, qj = k >> 1;
                        float *p1 = FB + 3 * ((r * 4 + qj) * SW + c * 2 + qi);
                        q[k] = C3(p1[0], p1[1], p1[2]);
                    }
                }
                float mean = 0;
                for (int k = 0; k < nq; k++) { lq[k] = 0.2126f * q[k].r + 0.7152f * q[k].g + 0.0722f * q[k].b; mean += lq[k]; }
                mean /= nq;
                col fg = {0, 0, 0}, bg = {0, 0, 0};
                int nf = 0, nb = 0, bits = 0;
                for (int k = 0; k < nq; k++) {
                    if (lq[k] > mean + 0.006f) { fg = cadd(fg, q[k]); nf++; bits |= 1 << k; }
                    else { bg = cadd(bg, q[k]); nb++; }
                }
                if (nf) fg = cmul(fg, 1.0f / nf);
                if (nb) bg = cmul(bg, 1.0f / nb);
                if (!nf) fg = bg;
                if (!nb) bg = fg;
                if (MODE == 3) strcpy(cl->ch, QUAD[bits]);
                else {
                    static const int BR[8] = {0x01, 0x08, 0x02, 0x10, 0x04, 0x20, 0x40, 0x80};
                    int bb = 0;
                    for (int k = 0; k < 8; k++) if (bits & (1 << k)) bb |= BR[k];
                    if (!bb) strcpy(cl->ch, " ");
                    else {
                        cl->ch[0] = (char)0xE2;
                        cl->ch[1] = (char)(0xA0 + (bb >> 6));
                        cl->ch[2] = (char)(0x80 + (bb & 0x3F));
                        cl->ch[3] = 0;
                    }
                    fg = cmul(fg, 1.15f);
                }
                cl->fg = pack(fg);
                cl->bg = pack(bg);
                continue;
            }
            if (MODE == 2) {
                strcpy(cl->ch, "\xe2\x96\x80");
                cl->fg = pack(top);
                cl->bg = pack(bot);
                continue;
            }
            col a = cmul(cadd(top, bot), 0.5f);
            float L = 0.2126f * a.r + 0.7152f * a.g + 0.0722f * a.b;
            int idx;
            if (MODE == 0) {
                idx = (int)(powf(sat(L * 1.05f), 0.85f) * nr + 0.5f);
                cl->fg = pack(cadd(cmul(a, 1.30f), C3(0.035f, 0.035f, 0.035f)));
                cl->bg = pack(cmul(a, 0.72f));
            } else {
                idx = (int)(powf(sat(L * 1.1f), 0.7f) * nr + 0.5f);
                float m = fmaxf(a.r, fmaxf(a.g, a.b));
                cl->fg = pack(cmul(a, m > 0.01f ? fminf(1.0f / m, 2.2f) * 0.95f : 1));
                cl->bg = -1;
            }
            cl->ch[0] = RAMP[idx];
            cl->ch[1] = 0;
        }
}

/* ───────────── режим окна: общие данные ───────────── */
static int WINDOW_MODE = 0;
static int INFD = 0;
static CGRect WIN_RECT;
static double WIN_PW = 1100, WIN_PH = 640, WIN_BACKING = 2.0;
static float RSCALE = 1.0f;
static double DBG_WORK;
typedef struct { float x, y; char txt[220]; int fg, bg; } HudItem;
#define NHUD 80
static HudItem HUDB[NHUD], HUDF[NHUD];
static int NHUDB, NHUDF, HUD_TW = 1, HUD_TH = 1;
static pthread_mutex_t FRAME_MX = PTHREAD_MUTEX_INITIALIZER;
static unsigned char *RGBA_BACK, *RGBA_FRONT;
static int FRONT_W, FRONT_H;
static void (*REQUEST_REDRAW)(void);

static void hud_add(int r, int c, const char *txt, int fg, int bg) {
    if (NHUDB >= NHUD) return;
    HudItem *h = &HUDB[NHUDB++];
    h->x = (float)c; h->y = (float)r;
    strncpy(h->txt, txt, sizeof h->txt - 1);
    h->txt[sizeof h->txt - 1] = 0;
    h->fg = fg; h->bg = bg;
}

static void put_text(int r, int c, const char *txt, int fg, int bg) {
    if (WINDOW_MODE) { hud_add(r, c, txt, fg, bg); return; }
    while (*txt && c < TW && r >= 0 && r < TH) {
        int n = 1;
        unsigned char b = (unsigned char)*txt;
        if (b >= 0xf0) n = 4; else if (b >= 0xe0) n = 3; else if (b >= 0xc0) n = 2;
        if (c >= 0) {
            Cell *cl = &CUR[r * TW + c];
            memcpy(cl->ch, txt, n);
            cl->ch[n] = 0;
            cl->fg = fg;
            if (bg != -2) cl->bg = bg;
        }
        txt += n;
        c++;
    }
}

static char *OUT;
static size_t OUTCAP, OUTLEN;
static void out_put(const char *s, size_t n) {
    if (OUTLEN + n > OUTCAP) {
        OUTCAP = (OUTLEN + n) * 2;
        OUT = realloc(OUT, OUTCAP);
    }
    memcpy(OUT + OUTLEN, s, n);
    OUTLEN += n;
}
static void out_str(const char *s) { out_put(s, strlen(s)); }

static void color_seq(int fg, int isbg) {
    char buf[32];
    if (fg < 0) { out_str(isbg ? "\x1b[49m" : "\x1b[39m"); return; }
    if (TRUECOLOR && !OUT256)
        snprintf(buf, sizeof buf, "\x1b[%d;2;%d;%d;%dm", isbg ? 48 : 38, fg >> 16, (fg >> 8) & 255, fg & 255);
    else
        snprintf(buf, sizeof buf, "\x1b[%d;5;%dm", isbg ? 48 : 38, to256(fg));
    out_str(buf);
}

static int FULL_REDRAW = 1;
static int DRY = 0;
static double LAST_WRITE_MS = 0;
static size_t LAST_BYTES = 0;
static inline int col_close(int a, int b) {
    if (a == b) return 1;
    if (a < 0 || b < 0) return 0;
    int dr = abs((a >> 16) - (b >> 16)), dg = abs(((a >> 8) & 255) - ((b >> 8) & 255)), db = abs((a & 255) - (b & 255));
    return dr <= QTOL && dg <= QTOL && db <= QTOL;
}
static void flush_cells(void) {
    OUTLEN = 0;
    out_str("\x1b[?2026h");
    int curfg = -999, curbg = -999, cr = -1, cc = -1;
    for (int r = 0; r < TH; r++)
        for (int c = 0; c < TW; c++) {
            Cell *a = &CUR[r * TW + c], *b = &PREV[r * TW + c];
            if (!FULL_REDRAW && strcmp(a->ch, b->ch) == 0 && col_close(a->fg, b->fg) && col_close(a->bg, b->bg)) continue;
            if (r == TH - 1 && c == TW - 1) continue;
            if (cr != r || cc != c) {
                char buf[24];
                if (cr == r && c > cc && c - cc < 1000) snprintf(buf, sizeof buf, "\x1b[%dC", c - cc);
                else snprintf(buf, sizeof buf, "\x1b[%d;%dH", r + 1, c + 1);
                out_str(buf);
            }
            if (a->fg != curfg && a->bg != curbg && a->fg >= 0 && a->bg >= 0) {
                char buf[48];
                if (TRUECOLOR && !OUT256)
                    snprintf(buf, sizeof buf, "\x1b[38;2;%d;%d;%d;48;2;%d;%d;%dm", a->fg >> 16, (a->fg >> 8) & 255, a->fg & 255,
                             a->bg >> 16, (a->bg >> 8) & 255, a->bg & 255);
                else
                    snprintf(buf, sizeof buf, "\x1b[38;5;%d;48;5;%dm", to256(a->fg), to256(a->bg));
                out_str(buf);
                curfg = a->fg; curbg = a->bg;
            }
            if (a->fg != curfg) { color_seq(a->fg, 0); curfg = a->fg; }
            if (a->bg != curbg) { color_seq(a->bg, 1); curbg = a->bg; }
            out_str(a->ch);
            cr = r; cc = c + 1;
            *b = *a;
        }
    out_str("\x1b[?2026l");
    FULL_REDRAW = 0;
    if (DRY) return;
    if (getenv("EYE_DEBUG")) {
        static FILE *df;
        static double lt;
        if (!df) df = fopen(getenv("EYE_DEBUG"), "w");
        double nt = now_s();
        fprintf(df, "bytes %zu  dt %.1fms\n", OUTLEN, (nt - lt) * 1000);
        lt = nt;
        fflush(df);
    }
    double wt0 = now_s();
    size_t off = 0;
    while (off < OUTLEN) {
        ssize_t w = write(1, OUT + off, OUTLEN - off);
        if (w <= 0) break;
        off += (size_t)w;
    }
    LAST_WRITE_MS = (now_s() - wt0) * 1000;
    LAST_BYTES = OUTLEN;
}

static void setup_size(int w, int h, float cellAspect) {
    TW = w; TH = h;
    SW = TW * 2; SH = TH * 4;
    PA = cellAspect / 2.0f;
    FB = realloc(FB, sizeof(float) * 3 * SW * SH);
    FB2 = realloc(FB2, sizeof(float) * 3 * SW * SH);
    PREVFB = realloc(PREVFB, sizeof(float) * 3 * SW * SH);
    PREV_OK = 0;
    CUR = realloc(CUR, sizeof(Cell) * TW * TH);
    PREV = realloc(PREV, sizeof(Cell) * TW * TH);
    memset(PREV, 0, sizeof(Cell) * TW * TH);
    FULL_REDRAW = 1;
}

static void query_size(int *w, int *h, float *asp) {
    struct winsize ws;
    *w = 120; *h = 40; *asp = 2.05f;
    if (ioctl(1, TIOCGWINSZ, &ws) == 0 && ws.ws_col > 0) {
        *w = ws.ws_col;
        *h = ws.ws_row;
        if (ws.ws_xpixel > 0 && ws.ws_ypixel > 0) {
            float a = ((float)ws.ws_ypixel / ws.ws_row) / ((float)ws.ws_xpixel / ws.ws_col);
            if (a > 1.4f && a < 3.0f) *asp = a;
        }
    }
}

/* ───────────────────────────── мышь и окно ───────────────────────────── */

static pid_t ANC[40];
static int NANC;
static void collect_ancestors(void) {
    pid_t p = getpid();
    NANC = 0;
    while (p > 1 && NANC < 40) {
        ANC[NANC++] = p;
        struct kinfo_proc kp;
        size_t len = sizeof kp;
        int mib[4] = {CTL_KERN, KERN_PROC, KERN_PROC_PID, p};
        if (sysctl(mib, 4, &kp, &len, NULL, 0) < 0 || len == 0) break;
        p = kp.kp_eproc.e_ppid;
    }
}

static int find_window(CGRect *out) {
    static const char *TERMS[] = {"Terminal", "iTerm2", "Ghostty", "WezTerm", "kitty", "Alacritty",
                                  "Warp", "Hyper", "Claude", "Code", "Cursor", "Tabby", NULL};
    CFArrayRef arr = CGWindowListCopyWindowInfo(
        kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements, kCGNullWindowID);
    if (!arr) return 0;
    int found = 0, byname = 0;
    CGRect nameRect = CGRectZero;
    CFIndex n = CFArrayGetCount(arr);
    for (CFIndex i = 0; i < n && !found; i++) {
        CFDictionaryRef d = CFArrayGetValueAtIndex(arr, i);
        int layer = -1, pid = 0;
        CFNumberRef ln = CFDictionaryGetValue(d, kCGWindowLayer);
        CFNumberRef pn = CFDictionaryGetValue(d, kCGWindowOwnerPID);
        if (ln) CFNumberGetValue(ln, kCFNumberIntType, &layer);
        if (pn) CFNumberGetValue(pn, kCFNumberIntType, &pid);
        if (layer != 0) continue;
        CGRect rc;
        CFDictionaryRef bd = CFDictionaryGetValue(d, kCGWindowBounds);
        if (!bd || !CGRectMakeWithDictionaryRepresentation(bd, &rc)) continue;
        if (rc.size.width < 200 || rc.size.height < 120) continue;
        for (int k = 0; k < NANC; k++)
            if (ANC[k] == pid) { *out = rc; found = 1; break; }
        if (!found && !byname) {
            CFStringRef on = CFDictionaryGetValue(d, kCGWindowOwnerName);
            char name[128] = {0};
            if (on) CFStringGetCString(on, name, sizeof name, kCFStringEncodingUTF8);
            for (int k = 0; TERMS[k]; k++)
                if (strcmp(name, TERMS[k]) == 0) { byname = 1; nameRect = rc; break; }
        }
    }
    CFRelease(arr);
    if (!found && byname) { *out = nameRect; found = 1; }
    return found;
}

static void mouse_pos(double *x, double *y) {
    CGEventRef ev = CGEventCreate(NULL);
    CGPoint p = CGEventGetLocation(ev);
    CFRelease(ev);
    *x = p.x; *y = p.y;
}

/* ───────────────────────────── терминал ───────────────────────────── */

static struct termios OLDT;
static volatile sig_atomic_t QUIT = 0, RESIZED = 1;
static void on_sig(int s) { (void)s; QUIT = 1; }
static void on_winch(int s) { (void)s; RESIZED = 1; }

static void term_restore(void) {
    tcsetattr(0, TCSADRAIN, &OLDT);
    const char *r = "\x1b[0m\x1b[?7h\x1b[?25h\x1b[?1049l";
    write(1, r, strlen(r));
}

static float blink_curve(double t, float ds, int *done) {
    float c = 0.065f * ds, h = 0.03f * ds, op = 0.16f * ds;
    *done = 0;
    if (t < 0) return 1;
    if (t < c) return 1 - sstep(0, 1, (float)t / c);
    t -= c;
    if (t < h) return 0;
    t -= h;
    if (t < op) return sstep(0, 1, (float)t / op);
    *done = 1;
    return 1;
}

static void flush_cells(void);
static void flush_cells_dry(void) { DRY = 1; flush_cells(); DRY = 0; }
static State EYE[2];

static void write_ppm(const char *path);
static void setup_window_buffers(void) {
    int pw = (int)WIN_PW, ph = (int)WIN_PH;
    if (pw < 100) pw = 100;
    if (ph < 80) ph = 80;
    SW = (int)(pw * RSCALE); SH = (int)(ph * RSCALE);
    if (SW < 80) SW = 80;
    if (SH < 50) SH = 50;
    PA = 1.0f;
    TW = pw / 9; TH = ph / 18;
    if (TW < 10) TW = 10;
    if (TH < 5) TH = 5;
    FB = realloc(FB, sizeof(float) * 3 * SW * SH);
    FB2 = realloc(FB2, sizeof(float) * 3 * SW * SH);
    PREVFB = realloc(PREVFB, sizeof(float) * 3 * SW * SH);
    PREV_OK = 0;
    CUR = realloc(CUR, sizeof(Cell) * TW * TH);
    PREV = realloc(PREV, sizeof(Cell) * TW * TH);
    pthread_mutex_lock(&FRAME_MX);
    free(RGBA_BACK); free(RGBA_FRONT);
    RGBA_BACK = calloc((size_t)SW * SH, 4);
    RGBA_FRONT = calloc((size_t)SW * SH, 4);
    FRONT_W = SW; FRONT_H = SH;
    pthread_mutex_unlock(&FRAME_MX);
}

static void present_frame(void) {
    unsigned char *dst = RGBA_BACK;
    int w = SW;
    dispatch_apply((size_t)SH, dispatch_get_global_queue(QOS_CLASS_USER_INTERACTIVE, 0), ^(size_t j) {
        float *p = FB + 3 * (j * w);
        unsigned char *o = dst + 4 * (j * w);
        for (int i = 0; i < w; i++) {
            o[0] = (unsigned char)(sat(p[0]) * 255.f + 0.5f);
            o[1] = (unsigned char)(sat(p[1]) * 255.f + 0.5f);
            o[2] = (unsigned char)(sat(p[2]) * 255.f + 0.5f);
            o[3] = 255;
            p += 3; o += 4;
        }
    });
    pthread_mutex_lock(&FRAME_MX);
    unsigned char *tmp = RGBA_FRONT; RGBA_FRONT = RGBA_BACK; RGBA_BACK = tmp;
    FRONT_W = SW; FRONT_H = SH;
    memcpy(HUDF, HUDB, sizeof(HudItem) * NHUDB);
    NHUDF = NHUDB;
    HUD_TW = TW; HUD_TH = TH;
    pthread_mutex_unlock(&FRAME_MX);
    NHUDB = 0;
    if (REQUEST_REDRAW) REQUEST_REDRAW();
    static int nfr = 0;
    const char *ws = getenv("EYE_WSNAP");
    static double t0w = 0; if (!t0w) t0w = now_s(); if (ws && ++nfr == 300) { write_ppm(ws); fprintf(stderr, "snap %dx%d scale %.2f fps %.1f work %.1fms\n", SW, SH, RSCALE, 300 / (now_s() - t0w), DBG_WORK); exit(0); }
}

static void launch_window_process(void) {
    char path[4096];
    uint32_t sz = sizeof path;
    if (_NSGetExecutablePath(path, &sz) != 0) return;
    char *args[] = {path, "--window", NULL};
    pid_t pid;
    extern char **environ;
    posix_spawn(&pid, path, NULL, NULL, args, environ);
}

static void draw_sweat(const State *s, int e) {
    if (s->sweat < 0.05f) return;
    for (int i = 0; i < 3; i++) {
        float per = 5.0f + 2.0f * hash3(i, e, 11);
        float ph = fmodf((float)s->t / per + hash3(i, e, 5), 1.0f);
        float u = 0.55f + 0.5f * hash3(i, e, 7) + 0.02f * sinf(ph * 9);
        float v = -0.80f + 0.70f * ph * ph;
        float a = s->sweat * sstep(0.0f, 0.08f, ph) * sstep(1.0f, 0.8f, ph) * 0.85f;
        stamp_drop(u, v, 0.038f + 0.012f * hash3(i, e, 3), a);
    }
}

static void render_all(void) {
    int n = TWO_EYES ? 2 : 1;
    for (int e = 0; e < n; e++) {
        set_view(e);
        render_view(&EYE[e]);
        draw_tears(e);
        draw_sweat(&EYE[e], e);
    }
}

static void write_ppm(const char *path) {
    FILE *f = fopen(path, "wb");
    if (!f) return;
    fprintf(f, "P6\n%d %d\n255\n", SW, SH);
    for (int k = 0; k < SW * SH * 3; k++) fputc((int)(sat(FB[k]) * 255), f);
    fclose(f);
}

static void default_state(State *s) {
    memset(s, 0, sizeof *s);
    s->o = 1; s->dil = 1;
    s->lx = -0.45f; s->ly = -0.58f; s->lz = 0.68f;
    s->skin = 1;
}

static void apply_emotion(State *s, int e) {
    const Emotion *E = &EMO[e];
    s->browIn = E->browIn; s->browOut = E->browOut; s->squint = E->squint; s->wide = E->wide;
    s->droop = E->droop; s->dil = 1 + E->dil; s->love = E->love; s->blush = E->blush;
    s->pain = E->pain; s->burst = E->pain; s->fear = E->fear; s->sweat = E->fear;
}

/* ───────────────────────────── main ───────────────────────────── */

static void sim_loop(void);
static int run_window(void);

int main(int argc, char **argv) {
    init_hair();
    for (int i = 1; i < argc; i++) {
        if (!strcmp(argv[i], "--256")) TRUECOLOR = 0;
        if (!strcmp(argv[i], "--pixels")) MODE = 2;
        if (!strcmp(argv[i], "--classic")) MODE = 1;
        if (!strcmp(argv[i], "--two")) TWO_EYES = 1;
    }

    /* ./eye --bench W H  — замер скорости */
    if (argc >= 4 && !strcmp(argv[1], "--bench")) {
        setup_size(atoi(argv[2]), atoi(argv[3]), 2.05f);
        State s;
        default_state(&s);
        EYE[0] = s; EYE[1] = s;
        double a0 = 0, a1 = 0, a2 = 0;
        int N = 40;
        for (int i = 0; i < N; i++) {
            EYE[0].t = EYE[1].t = i * 0.03;
            EYE[0].yaw = 0.3f * sinf(i * 0.2f);
            double t0 = now_s();
            render_all();
            double t1 = now_s();
            apply_light(i * 0.03);
            to_cells();
            double t2 = now_s();
            flush_cells_dry();
            double t3 = now_s();
            a0 += t1 - t0; a1 += t2 - t1; a2 += t3 - t2;
        }
        printf("%dx%d  render %.2fms  cells %.2fms  encode %.2fms  bytes/frame %zu\n", TW, TH, a0 / N * 1000, a1 / N * 1000, a2 / N * 1000, OUTLEN);
        return 0;
    }

    /* ./eye --snap W H out yaw pitch o pal emo two skin flash dizzy tear */
    if (argc >= 5 && !strcmp(argv[1], "--snap")) {
        setup_size(atoi(argv[2]), atoi(argv[3]), 2.05f);
        State s;
        default_state(&s);
        s.yaw = argc > 5 ? atof(argv[5]) : 0.3f;
        s.pitch = argc > 6 ? atof(argv[6]) : -0.1f;
        s.o = argc > 7 ? atof(argv[7]) : 1;
        s.pal = argc > 8 ? atoi(argv[8]) % NPAL : 0;
        if (argc > 9) apply_emotion(&s, atoi(argv[9]) % NEMO);
        TWO_EYES = argc > 10 ? atoi(argv[10]) : 0;
        s.skin = argc > 11 ? atoi(argv[11]) % NSKIN : 1;
        if (argc > 12 && atoi(argv[12])) { s.flash = 1; s.spu = 0.5f; s.spv = -0.3f; s.lx = 0.3f; s.ly = -0.3f; s.lz = 0.9f; s.dil = 0.6f; }
        if (argc > 13) s.dizzy = atof(argv[13]);
        s.t = 1.0;
        EYE[0] = s; EYE[1] = s;
        if (TWO_EYES) { EYE[0].yaw = -s.yaw - 0.06f; EYE[0].lx = -s.lx; EYE[0].spu = -s.spu; EYE[1].yaw = s.yaw - 0.06f; }
        if (argc > 15) { s.makeup = atoi(argv[15]); EYE[0].makeup = EYE[1].makeup = s.makeup; }
        if (argc > 16) LIGHT = atoi(argv[16]) % NLIGHT;
        if (argc > 17) { WEATHER = atoi(argv[17]) % NWEATHER; weather_init(); }
        if (argc > 14 && atoi(argv[14])) {
            spawn_tear(TWO_EYES ? 1 : 0, &s);
            TEARS[0].age = 2.0f; TEARS[0].v += 0.35f;
        }
        render_all();
        if (WEATHER) weather_draw(1.0);
        apply_light(1.0);
        if (getenv("EYE_TRIP")) { TRIP = atoi(getenv("EYE_TRIP")); for (int k = 0; k < 3; k++) { EYE[0].t = EYE[1].t = 2.0 + k * 0.05; apply_trip(2.0 + k * 0.05); if (k < 2) { render_all(); } } }
        if (argc > 18) { MODE = atoi(argv[18]) % NMODE; to_cells();
            char tp[512]; snprintf(tp, sizeof tp, "%s.cells", argv[4]);
            FILE *cf = fopen(tp, "wb");
            for (int i = 0; i < TW * TH; i++) fprintf(cf, "%s\t%d\t%d\n", CUR[i].ch, CUR[i].fg, CUR[i].bg);
            fclose(cf); }
        char p[512];
        snprintf(p, sizeof p, "%s.ppm", argv[4]);
        write_ppm(p);
        return 0;
    }

    for (int i = 1; i < argc; i++)
        if (!strcmp(argv[i], "--window")) return run_window();

    signal(SIGCHLD, SIG_IGN);
    if (!isatty(0) || !isatty(1)) {
        fprintf(stderr, "Запускайте в терминале (или ./eye --window).\n");
        return 1;
    }

    collect_ancestors();
    tcgetattr(0, &OLDT);
    struct termios t = OLDT;
    t.c_lflag &= ~(ICANON | ECHO);
    t.c_cc[VMIN] = 0;
    t.c_cc[VTIME] = 0;
    tcsetattr(0, TCSADRAIN, &t);
    atexit(term_restore);
    signal(SIGINT, on_sig);
    signal(SIGTERM, on_sig);
    signal(SIGHUP, on_sig);
    signal(SIGWINCH, on_winch);
    const char *init = "\x1b[?1049h\x1b[?25l\x1b[?7l\x1b[2J";
    write(1, init, strlen(init));

    sim_loop();
    return 0;
}

static void sim_loop(void) {
    State sh;
    default_state(&sh);
    int pal = 0, hetero = 0, skin = 1, emo = 0, flash_on = 0;
    float yaw[2] = {0, 0}, pit[2] = {0, 0};
    float wink[2] = {1, 1};
    double wink_t[2] = {-1, -1};

    double tnow = now_s(), tlast = tnow, tstart = tnow;
    double lmx, lmy;
    mouse_pos(&lmx, &lmy);
    double last_move = tnow, next_win = 0, near_since = -1, next_tear = 0;
    CGRect win = CGRectZero;
    int have_win = 0;
    float startle = 0, excite = 0, flinch = 0, annoyed = 0, dizzy_acc = 0, last_ang = 0;
    float jx = 0, jy = 0, wyaw = 0, wpit = 0;
    double next_jit = tnow, next_wander = tnow;
    double blink_start = -1, next_blink = tnow + 1.5 + 2 * urand();
    int double_pending = 0, was_down = 0, was_rdown = 0;
    int show_help = 0;
    double help_until = 0;
    next_blink = tnow + 2.2;
    float eBI = 0, eBO = 0, eSq = 0, eWi = 0, eDr = 0, eDil = 0, eLove = 0, eBlush = 0, eGD = 0;
    float pain = 0, burst = 0, fear = 0, fear_spike = 0, pokes = 0, sweat = 0;
    float dart_y = 0, dart_p = 0, prev_dist = 1e9f;
    double next_dart = 0, next_flutter = 0, flutter_t = -1;
    float flash_s = 0;
    int makeup = 0, autopilot = 0, yawned = 0, show_fps = 0, fps_i = 2, qlevel = 0;
    static const int FPSCAP[] = {30, 60, 120};
    double fps_t0 = tnow, q_cd = 0, ema_write = 0, ema_work = 0;
    int fps_frames = 0;
    float fps_now = 0;
    double roll_t = -1, bflash_t = -1, yawn_t = -1, next_auto = tnow + 3, reflex_cd = 0;
    double hint_until = tnow + 7;
    char toast[160] = "";
    double toast_until = 0;

    while (!QUIT) {
        tnow = now_s();
        float dt = (float)fmin(0.1, tnow - tlast);
        tlast = tnow;
        double T = tnow - tstart;

        if (RESIZED) {
            RESIZED = 0;
            if (WINDOW_MODE) setup_window_buffers();
            else {
                int w, h; float a;
                query_size(&w, &h, &a);
                setup_size(w, h, a);
                write(1, "\x1b[2J", 4);
            }
        }

        if (WINDOW_MODE) { win = WIN_RECT; have_win = 1; }
        else if (tnow > next_win) {
            have_win = find_window(&win);
            next_win = tnow + 1.0;
        }
        CGRect area = have_win ? win : CGDisplayBounds(CGMainDisplayID());

        double mx, my;
        mouse_pos(&mx, &my);
        double mdx = mx - lmx, mdy = my - lmy;
        double moved = hypot(mdx, mdy);
        float speed = (float)(moved / fmax(dt, 1e-3));
        lmx = mx; lmy = my;
        if (moved > 0.5) {
            if (sh.sleep > 0.5f) startle = 1;
            last_move = tnow;
        }

        /* круги мышью → головокружение */
        if (speed > 350) {
            float ang = (float)atan2(mdy, mdx);
            float da = ang - last_ang;
            while (da > 3.14159f) da -= 6.28318f;
            while (da < -3.14159f) da += 6.28318f;
            if (fabsf(da) < 1.2f) dizzy_acc += da;
            last_ang = ang;
        }
        dizzy_acc *= expf(-dt * 0.7f);
        if (fabsf(dizzy_acc) > 13.0f) { sh.dizzy = 1; dizzy_acc = 0; }
        else sh.dizzy = fmaxf(0, sh.dizzy - dt * 0.22f);

        int down = CGEventSourceButtonState(kCGEventSourceStateCombinedSessionState, kCGMouseButtonLeft);
        if (down && !was_down) {
            {
                double fx2 = area.origin.x + area.size.width * 0.5, fy2 = area.origin.y + area.size.height * 0.5;
                double rr2 = fmax(80, area.size.height * 0.16);
                int on_eye = have_win && (TWO_EYES ? (hypot(mx - (area.origin.x + area.size.width * 0.25), my - fy2) < rr2 ||
                                                     hypot(mx - (area.origin.x + area.size.width * 0.75), my - fy2) < rr2)
                                                  : hypot(mx - fx2, my - fy2) < rr2 * 1.3);
                if (on_eye) {
                    pokes += 1;
                    pain = fminf(1, pain + 0.38f);
                    if (pokes >= 3) burst = fminf(1, burst + 0.45f);
                    spawn_tear(TWO_EYES ? (urand() < 0.5f) : 0, &EYE[0]);
                    snprintf(toast, sizeof toast, pokes >= 3 ? "  АЙ!!! сосуд лопнул  " : "  ай! больно  ");
                    toast_until = tnow + 1.5; FULL_REDRAW = 1;
                }
            }
            flinch = 1;
            if (blink_start < 0) { blink_start = tnow; double_pending = 0; }
            last_move = tnow;
        }
        was_down = down;
        int rdown = CGEventSourceButtonState(kCGEventSourceStateCombinedSessionState, kCGMouseButtonRight);
        if (rdown && !was_rdown) {
            wink_t[TWO_EYES ? 1 : 0] = tnow;
            last_move = tnow;
        }
        was_rdown = rdown;

        /* курсор на глазу */
        double fx = area.origin.x + area.size.width * 0.5, fy = area.origin.y + area.size.height * 0.5;
        int near = 0;
        if (have_win) {
            if (!TWO_EYES) near = hypot(mx - fx, my - fy) < fmax(70, area.size.height * 0.12);
            else {
                double e1 = area.origin.x + area.size.width * 0.25, e2 = area.origin.x + area.size.width * 0.75;
                double r = fmax(60, area.size.height * 0.1);
                near = hypot(mx - e1, my - fy) < r || hypot(mx - e2, my - fy) < r;
            }
        }
        {
            double cdx = mx - (area.origin.x + area.size.width * 0.5), cdy = my - (area.origin.y + area.size.height * 0.5);
            float dist = (float)hypot(cdx, cdy);
            float closing = (prev_dist - dist) / fmaxf(dt, 1e-3f);
            if (have_win && closing > 2200 && dist < area.size.height * 0.9) fear_spike = 1;
            prev_dist = dist;
        }
        if (near) { if (near_since < 0) near_since = tnow; }
        else near_since = -1;
        float ann_t = (near_since > 0 && tnow - near_since > 0.8) ? 1.f : 0.f;
        annoyed = approach(annoyed, ann_t, 4, dt);

        int want_tears = (near_since > 0 && tnow - near_since > 3.0) || emo == 3;
        if (want_tears && tnow > next_tear && sh.sleep < 0.5f) {
            spawn_tear(TWO_EYES ? (urand() < 0.5f) : 0, &EYE[0]);
            next_tear = tnow + 1.6 + 2.5 * urand();
        }
        /* боль и страх */
        {
            const Emotion *E2 = &EMO[emo];
            float pain_t = fmaxf(E2->pain, 0);
            if (pain < pain_t) pain = approach(pain, pain_t, 0.6f, dt);   /* сосуды проступают постепенно */
            else pain = fmaxf(pain_t, pain - dt * 0.07f);                  /* и долго проходят */
            if (E2->pain > 0.5f) burst = fminf(1, burst + dt * 0.08f * sstep(0.7f, 1.0f, pain));
            else burst = fmaxf(0, burst - dt * 0.03f);
            pokes = fmaxf(0, pokes - dt * 0.15f);
            fear_spike = fmaxf(0, fear_spike - dt * 0.35f);
            float fear_t = fmaxf(E2->fear, fear_spike);
            fear = approach(fear, fear_t, fear_t > fear ? 6 : 0.8f, dt);
            sweat = approach(sweat, fear > 0.5f ? 1.f : 0.f, fear > 0.5f ? 0.25f : 0.1f, dt);
            if (pain > 0.4f && tnow > next_tear && sh.sleep < 0.5f) {
                spawn_tear(TWO_EYES ? (urand() < 0.5f) : 0, &EYE[0]);
                next_tear = tnow + 0.9 + 1.5 * urand() / pain;
            }
            /* дрожь: мелкий тремор всего лица + метание взгляда */
            float tr = fear * (0.6f + 0.4f * sinf((float)T * 1.7f));
            SHAKEX = tr * (0.0035f * sinf((float)T * 61) + 0.0025f * sinf((float)T * 97 + 1) + 0.002f * (urand() - 0.5f));
            SHAKEY = tr * (0.004f * sinf((float)T * 73 + 2) + 0.003f * sinf((float)T * 113) + 0.002f * (urand() - 0.5f));
            if (fear > 0.3f && tnow > next_dart) {
                dart_y = (urand() * 2 - 1) * 0.45f;
                dart_p = (urand() * 2 - 1) * 0.18f;
                next_dart = tnow + 0.18 + 0.5 * urand();
            }
            if (fear > 0.4f && tnow > next_flutter) { flutter_t = tnow; next_flutter = tnow + 0.8 + 2.5 * urand(); }
        }
        update_tears(dt);

        double idle = tnow - last_move;

        /* автопилот: сам меняет настроение и что-нибудь делает */
        if (autopilot && tnow > next_auto) {
            float r = urand();
            if (r < 0.40f) { int ne2 = (int)(urand() * NEMO); emo = ne2 == 6 ? 0 : ne2; }
            else if (r < 0.52f) roll_t = tnow;
            else if (r < 0.64f) wink_t[TWO_EYES ? (urand() < 0.5f) : 0] = tnow;
            else if (r < 0.76f) bflash_t = tnow;
            else if (r < 0.84f) spawn_tear(TWO_EYES ? (urand() < 0.5f) : 0, &EYE[0]);
            else { wyaw = (urand() * 2 - 1) * 0.5f; wpit = (urand() * 2 - 1) * 0.2f; }
            next_auto = tnow + 3.5 + 4.5 * urand();
            last_move = tnow - 3.0;
            idle = 3.0;
        }
        /* зевок перед сном */
        if (idle > 8.2 && !yawned && emo != 2 && !autopilot) { yawn_t = tnow; yawned = 1; }
        if (idle < 1) yawned = 0;
        float yawn_o = 1, yawn_sq = 0, yawn_br = 0;
        if (yawn_t >= 0) {
            float yt = (float)(tnow - yawn_t);
            if (yt < 0.4f) { yawn_o = 1 - sstep(0, 0.4f, yt); yawn_sq = yawn_o < 0.5f ? 1 : 0.5f; yawn_br = -0.09f * sstep(0, 0.4f, yt); }
            else if (yt < 1.7f) { yawn_o = 0; yawn_sq = 1; yawn_br = -0.09f; }
            else if (yt < 2.3f) { float f = sstep(1.7f, 2.3f, yt); yawn_o = f; yawn_sq = 1 - f; yawn_br = -0.09f * (1 - f); }
            else {
                yawn_t = -1;
                spawn_tear(0, &EYE[0]);
                if (TWO_EYES) spawn_tear(1, &EYE[1]);
            }
        }
        /* игра бровями */
        float bflash = 0;
        if (bflash_t >= 0) {
            float bt = (float)(tnow - bflash_t);
            if (bt < 0.8f) bflash = -0.11f * fabsf(sinf(3.14159f * bt / 0.4f));
            else bflash_t = -1;
        }
        /* закатывание глаз */
        int rolling = 0;
        float roll_th = 0;
        if (roll_t >= 0) {
            float rt = (float)(tnow - roll_t);
            if (rt < 1.5f) { rolling = 1; roll_th = 3.14159f * sstep(0.05f, 1.3f, rt); }
            else roll_t = -1;
        }
        /* снежинка или капля попала в глаз — рефлекторно моргнуть */
        if ((WEATHER == 1 || WEATHER == 2) && tnow > reflex_cd && blink_start < 0) {
            int ne2 = TWO_EYES ? 2 : 1, n2 = part_count(), hit = 0;
            for (int e = 0; e < ne2 && !hit; e++) {
                set_view(e);
                for (int i = 0; i < n2 && !hit; i++) {
                    float u = MIR * (PART[i].x * SW - OX) / S;
                    float v = (PART[i].y * SH - OY) * PA / S + VMID;
                    if (fabsf(u) < 0.7f) {
                        float up, lo;
                        lids(u, &EYE[e], &up, &lo);
                        if (v > up && v < lo) hit = 1;
                    }
                }
            }
            if (hit) { blink_start = tnow; double_pending = 0; reflex_cd = tnow + 1.5; flinch = fmaxf(flinch, 0.5f); }
        }
        weather_update(dt, T);
        float tgt_sleep = (idle > 10 && emo != 2) ? 1.f : 0.f;
        float rate = tgt_sleep > sh.sleep ? 0.45f : 8.f;
        sh.sleep = approach(sh.sleep, tgt_sleep, rate, dt);
        startle = fmaxf(0, startle - dt * 0.9f);
        flinch = fmaxf(0, flinch - dt * 2.5f);
        excite = fmaxf(excite * expf(-dt * 1.4f), fminf(1, speed / 3000.f));
        sh.fatigue = approach(sh.fatigue, sat(annoyed + (emo == 1) * 0.6f + sh.dizzy * 0.5f + (emo == 3) * 0.5f), 0.4f, dt);

        const Emotion *E = &EMO[emo];
        eBI = approach(eBI, E->browIn, 6, dt);
        eBO = approach(eBO, E->browOut, 6, dt);
        eSq = approach(eSq, E->squint, 6, dt);
        eWi = approach(eWi, E->wide, 6, dt);
        eDr = approach(eDr, E->droop, 5, dt);
        eDil = approach(eDil, E->dil, 4, dt);
        eLove = approach(eLove, E->love, 8, dt);
        eBlush = approach(eBlush, E->blush, 3, dt);
        eGD = approach(eGD, E->gazeDown, 4, dt);
        flash_s = approach(flash_s, (float)flash_on, 5, dt);

        if (tnow > next_jit) {
            jx = 0.012f * ((urand() + urand() + urand()) - 1.5f);
            jy = 0.009f * ((urand() + urand() + urand()) - 1.5f);
            next_jit = tnow + 0.25 + urand();
        }
        int curious = idle > 2.5 && idle < 10 && sh.dizzy < 0.1f && !flash_on;
        if (curious && tnow > next_wander) {
            wyaw = (urand() * 2 - 1) * 0.5f;
            wpit = (urand() * 2 - 1) * 0.22f;
            next_wander = tnow + 0.7 + 1.6 * urand();
        }

        float dil = 1.0f + 0.05f * sinf((float)T * 1.1f) + 0.03f * sinf((float)T * 2.7f + 1)
                    + 0.22f * sh.sleep + 0.28f * excite + 0.35f * fear - 0.25f * pain - 0.35f * startle - 0.25f * annoyed - 0.2f * flinch + eDil;

        float bf = 1;
        float ds = 1 + 1.3f * sh.sleep;
        if (blink_start < 0 && tnow >= next_blink) {
            blink_start = tnow;
            double_pending = urand() < 0.18f;
        }
        if (blink_start >= 0) {
            int done;
            bf = blink_curve(tnow - blink_start, ds, &done);
            if (done) {
                if (double_pending) { blink_start = tnow + 0.05; double_pending = 0; }
                else { blink_start = -1; next_blink = tnow + (2.0 + 4.0 * urand()) * (1 + sh.sleep) * (sh.dizzy > 0.3f ? 0.4f : 1); }
            }
        }
        for (int e = 0; e < 2; e++) {
            wink[e] = 1;
            if (wink_t[e] >= 0) {
                double wt = tnow - wink_t[e];
                if (wt < 0.09) wink[e] = 1 - sstep(0, 0.09f, (float)wt);
                else if (wt < 0.45) wink[e] = 0;
                else if (wt < 0.65) wink[e] = sstep(0.45f, 0.65f, (float)wt);
                else wink_t[e] = -1;
            }
        }

        float base = (1.0f - 0.6f * sh.sleep) * (T < 0.4 ? 0.0f : sstep(0.4f, 1.6f, (float)T) * (1 - 0.5f * expf(-sq(((float)T - 1.0f) / 0.12f))));
        if (sh.sleep > 0.3f) base -= 0.2f * sh.sleep * (0.5f + 0.5f * sinf((float)T * 0.9f));

        int ne = TWO_EYES ? 2 : 1;
        for (int e = 0; e < ne; e++) {
            State *s = &EYE[e];
            set_view(e);
            float mir = MIR;
            double ex = area.origin.x + area.size.width * (OX / SW);
            double ey = area.origin.y + area.size.height * 0.5;
            double unitPts = S * area.size.width / SW;
            const double D = 650.0;
            float tyaw, tpit;
            if (rolling) {
                tyaw = -0.45f * cosf(roll_th);
                tpit = -0.32f * sinf(roll_th);
            } else if (sh.dizzy > 0.05f) {
                tyaw = 0.38f * cosf((float)T * 5.5f) * sh.dizzy;
                tpit = 0.22f * sinf((float)T * 5.5f) * sh.dizzy;
            } else if (curious) {
                tyaw = wyaw; tpit = wpit;
            } else {
                tyaw = (float)atan2(mx - ex, D) * 0.95f;
                tpit = (float)atan2(my - ey, D) * 0.85f;
            }
            if (fear > 0.3f && !rolling) {
                float dm = sstep(0.3f, 0.9f, fear) * 0.65f;
                tyaw = mixf(tyaw, dart_y, dm);
                tpit = mixf(tpit, dart_p, dm);
            }
            tyaw += fear * (0.022f * sinf((float)T * 53 + e) + 0.012f * sinf((float)T * 89));
            tpit += fear * (0.016f * sinf((float)T * 67 + 2 * e) + 0.010f * sinf((float)T * 101));
            if (pain > 0.05f) {   /* от боли глаз подёргивается */
                tyaw += pain * 0.012f * sinf((float)T * 31 + e);
                tpit += pain * 0.01f * sinf((float)T * 43);
            }
            tyaw += jx;
            tpit += jy + 0.12f * sh.sleep + eGD;
            tyaw = clampf(tyaw, -0.62f, 0.62f);
            tpit = clampf(tpit, -0.34f, 0.30f);
            float k = (sh.dizzy > 0.05f || rolling) ? 1 - expf(-dt * 12) : 1 - expf(-dt * (26 + 30 * fear));
            yaw[e] += (tyaw - yaw[e]) * k;
            pit[e] += (tpit - pit[e]) * k;

            s->yaw = yaw[e] * mir;
            s->pitch = pit[e];
            s->pal = (TWO_EYES && e == 1 && hetero) ? (pal + 1) % NPAL : pal;
            s->skin = skin;
            s->makeup = makeup;
            float spasm = pain * 0.35f * powf(0.5f + 0.5f * sinf((float)T * 2.3f + e), 8);
            float flut = 1;
            if (flutter_t >= 0 && tnow - flutter_t < 0.35) flut = 1 - 0.45f * fabsf(sinf((float)(tnow - flutter_t) * 27));
            s->o = clampf(base * yawn_o * bf * wink[e] * flut * (1 - spasm) * (1 - 0.25f * sh.dizzy * (0.5f + 0.5f * sinf((float)T * 3 + e))), 0, 1.1f);
            s->squint = sat(0.65f * annoyed + 0.8f * flinch + 0.15f * sh.sleep + eSq + yawn_sq + (wink[1 - e] < 0.5f ? 0.35f : 0));
            s->wide = sat(startle + eWi + fear * 0.9f);
            s->squint = sat(s->squint + pain * 0.45f * (1 - E->pain) - fear * 0.3f);
            s->pain = pain;
            s->burst = burst;
            s->fear = fear;
            s->sweat = sweat;
            s->droop = eDr;
            float wob = sh.dizzy * 0.05f * sinf((float)T * 4 + e * 2);
            s->browIn = eBI + 0.10f * pain * (1 - E->pain) - 0.12f * fear * (1 - E->fear) + 0.01f * fear * sinf((float)T * 40) - 0.08f * startle + 0.05f * sh.sleep + 0.09f * annoyed + wob + bflash + yawn_br + (rolling ? -0.05f : 0);
            s->browOut = eBO + 0.06f * pain * (1 - E->pain) - 0.05f * fear * (1 - E->fear) - 0.08f * startle + 0.05f * sh.sleep - 0.02f * annoyed - wob + bflash + yawn_br + (rolling ? -0.07f : 0);
            s->love = eLove;
            s->blush = eBlush;
            s->dizzy = TRIP ? fmaxf(sh.dizzy, 0.5f + 0.2f * sinf((float)T)) : sh.dizzy;
            s->sleep = sh.sleep;
            s->fatigue = sh.fatigue;
            s->t = T;

            float Lx = -0.45f, Ly = -0.58f, Lz = 0.68f;
            float cx = (float)((mx - ex) / unitPts), cy = (float)((my - ey) / unitPts);
            float fl = sqrtf(cx * cx + cy * cy + 1.6f);
            float Fx = cx / fl, Fy = cy / fl, Fz = 1.26f / fl;
            Lx = mixf(Lx, Fx, flash_s); Ly = mixf(Ly, Fy, flash_s); Lz = mixf(Lz, Fz, flash_s);
            float ll = sqrtf(Lx * Lx + Ly * Ly + Lz * Lz);
            s->lx = mir * Lx / ll; s->ly = Ly / ll; s->lz = Lz / ll;
            s->flash = flash_s;
            s->spu = mir * cx; s->spv = cy + VMID;
            float prox = expf(-(cx * cx + cy * cy) / 2.5f);
            s->dil = clampf(dil - 0.5f * flash_s * prox + 0.15f * flash_s * (1 - prox) + (TRIP ? 0.35f + 0.25f * sinf((float)T * 3) : 0), 0.5f, 1.65f);
            float rl = sqrtf(cx * cx + cy * cy) + 1e-3f;
            float rs = sat(rl / 3.0f);
            s->ru = mir * cx / rl * rs; s->rv = cy / rl * rs;
        }

        double r0t = now_s();
        render_all();
        double r1t = now_s();
        if (WEATHER) weather_draw(T);
        apply_light(T);
        apply_trip(T);
        if (!WINDOW_MODE) to_cells();

        if (sh.sleep > 0.7f) {
            set_view(TWO_EYES ? 1 : 0);
            for (int i = 0; i < 3; i++) {
                float ph = fmodf((float)T * 0.3f + i / 3.0f, 1.0f);
                float zx, zy;
                world_to_sp(0.95f + 0.25f * ph + 0.05f * sinf(ph * 7 + i), -0.6f - 0.35f * ph, &zx, &zy);
                int zr = (int)(zy / SH * TH), zc = (int)(zx / SW * TW);
                int lum = (int)(255 * (1 - ph * 0.8f) * sat((sh.sleep - 0.7f) * 4));
                int zcol = ((lum * 3 / 4) << 16) | ((lum * 4 / 5) << 8) | lum;
                put_text(zr, zc, ph > 0.5f ? "Z" : "z", zcol & 0xfcfcfc, -2);
            }
        }
        if (sh.dizzy > 0.3f) {
            for (int i = 0; i < 6; i++) {
                float a = (float)T * 2.5f + i * 1.0472f;
                int zr = (int)(TH * 0.10f + sinf(a) * TH * 0.05f);
                int zc = (int)(TW * 0.5f + cosf(a) * TW * 0.25f);
                put_text(zr, zc, (i & 1) ? "\xe2\x9c\xa6" : "*", 0xfce060, -2);
            }
        }
        if (eLove > 0.5f) {
            for (int i = 0; i < 4; i++) {
                float ph = fmodf((float)T * 0.25f + i * 0.25f, 1.0f);
                int zr = (int)(TH * (0.85f - 0.7f * ph));
                int zc = (int)(TW * (0.08f + 0.84f * hash3(i, (int)((float)T * 0.25f + i * 0.25f), 3)) + sinf(ph * 9 + i) * 2);
                put_text(zr, zc, "\xe2\x99\xa5", 0xf04870, -2);
            }
        }

        if (toast_until > tnow) {
            int len = 0;
            for (const char *p = toast; *p; p++) if ((*p & 0xc0) != 0x80) len++;
            put_text(1, (TW - len) / 2, toast, 0xf0f0f0, 0x202028);
        }
        if (show_help) {
            char L[24][160];
            int nl = 0;
            snprintf(L[nl++], 160, "            ЖИВЫЕ ГЛАЗА — всё управление");
            snprintf(L[nl++], 160, " ");
            snprintf(L[nl++], 160, "  мышь          следит за курсором");
            snprintf(L[nl++], 160, "  клик / ПКМ    вздрагивает / подмигивает");
            snprintf(L[nl++], 160, "  круги мышью   гипноз и головокружение");
            snprintf(L[nl++], 160, "  мышь на глаз  злится, потом плачет");
            snprintf(L[nl++], 160, "  1-9  эмоция: %s  (8 больно, 9 страшно)", EMO[emo].name);
            snprintf(L[nl++], 160, "  клик в глаз    больно, 3 раза — лопнет сосуд");
            snprintf(L[nl++], 160, "  мышь резко к глазу   испугается и задрожит");
            snprintf(L[nl++], 160, "  c  радужка: %-10s x  разные глаза", PAL[pal].name);
            snprintf(L[nl++], 160, "  s  кожа: %-13s k  макияж: %s", SKIN[skin].name, MAKEUPNAME[makeup]);
            snprintf(L[nl++], 160, "  l  свет: %-13s w  погода: %s", LIGHTNAME[LIGHT], WEATHERNAME[WEATHER]);
            snprintf(L[nl++], 160, "  e  один/два глаза     f  фонарик: %s", flash_on ? "вкл" : "выкл");
            snprintf(L[nl++], 160, "  r  закатить глаза     b  поиграть бровями");
            snprintf(L[nl++], 160, "  t  слеза  пробел  моргнуть  a  автопилот: %s", autopilot ? "вкл" : "выкл");
            snprintf(L[nl++], 160, "  d  трип: психоделика/калейдоскоп");
            snprintf(L[nl++], 160, "  p  лимит fps: %d        v  счётчик fps", FPSCAP[fps_i]);
            if (WINDOW_MODE) snprintf(L[nl++], 160, "  z  полный экран");
            else {
                snprintf(L[nl++], 160, "  m  стиль: %s", MODENAME[MODE]);
                snprintf(L[nl++], 160, "  g  реалистичное окно (без ascii)");
            }
            snprintf(L[nl++], 160, "  h  закрыть            q  выход");
            int wmax = 0;
            for (int i = 0; i < nl; i++) {
                int len = 0;
                for (const char *q = L[i]; *q; q++) if ((*q & 0xc0) != 0x80) len++;
                if (len > wmax) wmax = len;
            }
            wmax += 2;
            int r0 = (TH - nl) / 2, c0 = (TW - wmax) / 2;
            for (int i = 0; i < nl; i++) {
                char pad[200];
                memset(pad, ' ', wmax);
                pad[wmax] = 0;
                put_text(r0 + i, c0, pad, 0xd0d0d8, 0x0c0c12);
                put_text(r0 + i, c0, L[i], i == 0 ? 0xf8d070 : 0xd0d0d8, 0x0c0c12);
            }
        } else if (hint_until > tnow) {
            put_text(TH - 1, 1, WINDOW_MODE ? " h — все функции и клавиши · z — полный экран " : " h — все функции · g — реалистичное окно без ascii ", 0xc8c8d0, 0x101014);
        }

        if (show_fps) {
            char fl2[160];
            if (WINDOW_MODE)
                snprintf(fl2, sizeof fl2, " %3.0f fps · лимит %d · кадр %.1f мс · разрешение %dx%d ",
                         fps_now, FPSCAP[fps_i], ema_work, SW, SH);
            else
                snprintf(fl2, sizeof fl2, " %3.0f fps · лимит %d · расчёт %.1f мс · вывод %.1f мс · %zu КБ · качество %d ",
                         fps_now, FPSCAP[fps_i], ema_work, ema_write, LAST_BYTES / 1024, 4 - qlevel);
            put_text(0, 0, fl2, 0x90f090, 0x0a140a);
        }

        double work_ms = (now_s() - tnow) * 1000;
        if (WINDOW_MODE) present_frame();
        else flush_cells();
        ema_write = ema_write * 0.9 + LAST_WRITE_MS * 0.1;
        ema_work = ema_work * 0.9 + work_ms * 0.1;
        DBG_WORK = ema_work;
        fps_frames++;
        if (tnow - fps_t0 >= 0.5) { fps_now = fps_frames / (float)(tnow - fps_t0); fps_frames = 0; fps_t0 = tnow; }
        /* окно: авто-разрешение, чтобы держать частоту кадров */
        if (WINDOW_MODE) {
            double budget = 1000.0 / FPSCAP[fps_i];
            float maxs = (float)WIN_BACKING;
            if (tnow > q_cd && T > 1.0) {
                float want = RSCALE * sqrtf((float)(budget * 0.75 / fmax(ema_work, 0.3)));
                want = fminf(maxs, fmaxf(0.35f, want));
                if (fabsf(want - RSCALE) > 0.06f * RSCALE) {
                    RSCALE = RSCALE + (want - RSCALE) * 0.6f;
                    RESIZED = 1; q_cd = tnow + 0.5; ema_work = budget * 0.75;
                }
            }
        } else
        /* авто-качество: если терминал не успевает, шлём меньше данных */
        {
            double budget = 1000.0 / FPSCAP[fps_i];
            int minq = TRIP ? 1 : 0;
            if (tnow > q_cd) {
                if (ema_write > budget * 0.55 && qlevel < 3) { qlevel++; q_cd = tnow + 1.0; }
                else if (ema_write < budget * 0.15 && qlevel > minq) { qlevel--; q_cd = tnow + 3.0; }
            }
            if (qlevel < minq) qlevel = minq;
            static const int MASKS[] = {~3, ~7, ~15, ~15}, TOLS[] = {8, 14, 24, 24};
            QMASK = MASKS[qlevel];
            QTOL = TOLS[qlevel];
            if (OUT256 != (qlevel == 3)) { OUT256 = qlevel == 3; FULL_REDRAW = 1; }
        }

        double wait = 1.0 / FPSCAP[fps_i] - (now_s() - tnow);
        if (wait < 0.001) wait = 0.001;
        fd_set fs;
        FD_ZERO(&fs);
        FD_SET(INFD, &fs);
        struct timeval tv = {0, (int)(wait * 1e6)};
        if (select(INFD + 1, &fs, NULL, NULL, &tv) > 0) {
            char kb[64];
            ssize_t n = read(INFD, kb, sizeof kb);
            for (ssize_t i = 0; i < n; i++) {
                char ch = kb[i];
                int changed = 1;
                if (ch == 'q' || ch == 'Q' || (ch == 27 && n == 1)) QUIT = 1;
                else if (ch == ' ') { if (blink_start < 0) next_blink = tnow; changed = 0; }
                else if (ch == 'c' || ch == 'C') { pal = (pal + 1) % NPAL; snprintf(toast, sizeof toast, "  радужка: %s  ", PAL[pal].name); }
                else if (ch == 'x' || ch == 'X') { hetero = !hetero; if (!TWO_EYES) TWO_EYES = 1; snprintf(toast, sizeof toast, "  гетерохромия: %s  ", hetero ? "да" : "нет"); }
                else if (ch == 's' || ch == 'S') { skin = (skin + 1) % NSKIN; snprintf(toast, sizeof toast, "  кожа: %s  ", SKIN[skin].name); }
                else if (ch == 'e' || ch == 'E') { TWO_EYES = !TWO_EYES; snprintf(toast, sizeof toast, "  %s  ", TWO_EYES ? "два глаза" : "один глаз"); }
                else if (ch == 'f' || ch == 'F') { flash_on = !flash_on; snprintf(toast, sizeof toast, "  фонарик: %s  ", flash_on ? "вкл — свет за мышкой" : "выкл"); }
                else if (ch == 't' || ch == 'T') { spawn_tear(TWO_EYES ? (urand() < 0.5f) : 0, &EYE[0]); changed = 0; }
                else if (ch >= '1' && ch < '1' + NEMO) { emo = ch - '1'; snprintf(toast, sizeof toast, "  эмоция: %s  ", EMO[emo].name); last_move = tnow; }
                else if (ch == 'g' || ch == 'G') { if (!WINDOW_MODE) launch_window_process(); snprintf(toast, sizeof toast, "  открываю реалистичное окно…  "); }
                else if (ch == 'm' || ch == 'M') { MODE = (MODE + 1) % NMODE; if (!WINDOW_MODE) write(1, "\x1b[0m\x1b[2J", 8); snprintf(toast, sizeof toast, "  стиль: %s  ", MODENAME[MODE]); }
                else if (ch == 'h' || ch == 'H') { show_help = !show_help; hint_until = 0; changed = 0; FULL_REDRAW = 1; }
                else if (ch == 'k' || ch == 'K') { makeup = (makeup + 1) % NMAKEUP; snprintf(toast, sizeof toast, "  макияж: %s  ", MAKEUPNAME[makeup]); }
                else if (ch == 'l' || ch == 'L') { LIGHT = (LIGHT + 1) % NLIGHT; snprintf(toast, sizeof toast, "  свет: %s  ", LIGHTNAME[LIGHT]); }
                else if (ch == 'w' || ch == 'W') { WEATHER = (WEATHER + 1) % NWEATHER; weather_init(); snprintf(toast, sizeof toast, "  погода: %s  ", WEATHERNAME[WEATHER]); }
                else if (ch == 'r' || ch == 'R') { roll_t = tnow; last_move = tnow; changed = 0; }
                else if (ch == 'b' || ch == 'B') { bflash_t = tnow; last_move = tnow; changed = 0; }
                else if (ch == 'd' || ch == 'D') { TRIP = (TRIP + 1) % 3; static const char *TN[] = {"выкл", "психоделика", "калейдоскоп"}; snprintf(toast, sizeof toast, "  трип: %s  ", TN[TRIP]); }
                else if (ch == 'p' || ch == 'P') { fps_i = (fps_i + 1) % 3; snprintf(toast, sizeof toast, "  лимит кадров: %d fps  ", FPSCAP[fps_i]); }
                else if (ch == 'v' || ch == 'V') { show_fps = !show_fps; changed = 0; FULL_REDRAW = 1; }
                else if (ch == 'a' || ch == 'A') { autopilot = !autopilot; next_auto = tnow + 1; snprintf(toast, sizeof toast, "  автопилот: %s  ", autopilot ? "вкл" : "выкл"); }
                else changed = 0;
                if (changed) { toast_until = tnow + 2.0; FULL_REDRAW = 1; }
            }
        }
    }
}

/* ───────────────────────────── окно macOS ───────────────────────────── */

#ifdef __OBJC__
#import <QuartzCore/QuartzCore.h>
@interface HudView : NSView
@end
@implementation HudView
- (BOOL)isFlipped { return YES; }
- (NSView *)hitTest:(NSPoint)p { return nil; }
- (void)drawRect:(NSRect)dirty {
    NSRect b = self.bounds;
    pthread_mutex_lock(&FRAME_MX);
    CGFloat cw = b.size.width / HUD_TW, chh = b.size.height / HUD_TH;
    CGFloat fs = fmin(cw / 0.602, chh * 0.8);
    NSFont *font = [NSFont fontWithName:@"Menlo" size:fs] ?: [NSFont monospacedSystemFontOfSize:fs weight:NSFontWeightRegular];
    for (int i = 0; i < NHUDF; i++) {
        HudItem *h = &HUDF[i];
        NSString *str = [NSString stringWithUTF8String:h->txt];
        if (!str) continue;
        NSRect rr = NSMakeRect(h->x * cw, h->y * chh, str.length * fs * 0.602, chh);
        if (h->bg >= 0) {
            [[NSColor colorWithSRGBRed:((h->bg >> 16) & 255) / 255.0 green:((h->bg >> 8) & 255) / 255.0 blue:(h->bg & 255) / 255.0 alpha:0.85] setFill];
            NSRectFillUsingOperation(rr, NSCompositingOperationSourceOver);
        }
        NSColor *fc = [NSColor colorWithSRGBRed:((h->fg >> 16) & 255) / 255.0 green:((h->fg >> 8) & 255) / 255.0 blue:(h->fg & 255) / 255.0 alpha:1];
        [str drawAtPoint:NSMakePoint(rr.origin.x, rr.origin.y + (chh - fs * 1.2) * 0.5)
          withAttributes:@{NSFontAttributeName: font, NSForegroundColorAttributeName: fc}];
    }
    pthread_mutex_unlock(&FRAME_MX);
}
@end

static int KEYPIPE[2];
static unsigned HUD_SIG_SHOWN = 1;

@interface EyeView : NSView
@property (strong) HudView *hud;
@end

@implementation EyeView
- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)isOpaque { return YES; }
- (BOOL)wantsUpdateLayer { return YES; }
- (void)keyDown:(NSEvent *)e {
    NSString *ch = e.charactersIgnoringModifiers;
    if ([ch isEqualToString:@"z"] || [ch isEqualToString:@"Z"]) { [self.window toggleFullScreen:nil]; return; }
    if (e.keyCode == 53) { char c = 27; write(KEYPIPE[1], &c, 1); return; }
    const char *u = ch.UTF8String;
    if (u && *u) write(KEYPIPE[1], u, strlen(u));
}
- (void)updateGeometry {
    NSRect r = [self.window convertRectToScreen:[self convertRect:self.bounds toView:nil]];
    CGFloat H = NSScreen.screens[0].frame.size.height;
    WIN_RECT = CGRectMake(r.origin.x, H - (r.origin.y + r.size.height), r.size.width, r.size.height);
    WIN_BACKING = self.window.backingScaleFactor > 0 ? self.window.backingScaleFactor : 2.0;
}
- (void)setFrameSize:(NSSize)sz {
    [super setFrameSize:sz];
    self.hud.frame = self.bounds;
    WIN_PW = sz.width; WIN_PH = sz.height;
    RESIZED = 1;
}
- (void)showFrame {
    [self updateGeometry];
    CGImageRef img = NULL;
    unsigned sig = 0;
    pthread_mutex_lock(&FRAME_MX);
    if (RGBA_FRONT && FRONT_W > 0) {
        CGColorSpaceRef cs = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        CFDataRef data = CFDataCreate(NULL, RGBA_FRONT, (CFIndex)FRONT_W * FRONT_H * 4);
        CGDataProviderRef dp = CGDataProviderCreateWithCFData(data);
        img = CGImageCreate(FRONT_W, FRONT_H, 8, 32, FRONT_W * 4, cs,
                            kCGImageAlphaNoneSkipLast | kCGBitmapByteOrderDefault, dp, NULL, false, kCGRenderingIntentDefault);
        CGDataProviderRelease(dp);
        CFRelease(data);
        CGColorSpaceRelease(cs);
    }
    sig = 2166136261u;
    for (int i = 0; i < NHUDF; i++) {
        const unsigned char *q = (const unsigned char *)&HUDF[i];
        for (size_t k = 0; k < sizeof(HudItem); k++) sig = (sig ^ q[k]) * 16777619u;
    }
    sig ^= (unsigned)NHUDF * 7919u;
    pthread_mutex_unlock(&FRAME_MX);
    if (img) {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        self.layer.contents = (__bridge id)img;
        [CATransaction commit];
        CGImageRelease(img);
    }
    if (sig != HUD_SIG_SHOWN) { HUD_SIG_SHOWN = sig; [self.hud setNeedsDisplay:YES]; }
}
@end

@interface EyeAppDelegate : NSObject <NSApplicationDelegate>
@end
@implementation EyeAppDelegate
- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)a { return YES; }
@end

static EyeView *THE_VIEW;
static void request_redraw_main(void) {
    static volatile int pending = 0;
    if (pending) return;
    pending = 1;
    dispatch_async(dispatch_get_main_queue(), ^{ [THE_VIEW showFrame]; pending = 0; });
}

static int run_window(void) {
    @autoreleasepool {
        WINDOW_MODE = 1;
        pipe(KEYPIPE);
        INFD = KEYPIPE[0];
        [NSApplication sharedApplication];
        static id activity;
        activity = [[NSProcessInfo processInfo] beginActivityWithOptions:NSActivityUserInitiated | NSActivityLatencyCritical reason:@"live eye animation"];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
        NSMenu *bar = [NSMenu new];
        NSMenuItem *appItem = [NSMenuItem new];
        [bar addItem:appItem];
        NSMenu *appMenu = [NSMenu new];
        [appMenu addItemWithTitle:@"Полный экран" action:@selector(toggleFullScreen:) keyEquivalent:@"f"];
        [appMenu addItemWithTitle:@"Выход" action:@selector(terminate:) keyEquivalent:@"q"];
        appItem.submenu = appMenu;
        NSApp.mainMenu = bar;

        NSRect fr = NSMakeRect(0, 0, 1100, 640);
        NSWindow *w = [[NSWindow alloc] initWithContentRect:fr
                                                  styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                                                            NSWindowStyleMaskResizable | NSWindowStyleMaskMiniaturizable
                                                    backing:NSBackingStoreBuffered defer:NO];
        w.title = @"Живые глаза";
        w.backgroundColor = NSColor.blackColor;
        w.collectionBehavior = NSWindowCollectionBehaviorFullScreenPrimary;
        EyeView *v = [[EyeView alloc] initWithFrame:fr];
        v.wantsLayer = YES;
        v.layer.backgroundColor = CGColorGetConstantColor(kCGColorBlack);
        v.layer.contentsGravity = kCAGravityResize;
        v.layer.magnificationFilter = kCAFilterLinear;
        v.layer.minificationFilter = kCAFilterLinear;
        v.layerContentsRedrawPolicy = NSViewLayerContentsRedrawNever;
        HudView *hv = [[HudView alloc] initWithFrame:v.bounds];
        hv.wantsLayer = YES;
        v.hud = hv;
        [v addSubview:hv];
        THE_VIEW = v;
        w.contentView = v;
        [w center];
        [w makeKeyAndOrderFront:nil];
        [w makeFirstResponder:v];
        WIN_PW = fr.size.width; WIN_PH = fr.size.height;
        [v updateGeometry];
        RSCALE = 1.0f;
        REQUEST_REDRAW = request_redraw_main;
        EyeAppDelegate *d = [EyeAppDelegate new];
        NSApp.delegate = d;
        [NSApp activateIgnoringOtherApps:YES];
        [NSThread detachNewThreadWithBlock:^{
            pthread_set_qos_class_self_np(QOS_CLASS_USER_INTERACTIVE, 0);
            sim_loop();
            dispatch_async(dispatch_get_main_queue(), ^{ [NSApp terminate:nil]; });
        }];
        [NSApp run];
    }
    return 0;
}
#else
static int run_window(void) { fprintf(stderr, "Соберите как Objective-C (eye.m), чтобы был режим окна.\n"); return 1; }
#endif
