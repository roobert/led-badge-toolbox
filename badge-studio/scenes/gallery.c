#include "badge.h"

/* Procedural animation library. No allocations or OS calls. All coordinates
   refer to the current view. axis() is for scenes that use the full length. */
static Column *out;
static int w, h;
static uint32_t seed;
void environment(uint32_t value) { seed = value; }

static int abs_i(int i) { return i < 0 ? -i : i; }
static int min_i(int a, int b) { return a < b ? a : b; }
static int clamp(int x, int lo, int hi) { return x < lo ? lo : x > hi ? hi : x; }
static int sq(int x) { return x * x; }
static unsigned noise(unsigned i) {
    i ^= i >> 16;
    i *= 0x7feb352du;
    i ^= i >> 15;
    i *= 0x846ca68bu;
    return i ^ (i >> 16);
}

/* 64 samples per turn, amplitude 64. */
static int wave(int phase) {
    static const int quarter[] = {0, 6, 12, 19, 24, 30, 36, 41, 45, 49, 53, 56, 59, 61, 63, 64, 64};
    unsigned i = (unsigned)phase & 31;
    int a = quarter[i > 16 ? 32 - i : i];
    return (phase & 32) ? -a : a;
}

static void dot(int x, int y) { pixel(out, x, y); }
static void axis(int cross, int along) {
    if (rotation)
        dot(cross, along);
    else
        dot(along, cross);
}
static void line(int x, int y, int end_x, int end_y) {
    int dx = abs_i(end_x - x), sx = x < end_x ? 1 : -1;
    int dy = -abs_i(end_y - y), sy = y < end_y ? 1 : -1;
    int error = dx + dy;
    for (;;) {
        dot(x, y);
        if (x == end_x && y == end_y) break;
        int e = error * 2;
        if (e >= dy) {
            error += dy;
            x += sx;
        }
        if (e <= dx) {
            error += dx;
            y += sy;
        }
    }
}

static void box(int x, int y, int width, int height) {
    line(x, y, x + width - 1, y);
    line(x, y, x, y + height - 1);
    line(x + width - 1, y, x + width - 1, y + height - 1);
    line(x, y + height - 1, x + width - 1, y + height - 1);
}

/* The blobs share a scalar field, so the neck between two drops narrows
   continuously as they separate. Distances are in quarter-pixel units. */
static void lava(int t, int hot, int outline) {
    int xx[7], yy[7], strength[7];
    int n = hot ? 7 : 5;
    for (int i = 0; i < n; ++i) {
        int phase = t * (hot ? 2 : 1) + i * 13;
        xx[i] = 20 + 13 * wave(2 * phase + 21 * i) / 64;
        yy[i] = 86 + 80 * wave(phase) / 64;
        strength[i] = sq(8 + (i * 3) % 6 + wave(phase * 3) / 32);
    }
    for (int y = 0; y < 44; ++y) {
        for (int x = 0; x < 11; ++x) {
            int field = 0;
            for (int i = 0; i < n; ++i)
                field += 256 * strength[i] / (sq(4 * x - xx[i]) + sq(4 * y - yy[i]) + 4);
            if (field > 260 && (!outline || field < 560)) axis(x, y);
        }
    }
}

