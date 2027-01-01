#include "badge.h"

/* Standalone C, with no browser or board dependencies. Each tick is a badge frame. */
static Column fb[WIDTH];
static char label[2 * MESSAGE_SIZE];
static int scene, count, pinned, direction, inverted, boost, lane, storm, wind;
static uint32_t last_pet, anchor;
static int offset;
int rotation;
static int scroll;
static int a, b;

void layout(int turn, int scroll_mode) {
    rotation = turn;
    scroll = scroll_mode;
    anchor = offset = 0;
}

char *message(void) { return label; }

static int length(void) {
    int n = 0;
    while (n < MESSAGE_SIZE - 1 && label[n]) ++n;
    return n;
}

/* Distance in pixels before the marquee repeats, before frame sampling. */
int scroll_distance(void) {
    if (scroll == TWO_LINES || scroll == OPPOSITE) {
        int top = small_width(label, MESSAGE_SIZE - 1);
        int bottom = small_width(label + MESSAGE_SIZE, MESSAGE_SIZE - 1);
        int cycle = (top > bottom ? top : bottom) + 6;
        int width = rotation ? HEIGHT : WIDTH;
        return cycle < width ? width : cycle;
    }
    if (scroll == VERTICAL) {
        int n = length(), per_line = rotation ? 1 : 7;
        return ((n + per_line - 1) / per_line + 1) * 10;
    }
    return 6 * length() + 8;
}

/* Internal phase units describe motion, not frames stored on the badge. */
static int steps(void) {
    if (scene >= LAVA) return gallery_steps(scene);
    if (scene == MARQUEE) return scroll_distance();
    if (scene == SPACE) return WIDTH;
    if (scene == RAIN) return 48;
    return 32;
}

/* Preserve the original gallery frame counts and sampling independently
   of the editor's playback rate. */
int period(void) {
    int length = steps();
    if (scene == CAT || scene == MARQUEE || scene == SPACE)
        return length < MAX_FRAMES ? length : MAX_FRAMES;
    int frames = (length * 9 + 8) / 16;
    return frames < MAX_FRAMES ? frames : MAX_FRAMES;
}

static int phase(uint32_t tick) {
    int frames = period(), length = steps();
    int pos = ((int)(tick % frames) * length + frames / 2) / frames;
    /* Start Dissolve on the last frame of solid text. */
    return scene == DISSOLVE ? (pos + 6) % length : pos;
}

void reset(int which) {
    scene = which >= 0 && which < SCENE_COUNT ? which : CAT;
    a = b = 0;
    count = pinned = inverted = boost = offset = storm = wind = 0;
    anchor = last_pet = 0;
    direction = 1;
    lane = 1;
}

static int position(uint32_t tick) {
    int n = period();
    int delta = (int)((tick - anchor) % n);
    return (offset + n + delta * direction) % n;
}

void press(int key, uint32_t tick) {
    if (scene >= LAVA) {
        int states = scene == BATTERY ? 3 : scene == GRAVITY ? 4 : 2;
        if (key == KEY_A) a = (a + 1) % states;
        else b = !b;
    } else if (scene == CAT) {
        if (key == KEY_A) {
            count = count % 999 + 1;
            last_pet = tick;
        } else pinned = !pinned;
    } else if (scene == MARQUEE) {
        if (key == KEY_A) {
            offset = position(tick);
            anchor = tick;
            direction = -direction;
        } else inverted = !inverted;
    } else if (scene == SPACE) {
        if (key == KEY_A) boost = !boost;
        else lane = (lane + 1) % 3;
    } else if (scene == RAIN) {
        if (key == KEY_A) storm = !storm;
        else wind = wind == 0 ? 1 : wind == 1 ? -1 : 0;
    }
}

int control(int key) {
    switch (scene) {
        case CAT: return key == KEY_A ? count : pinned;
        case MARQUEE: return key == KEY_A ? direction : inverted;
        case SPACE: return key == KEY_A ? boost : lane;
        case RAIN: return key == KEY_A ? storm : wind;
        default: return key == KEY_A ? a : b;
    }
}

static void stamp(int x, int y, const char *const *rows) {
    for (int j = 0; rows[j]; ++j)
        for (int i = 0; rows[j][i]; ++i)
            if (rows[j][i] == '#') pixel(fb, x + i, y + j);
}

static void stacked(int y, const char *s) {
    for (; *s; ++s, y += 8) {
        char one[] = {*s, 0};
        text(fb, 3, y, one);
    }
}

static void cat(uint32_t tick) {
    static const char *const head[] = {
        "...#.........#...", "...##.......##...", "...#.#######.#...",
        "..#...........#..", "..#...........#..", "###...........###",
        "..#.....#.....#..", "###...#.#.#...###", "...#...#.#...#...",
        "....#.......#....", ".....#######.....", 0
    };
    static const char *const big[] = {
        ".##.##.", "#######", "#######", "#######", ".#####.", "..###..", "...#...", 0
    };
    static const char *const small[] = {".#.#.", "#####", "#####", ".###.", "..#..", 0};
    static const char *const narrow[] = {
        ".#.......#.", ".##.....##.", ".#.#####.#.", "#.........#",
        "#.........#", "#.........#", "#....#....#", ".#..#.#..#.",
        "..#######..", 0
    };
    unsigned frame = tick % 32, age = tick - last_pet;
    int happy = count && age < 16;
    stamp(0, 0, rotation ? narrow : head);
    int start = rotation ? 3 : 5;
    for (int x = start; x <= (rotation ? 7 : 11); x += rotation ? 4 : 6) {
        if (happy || frame == 9 || frame == 28) {
            pixel(fb, x - 1, 5);
            pixel(fb, x, happy ? 4 : 5);
            pixel(fb, x + 1, 5);
        } else {
            int eye = x + (frame >= 10 && frame < 21);
            pixel(fb, eye, 4);
            pixel(fb, eye, 5);
        }
    }
    if (!happy && !pinned) {
        int n = length() > 4 ? 4 : length();
        char greeting[5] = {0};
        for (int i = 0; i < n; ++i) greeting[i] = label[i];
        if (rotation) stacked(28 - n * 4, greeting);
        else text(fb, 32 - n * 3, 2, greeting);
        return;
    }
    char digits[4] = {0};
    int i = 3, value = count;
    do {
        digits[--i] = (char)('0' + value % 10);
        value /= 10;
    } while (value);
    int x = rotation ? 2 : 18 + i * 3;
    int y = rotation ? 11 : 2;
    if (happy && (age < 2 || age == 4 || age == 5)) stamp(x, y, big);
    else stamp(x + 1, y + 1, small);
    if (rotation) stacked(20 + i * 4, digits + i);
    else text(fb, x + 9, 2, digits + i);
}