static void deep(int t, int teeth, int bubbles) {
    /* The lure is the only thing visible until its stalk catches the light. */
    static const char *const fish[] = {"..##...##..", ".#.##.##.#.", "#..#...#..#", "#.........#",
                                       "#.........#", "#..#...#..#", ".#.#####.#.", ".#########.",
                                       ".##..##..##", ".##..##..##", ".#########.", "#.#######.#",
                                       "#..#####..#", "...#####...", "....###....", ".....#....."};
    int v = (t + 16) % 80;
    int lure = v < 32 ? 1 + v * 3 / 4 : 25 + wave(2 * v) / 40;
    int jaw = v < 48 ? 52 - (v - 24) * 9 / 8 : 25 - (v - 48) * 2;
    lure = min_i(lure, jaw - 4);
    if (v >= 67) {
        axis(3, 41 - (v - 67) * 3);
        axis(7, 46 - (v - 67) * 2);
    }
    int cross = 5 + wave(2 * v) / 30;
    if (bubbles)
        for (int i = 0; i < 10; i++)
            axis(i % 2 ? 10 : 0, (i * 19 + 160 - v * 2) % 44);
    axis(cross, lure);
    if (v >= 24 && v < 51) {
        axis(cross - 1, lure);
        axis(cross + 1, lure);
        axis(cross, lure - 1);
        axis(cross, lure + 1);
    }
    if (v >= 32) {
        int edge = v < 45 ? 9 : 10;
        for (int j = 0; j < 16; ++j)
            for (int i = 0; i < 11; ++i)
                if (fish[j][i] == '#' || (teeth && (j == 2 || j == 5) && i % 2 == 1))
                    axis(i, jaw + j);
        for (int x = cross + 1; x < edge; x++)
            axis(x, lure - 2);
        for (int y = lure - 1; y < jaw + 5; y++)
            axis(edge, y);
        for (int i = -2; i <= 2; i++) {
            axis(5 + i + wave(4 * v) / 50, jaw + 16 + abs_i(i));
            axis(5 + i + wave(4 * v) / 50, jaw + 17 + abs_i(i));
        }
    }
}

static void hourglass(int t, int backwards, int extra) {
    int v = (t + (backwards ? 48 : 0)) % 96;
    int total = extra ? 94 : 47;
    int grains = (v < 48 ? v : 95 - v) * (extra ? 2 : 1);
    for (int side = 0; side < 2; ++side) {
        for (int y = 0; y < 21; y++) {
            int r = min_i(5, 1 + (20 - y) / 2), pos = side ? 43 - y : y;
            axis(5 - r, pos);
            axis(5 + r, pos);
            if (y == 0)
                for (int x = 1; x < 10; x++)
                    axis(x, pos);
        }
    }
    /* Fill both piles from the bottom. Each grain leaving the top lands below. */
    int remaining = total - grains;
    for (int y = 19; y > 0 && remaining; --y) {
        int r = min_i(4, (20 - y) / 2);
        for (int x = -r; x <= r && remaining; x++, remaining--)
            axis(5 + x, y);
    }
    int landed = grains;
    for (int y = 42; y > 25 && landed; --y) {
        for (int i = 0; i < 9 && landed; i++, landed--)
            axis(5 + (i % 2 ? 1 : -1) * ((i + 1) / 2), y);
    }
    for (int i = 0; i < 4; i++)
        axis(5, 20 + (grains * 2 + i * 5) % 18);
}

static void title(Column *dest, const char *s) {
    int n = 0;
    while (s[n] && n < (rotation ? 5 : 7))
        ++n;
    for (int i = 0; i < n; i++) {
        char one[] = {s[i], 0};
        if (rotation)
            text(dest, 3, 22 - n * 4 + i * 8, one);
        else
            text(dest, 22 - n * 3 + 6 * i, 2, one);
    }
}

static int sample(const Column *f, int x, int y) {
    int col = rotation == LEFT ? 43 - y : rotation == RIGHT ? y : x;
    int row = rotation == LEFT ? x : rotation == RIGHT ? 10 - x : y;
    return (f[col] >> row) & 1;
}

static void waterfall(int t, int dense, int symbol) {
    Column mask[WIDTH] = {0};
    int d = abs_i(t - 32);
    if (d < 21) title(mask, symbol ? "CODE" : "40C3");
    for (int x = 0; x < w; x++) {
        unsigned z = noise(x + 14);
        int length = 3 + (int)(z % 7);
        int trail = (int)(z % 64) + t * (1 + x % 3);
        /* Each stream stops at a slightly different time to form the letters.
           Release the same pixels down the column once the message has held. */
        int distance = clamp(d - 6 - (int)(z % 5), 0, 10);
        int offset = (t < 32 ? -1 : 1) * (distance * distance * h / 100);
        for (int y = 0; y < h; y++) {
            if (sample(mask, x, y)) dot(x, y + offset);
            int dy = (trail + 64 - y) % 16;
            if (dy < length && (dense || (z & 1)) && (noise(y + trail / 5 + x * 137) % 3) &&
                (distance > 4 || x < 2 || x > w - 3))
                dot(x, y);
        }
    }
}

static void lightning(int t, int fork, int storm) {
    int v = t % (storm ? 16 : 32);
    int x = 5, flash = t / (storm ? 16 : 32);
    for (int y = 0; y < 44; y++) {
        unsigned z = noise(flash * 103 + y / 2);
        int dx = (int)(z % 3) - 1;
        if (x + dx < 1 || x + dx > 9) dx = -dx;
        if ((v < 7 && y <= (v + 1) * 8) || (v >= 7 && noise(y + flash) % 33u > (unsigned)v))
            axis(x, y + (v >= 7 ? (v - 7) / 4 : 0));
        if ((fork || y % 3 == 0) && v >= y / 8 && v < 10 && z % 7 == 0) {
            for (int j = 1; j <= 4; j++)
                axis(x + (x < 5 ? j : -j), y + j + j / 2);
        }
        x += dx;
    }
}

/* Two independent rotations, followed by perspective projection. */
static void wireframe(int t, int spin, int tunnel) {
    int a = spin ? 64 - t : t;
    if (tunnel) {
        for (int i = 0; i < 7; i++) {
            int p = (i * 9 + a * 2) % 64, r = 1 + p * p / 320;
            int x = w / 2 + wave(a + p / 3) * w / 240, y = h / 2 + wave(a * 2 + p / 2) * h / 260;
            box(x - r, y - r, 2 * r + 1, 2 * r + 1);
        }
        return;
    }
    for (int cube = 0; cube < 3; cube++) {
        int u[8], v[8], p = a + cube * 7;
        for (int i = 0; i < 8; i++) {
            /* Keep rotated coordinates in units of 1/64 until projection. */
            int x = (i & 1) ? 1 : -1, y = (i & 2) ? 1 : -1, z = (i & 4) ? 1 : -1;
            int X = x * wave(p + 16) - z * wave(p);
            int depth = z * wave(p + 16) + x * wave(p);
            int Y = y * wave(2 * p + 16) - depth * wave(2 * p) / 64;
            int Z = depth * wave(2 * p + 16) / 64 + y * wave(2 * p);
            int distance = 307 + Z;
            int along = 7 + cube * 15 + (13 * X + (X < 0 ? -1 : 1) * distance / 2) / distance;
            int cross = 5 + (13 * Y + (Y < 0 ? -1 : 1) * distance / 2) / distance;
            u[i] = rotation ? cross : along;
            v[i] = rotation ? along : cross;
            for (int bit = 1; bit < 8; bit *= 2) {
                if (i & bit) line(u[i], v[i], u[i ^ bit], v[i ^ bit]);
            }
        }
    }
}

static void dissolve(int t, int swirl, int reverse) {
    Column mask[WIDTH] = {0};
    title(mask, *message() ? message() : "40C3");
    int phase = 32 - abs_i(32 - t);
    if (reverse) phase = 32 - phase;
    for (int y = 0; y < h; y++)
        for (int x = 0; x < w; x++) {
            if (!sample(mask, x, y)) continue;
            unsigned r = noise(x + 47 * y);
            int f = clamp(phase - 6 - (int)(r % 8), 0, 18);
            int dx = (int)(r % w) - x, dy = (int)((r / 71) % h) - y;
            int sx = swirl ? wave(f * 2 + (int)(r % 64)) * f / 128 : 0;
            int sy = swirl ? wave(f * 2 + 16 + (int)(r % 64)) * f / 128 : 0;
            dot((x + dx * f / 18 + sx + w) % w, (y + dy * f / 18 + sy + h) % h);
        }
}