static void marquee(uint32_t tick) {
    int w = rotation ? HEIGHT : WIDTH, h = rotation ? WIDTH : HEIGHT;
    int pos = phase(position(tick)), cycle = steps();
    if (scroll == TWO_LINES || scroll == OPPOSITE) {
        /* Both rows share a period so they wrap together even at unequal lengths. */
        for (int row = 0; row < 2; row++) {
            const char *s = label + row * MESSAGE_SIZE;
            int width = small_width(s, MESSAGE_SIZE - 1);
            int start = width < w ? (w - width) / 2 : 0;
            int shift = row && scroll == OPPOSITE ? pos : -pos;
            int x = (start + shift + cycle) % cycle;
            for (x -= cycle; x < w; x += cycle)
                small_at(fb, x, (h - 11) / 2 + 6 * row, s, MESSAGE_SIZE - 1, 1);
        }
    } else if (scroll == VERTICAL) {
        int n = length(), per_line = rotation ? 1 : 7;
        for (int top = 2 - pos; top < h; top += cycle) {
            for (int k = 0; k < n; k += per_line) {
                int y = top + k / per_line * 10;
                if (y < -6 || y >= h) continue;
                char row[8] = {0};
                int len = n - k < per_line ? n - k : per_line;
                for (int j = 0; j < len; ++j) row[j] = label[k+j];
                text(fb, (w + 1 - 6 * len) / 2, y, row);
            }
        }
    } else {
        for (int x = -pos; x < w; x += cycle) text(fb, x, (h - 7) / 2, label);
    }
    if (inverted)
        for (int x = 0; x < WIDTH; ++x) fb[x] ^= (1u << HEIGHT) - 1;
}

/* The rocket travels along the long axis, always pointing right or up. */
static void flight_pixel(int x, int y) {
    if (rotation) pixel(fb, y, WIDTH - 1 - x);
    else pixel(fb, x, y);
}

static void spaceflight(uint32_t tick) {
    static const char *const ship[] = {
        "...##......", "..#.#####..", ".##...##.#.", "###...##..#",
        ".##......#.", "..#.#####..", "...##......", 0
    };
    int y = lane * 2;
    for (int i = 0; i < 13; ++i) {
        int row = (i * 7 + 4) % HEIGHT;
        int speed = 1 + i % 3;
        int x = (i * 17 + 3 + WIDTH * 12 - (int)(tick % WIDTH) * speed * (boost ? 4 : 1)) % WIDTH;
        for (int j = 0; j < (boost ? speed + 1 : 1); ++j) {
            int col = (x + j) % WIDTH;
            if (col > 21 || row < y || row > y + 6) flight_pixel(col, row);
        }
    }
    for (int j = 0; ship[j]; ++j)
        for (int i = 0; ship[j][i]; ++i)
            if (ship[j][i] == '#') flight_pixel(10 + i, y + j);
    for (int i = 0; i < (boost ? 7 : 3) + (int)(tick % 2); ++i) flight_pixel(8 - i, y + 3);
    flight_pixel(8, y + 2);
    flight_pixel(8, y + 4);
}

static void rain(uint32_t tick) {
    /* A staggered loop of accelerating drops and two-pixel splashes. */
    int w = rotation ? HEIGHT : WIDTH, h = rotation ? WIDTH : HEIGHT;
    int fall = rotation ? 14 : 6;
    int drops = (rotation ? 7 : 13) * (storm ? 2 : 1);
    for (int i = 0; i < drops; i++) {
        int t = ((int)(tick % 48) + i * 7) % (i % 3 ? 24 : 16);
        int x = (w * 2 + i * 17 + 3 + wind * (t / 3)) % w;
        if (t < fall) {
            int y = h * t * (t + fall) / (2 * fall * fall);
            pixel(fb, x, y);
            if (t > 1) pixel(fb, x, y - 1);
            if (rotation && t > 7) pixel(fb, x, y - 2);
        } else if (t == fall) {
            pixel(fb, x, h - 1);
            pixel(fb, x - 1, h - 1);
            pixel(fb, x + 1, h - 1);
        } else if (t <= fall + 2) {
            int radius = t - fall;
            pixel(fb, x - radius, h - 4 + radius);
            pixel(fb, x + radius, h - 4 + radius);
        }
    }
}

const Column *render(uint32_t tick) {
    for (int i = 0; i < WIDTH; ++i) fb[i] = 0;
    switch (scene) {
        case CAT: cat(tick); break;
        case MARQUEE: marquee(tick); break;
        case SPACE: spaceflight(phase(tick)); break;
        case RAIN: rain(phase(tick)); break;
        default: gallery_frame(fb, scene, phase(tick), a, b); break;
    }
    return fb;
}