static void garden(int t, int flowers, int breeze) {
    int plants = rotation ? 2 : 5;
    for (int i = 0; i < plants; i++) {
        int p = (t + i * 17) % 64;
        int maxh = rotation ? 28 + i * 10 : 6 + (i * 3) % 4;
        int high = p < 30 ? maxh * p / 30 : p < 47 ? maxh : maxh * (64 - p) / 17;
        int x = (rotation ? 3 + i * 5 : 4 + i * 9), tip = x;
        int sway = wave(t * 2 + i * 5) / (breeze ? 22 : 50);
        for (int j = 0; j <= high; j++) {
            tip = x + sway * j / maxh;
            dot(tip, h - 1 - j);
            if (j > 0 && j < high - 1 && j % (rotation ? 5 : 3) == 0) {
                int side = j % 2 ? 1 : -1;
                dot(tip + side, h - 2 - j);
                dot(tip + 2 * side, h - 2 - j);
                if (rotation) dot(tip + 2 * side, h - 3 - j);
            }
        }
        if (p >= 28 && p < 49) {
            int y = h - 1 - high;
            for (int j = -1; j <= 1; j += 2) {
                dot(tip + j, y - 1);
                dot(tip + j, y + 1);
                if (flowers) {
                    dot(tip + j * 2, y);
                    dot(tip, y + 2 * j);
                }
            }
        }
        if (p >= 44) {
            int span = p - 44;
            for (int j = -1; j <= 1; j += 2) {
                int dx = j * (span / 3) + (breeze ? span / 4 : 0);
                dot((w + x + dx) % w, h - 1 - maxh + (maxh * span * span) / 400 - span / 4);
            }
        }
    }
}

static void glitch(int t, int lines, int broken) {
    if (t < 52) {
        title(out, "40C3");
        int severity = (broken ? 12 : 0) + t;
        for (int x = 0; x < w; x++)
            for (int y = 0; y < h; y++) {
                unsigned k = noise(y * w + x);
                if ((int)(k % 400) < severity) dot(x, y);
                if (lines && (int)(noise(y + 1000) % 70) < severity / 2) dot(x, y);
            }
    } else if (t < 62) {
        axis(5, 22);
        for (int i = 0; i < (62 - t) * 2; i++) {
            axis(5, 22 - i);
            axis(5, 22 + i);
        }
    } else if (t >= 66) {
        for (int i = 0; i < (t - 66) * 3; i++)
            axis(5, i);
        for (int i = 0; i < 44; i++) {
            axis(3, i);
            axis(7, i);
        }
    }
}

/* Draw one of the two colonies in Contagion. */
static void colony(int cx, int cy, int t, uint32_t gene, int split) {
    int arms = 4 + (int)(gene % 5);
    int radius = 3 + (wave(2 * t) / 40 + 1);
    dot(cx, cy);
    for (int i = 0; i < arms; i++) {
        int a = 64 * i / arms + t;
        int dist = radius + ((gene >> i) & 1);
        int x = cx + wave(a) * dist / 64, y = cy + wave(a + 16) * dist / 64;
        line(cx, cy, x, y);
        if (split) dot(cx + wave(a + 4) * (dist + 2) / 64, cy + wave(a + 20) * (dist + 2) / 64);
    }
}

/* The host supplies two four-bit traits, one for each end of the badge. */
static void contact(int t, int swap, int blend) {
    int left = (int)(seed & 15), right = (int)((seed >> 4) & 15);
    if (swap) {
        int tmp = left;
        left = right;
        right = tmp;
    }
    int d = abs_i(32 - t);
    int reach = 6 + d * 10 / 32;
    if (d < 16) {
        for (int j = 0; j < 5; j++) {
            axis(3 + j, 22 + wave(4 * t + 12 * j) / 14);
            axis(3 + j, 22 - wave(4 * t + 12 * j) / 14);
        }
    }
    int mix = blend || d < 12;
    colony(rotation ? 5 : 22 - reach, rotation ? 22 - reach : 5, t, mix ? left | right : left,
           swap);
    colony(rotation ? 5 : 22 + reach, rotation ? 22 + reach : 5, -t, mix ? left | right : right,
           !swap);
    if (mix)
        for (int i = -reach + 3; i < reach - 2; i++)
            axis(5 + wave(i * 6 + t * 3) / 35, 22 + i);
}

/* Recompute the same granular simulation from its seed at each sample. This
   keeps seeking, pausing and rendering frames out of order deterministic. */
static void gravity(int t, int direction, int extra) {
    int side = direction & 1;
    int cols = side ? h : w, rows = side ? w : h;
    uint8_t sand[WIDTH * HEIGHT];
    for (int i = 0; i < WIDTH * HEIGHT; i++)
        sand[i] = 0;
    int n = extra ? 175 : 84;
    for (int i = 0; i < n; i++)
        sand[(i * 131 + 23) % (cols * (rows / 2))] = 1;
    int cycle = rows == HEIGHT ? 24 : 96;
    int duration = cycle / 2 - abs_i(cycle / 2 - t % cycle);
    for (int step = 0; step < duration; step++) {
        for (int y = rows - 2; y >= 0; y--) {
            for (int k = 0; k < cols; k++) {
                int x = (step & 1) ? k : cols - 1 - k;
                int p = y * cols + x;
                if (!sand[p]) continue;
                int q = p + cols;
                if (sand[q]) {
                    int dx = (noise(p + step) & 1) ? 1 : -1;
                    if (x + dx < 0 || x + dx >= cols || sand[q + dx]) dx = -dx;
                    if (x + dx < 0 || x + dx >= cols || sand[q + dx]) continue;
                    q += dx;
                }
                sand[q] = 1;
                sand[p] = 0;
            }
        }
    }
    for (int y = 0; y < rows; y++)
        for (int x = 0; x < cols; x++)
            if (sand[y * cols + x]) {
                if (direction == 0) dot(x, y);
                if (direction == 1) dot(w - 1 - y, x);
                if (direction == 2) dot(w - 1 - x, h - 1 - y);
                if (direction == 3) dot(y, h - 1 - x);
            }
}

/* Each state has two optional 9-character lines, stored in 10-byte slots. */
static void battery(int t, int state, int style) {
    static const char *const defaults[] = {"COME", "SAY HI!", "QUICK", "CHAT OK", "PLEASE", "NO CHAT"};
    for (int row = 0; row < 2; row++) {
        int slot = state * 2 + row;
        const char *s = message() + 10 * slot;
        if (!*s) s = defaults[slot];
        int n = 0;
        while (n < 9 && s[n]) n++;
        if (!rotation) {
            small_text(out, 6 * row, s, n);
        } else {
            int rows = (n + 2) / 3;
            int y = row ? 45 - 6 * rows : 0;
            for (int i = 0; i < n; i += 3) {
                int count = min_i(3, n - i);
                small_text(out, y, s + i, count);
                y += 6;
            }
        }
    }
    int pos = abs_i(t - 7) * 4 / 7;
    for (int i = 0; i < 2; i++) {
        int offset = i ? pos : -pos;
        int x = rotation ? 5 + offset : i * 43;
        int y = rotation ? 21 : 5 + offset;
        dot(x, y);
        if (style) dot(x, y + 1);
    }
}

typedef void (*Animation)(int tick, int a, int b);
static const struct {
    Animation draw;
    uint8_t steps;
} library[SCENE_COUNT] = {
    [LAVA] = {lava, 64},           [DEEP] = {deep, 80},           [HOURGLASS] = {hourglass, 96},
    [WATERFALL] = {waterfall, 64}, [LIGHTNING] = {lightning, 64}, [WIREFRAME] = {wireframe, 64},
    [DISSOLVE] = {dissolve, 64},   [GARDEN] = {garden, 64},       [GLITCH] = {glitch, 80},
    [CONTACT] = {contact, 64},     [GRAVITY] = {gravity, 96},     [BATTERY] = {battery, 14}
};

int gallery_steps(int scene) {
    return library[scene].steps;
}

void gallery_frame(Column *fb, int scene, uint32_t tick, int a, int b) {
    out = fb;
    w = rotation ? HEIGHT : WIDTH;
    h = rotation ? WIDTH : HEIGHT;
    library[scene].draw((int)tick, a, b);
}
