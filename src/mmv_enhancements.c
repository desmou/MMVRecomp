// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 desmou
/*
 * Mega Man V (USA) game-specific enhancements: weapon quick-switch, automatic
 * save and controller rumble.
 *
 * Rumble follows the game's own sound requests. The game queues each sound it
 * wants at $D1E4-$D1EB and plays the queue right after its per-frame wait, so
 * at that wait the queue holds every sound of the frame: a hit, a destroyed
 * enemy, a charged shot. A hit is scaled by the life it took, and a boss hit is
 * seen in the boss's energy bar. The game itself has no rumble.
 *
 * Both work by borrowing the game's own code. At the game's per-frame wait
 * (a HALT with a known return address) the return address is replaced with
 * the runtime's host-trap address. The trap handler then pushes a short chain
 * of guest return addresses, so the game calls its own routines in order and
 * finally resumes where it would have. No guest RAM is used for code.
 *
 * Addresses are for the ROM with SHA-1 9a7da0e4d3f49e4a0b94e85cd64e28a687d81260.
 * Mega Man World 5 DX 1.6.2 (SHA-1 8019af38b74a639727de44f529ffd8e4deb9aeac)
 * keeps every routine used here at the same address, so the same code serves
 * both. A DX build is compiled with MMV_DX and keeps its own save file.
 */
#include "gbrt.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* ---- Guest addresses ----------------------------------------------------- */

#define PC_AFTER_HALT_GAME_WAIT   0x198Au /* HALT in the main frame wait ($197E) */
#define PC_AFTER_HALT_PLAIN_WAIT  0x19C2u /* HALT in the plain frame wait ($19AE) */
#define RET_GAMEPLAY_LOOP         0x09FFu /* gameplay main loop, after its wait */
#define RET_PASSWORD_LOOP         0x498Cu /* bank $10 password input loop */
#define BANK_PASSWORD             0x10u

#define FN_WEAPON_UNLOAD          0x0446u /* far call 06:4009 */
#define FN_WEAPON_LOAD            0x043Au /* far call 06:4000 */
#define FN_HUD_REDRAW             0x03F6u /* far call 01:555D */
#define FN_PASSWORD_ENCODE        0x472Bu /* bank $10: progress -> grid at $CC07 */
#define FN_PASSWORD_DRAW_GRID     0x47DCu /* bank $10: draw all 25 cells */

#define RAM_CURRENT_BANK          0xDF00u
#define RAM_WEAPON                0xDE9Bu /* selected weapon slot, 0-12 */
#define RAM_WEAPONS_OWNED_LO      0xDE9Cu /* slots 0-7, one bit each */
#define RAM_WEAPONS_OWNED_HI      0xDE9Du /* slots 8-12 */
#define RAM_WEAPON_CHANGING       0xD788u
#define RAM_STAGE                 0xDF0Au /* $0C: weapon select is locked */
#define RAM_PASSWORD_SCRATCH      0xCC00u /* $2A bytes; grid is $CC07-$CC1E */
#define PASSWORD_SCRATCH_SIZE     0x2Au
#define PASSWORD_GRID_OFFSET      0x07u
#define PASSWORD_GRID_SIZE        0x18u
#define PASSWORD_CELL_EMPTY       0x03u
#define WEAPON_SLOT_COUNT         13
#define RAM_SOUND_QUEUE_END       0xD1E3u /* low byte of the next free entry */
#define SOUND_QUEUE_FIRST         0xE4u   /* entries are $D1E4-$D1EB */
#define SOUND_QUEUE_LAST          0xEBu
#define RAM_LIFE                  0xDE9Eu /* Mega Man's life: $98 full, 8 per bar */
#define RAM_BOSS_BAR_STATE        0xDD00u /* 1 filling, 2 during the fight */
#define RAM_BOSS_BAR              0xDD01u /* the boss's life: $98 full, 8 per bar */
#define BOSS_BAR_FIGHT            0x02u
#define SOUND_CHARGED_SHOT        0x0Fu
#define SOUND_HIT                 0x13u
#define SOUND_DESTROYED           0x14u
#define SOUND_BOSS_DESTROYED      0x16u
#define SOUND_ENEMY_DESTROYED     0x1Fu

/* The bytes the game's password stores (table at 10:41D0). */
static const uint16_t k_progress_addrs[] = {
    0xDF35, 0xDF36, 0xDF37, 0xDF7A, 0xDF7B, 0xDF7C, 0xDF7D,
    0xDF38, 0xDF3A, 0xDF3B, 0xDF3C, 0xDF3D, 0xDF3E, 0xCA00,
};
#define PROGRESS_SIZE ((int)(sizeof(k_progress_addrs) / sizeof(k_progress_addrs[0])))
#define IDX_BOSSES 0
#define IDX_DF36 1
#define IDX_DF38 7
#define IDX_DF3A 8
#define IDX_CHIPS_LO 11
#define IDX_CHIPS_HI 12

/* ---- State --------------------------------------------------------------- */

typedef enum {
    TRAP_IDLE = 0,
    TRAP_WEAPON_BEGIN,
    TRAP_WEAPON_SET,
    TRAP_WEAPON_END,
    TRAP_PASSWORD_BEGIN,
    TRAP_PASSWORD_END,
} TrapState;

static TrapState g_trap_state = TRAP_IDLE;
static int g_weapon_request = 0;      /* -1 previous, +1 next */
static uint64_t g_weapon_request_frame = 0;
static uint8_t g_weapon_target = 0;

static bool g_autosave_enabled = true;
static bool g_initialised = false;
static bool g_debug = false;
static bool g_session_active = false; /* the gameplay loop has run since the title */
static bool g_have_save = false;
static uint8_t g_saved[PROGRESS_SIZE];
static uint8_t g_progress_backup[PROGRESS_SIZE];
static uint8_t g_scratch_backup[PASSWORD_SCRATCH_SIZE];
static uint64_t g_password_last_seen = 0;
static bool g_password_seen = false;
static uint64_t g_last_write_frame = 0;

/* Rumble: strength of the low- and high-frequency motors (0-0xFFFF) and how
 * long, in milliseconds, at Medium strength; the runtime scales them for Low
 * and High. A stronger rumble still running is not cut short by a weaker one.
 * The same table as the Mega Man 7 recompilation. */
#define HIT_MIN_MS                150u    /* a hit taking one bar or less */
#define HIT_MAX_MS                250u    /* a hit taking HIT_MAX_BARS or more */
#define HIT_MAX_BARS              8u
#define HIT_DEFAULT_BARS          2u      /* when the life it took is not seen */
#define ENEMY_DESTROYED_GAP       12u     /* frames: at most one tap in this time */
#define TAP_MS                    70u
static uint8_t g_queue_seen = SOUND_QUEUE_FIRST; /* next queue entry not yet looked at */
static uint64_t g_queue_frame = UINT64_MAX;
static uint8_t g_life = 0;            /* at the last frame's wait */
static unsigned g_life_lost = 0;      /* this frame */
static int g_boss_bar = -1;           /* at the last frame's wait, -1 outside a fight */
static uint64_t g_rumble_until = 0;   /* frame */
static uint32_t g_rumble_strength = 0;
static uint64_t g_enemy_tap_frame = 0;
static bool g_enemy_tapped = false;
/* MMV_DEBUG: what reached the controller, after the strength setting. */
static void (*g_platform_rumble)(uint16_t low, uint16_t high, uint32_t ms) = NULL;
static uint16_t g_sent_low = 0, g_sent_high = 0;

#define MAX_TEST_ACTIONS 16
static struct { uint64_t frame; int dir; } g_test_actions[MAX_TEST_ACTIONS];
static int g_test_action_count = 0;

/* ---- Helpers ------------------------------------------------------------- */

static uint16_t read16(GBContext* ctx, uint16_t addr) {
    return (uint16_t)(gb_read8(ctx, addr) | (gb_read8(ctx, (uint16_t)(addr + 1)) << 8));
}

static void write16(GBContext* ctx, uint16_t addr, uint16_t value) {
    gb_write8(ctx, addr, (uint8_t)value);
    gb_write8(ctx, (uint16_t)(addr + 1), (uint8_t)(value >> 8));
}

/* Push guest return addresses so that chain[0] runs first. */
static void push_chain(GBContext* ctx, const uint16_t* chain, int count) {
    ctx->sp = (uint16_t)(ctx->sp - 2 * count);
    for (int i = 0; i < count; i++) {
        write16(ctx, (uint16_t)(ctx->sp + 2 * i), chain[i]);
    }
}

static void read_progress(GBContext* ctx, uint8_t* out) {
    for (int i = 0; i < PROGRESS_SIZE; i++) out[i] = gb_read8(ctx, k_progress_addrs[i]);
}

static void write_progress(GBContext* ctx, const uint8_t* in) {
    for (int i = 0; i < PROGRESS_SIZE; i++) gb_write8(ctx, k_progress_addrs[i], in[i]);
}

static int popcount8(uint8_t v) {
    int n = 0;
    for (; v; v &= (uint8_t)(v - 1)) n++;
    return n;
}

/* The same acceptance test the game applies to a decoded password (10:424D). */
static bool progress_is_valid(const uint8_t* p) {
    const unsigned chips = p[IDX_CHIPS_LO] | ((unsigned)p[IDX_CHIPS_HI] << 8);
    if (chips > 999u) return false;
    if (p[IDX_DF38] >= 0x11) return false;
    if (p[IDX_DF3A] >= 0x05) return false;
    const bool first_four = (p[IDX_BOSSES] & 0x0F) == 0x0F;
    const bool flag = (p[IDX_DF36] & 1) != 0;
    if (!first_four) return !flag && (p[IDX_BOSSES] & 0xF0) == 0;
    return flag || (p[IDX_BOSSES] & 0xF0) == 0;
}

static bool progress_is_empty(const uint8_t* p) {
    for (int i = 0; i < PROGRESS_SIZE; i++) if (p[i]) return false;
    return true;
}

/* ---- Save file ----------------------------------------------------------- */

#ifdef MMV_DX
#define SAVE_NAME "MegaManVDX.autosave"
#else
#define SAVE_NAME "MegaManV.autosave"
#endif
#define SAVE_MAGIC "MMV-AUTOSAVE-1"

static void save_path(char* buffer, size_t size, const char* suffix) {
    char name[64];
    snprintf(name, sizeof(name), "%s%s", SAVE_NAME, suffix);
    gb_platform_get_save_path(buffer, size, name);
}

static bool load_save_file(const char* path, uint8_t* out) {
    FILE* f = fopen(path, "r");
    if (!f) return false;
    char magic[32] = {0};
    bool ok = fscanf(f, "%31s", magic) == 1 && strcmp(magic, SAVE_MAGIC) == 0;
    for (int i = 0; ok && i < PROGRESS_SIZE; i++) {
        unsigned v = 0;
        ok = fscanf(f, "%2x", &v) == 1;
        out[i] = (uint8_t)v;
    }
    fclose(f);
    return ok && progress_is_valid(out) && !progress_is_empty(out);
}

static bool write_save_file(const char* path, const uint8_t* data) {
    char tmp[1100];
    snprintf(tmp, sizeof(tmp), "%s.tmp", path);
    FILE* f = fopen(tmp, "w");
    if (!f) return false;
    fprintf(f, "%s\n", SAVE_MAGIC);
    for (int i = 0; i < PROGRESS_SIZE; i++) fprintf(f, "%02x", data[i]);
    fprintf(f, "\n");
    if (fclose(f) != 0) return false;
    remove(path);
    return rename(tmp, path) == 0;
}

static void store_progress(const uint8_t* current) {
    char path[1024];
    save_path(path, sizeof(path), "");
    /* Keep the old file when the new one has fewer bosses beaten, so starting
     * a new game by mistake does not destroy a longer one. */
    if (g_have_save && popcount8(current[IDX_BOSSES]) < popcount8(g_saved[IDX_BOSSES])) {
        char backup[1024];
        save_path(backup, sizeof(backup), ".bak");
        write_save_file(backup, g_saved);
    }
    if (write_save_file(path, current)) {
        memcpy(g_saved, current, PROGRESS_SIZE);
        g_have_save = true;
    } else {
        fprintf(stderr, "[MMV] Could not write %s\n", path);
    }
}

/* ---- Weapon quick-switch -------------------------------------------------- */

/* The conditions under which the game itself opens the weapon menu
 * (01:5FDF-01:6184), minus the Start press. */
static bool weapon_menu_allowed(GBContext* ctx) {
    return (gb_read8(ctx, 0xD77E) & 0x01) == 0 &&
           gb_read8(ctx, 0xD81C) == 0 &&
           gb_read8(ctx, 0xD702) == 1 &&
           (gb_read8(ctx, 0xDEAF) & 0xFB) == 0 &&
           gb_read8(ctx, 0xDECE) == 0 &&
           gb_read8(ctx, 0xC2F3) != 1 &&
           gb_read8(ctx, 0xDE29) == 0 &&
           gb_read8(ctx, 0xDE2A) == 0 &&
           gb_read8(ctx, RAM_STAGE) != 0x0C;
}

static bool pick_weapon(GBContext* ctx, int dir, uint8_t* out) {
    const unsigned owned = gb_read8(ctx, RAM_WEAPONS_OWNED_LO) |
                           ((unsigned)gb_read8(ctx, RAM_WEAPONS_OWNED_HI) << 8);
    const int current = gb_read8(ctx, RAM_WEAPON);
    if (current >= WEAPON_SLOT_COUNT) return false;
    for (int step = 1; step < WEAPON_SLOT_COUNT; step++) {
        const int slot = (current + dir * step + WEAPON_SLOT_COUNT * 2) % WEAPON_SLOT_COUNT;
        if (owned & (1u << slot)) {
            *out = (uint8_t)slot;
            return true;
        }
    }
    return false;
}

static void on_gameplay_wait(GBContext* ctx) {
    g_session_active = true;
    if (g_weapon_request == 0) return;
    const int dir = g_weapon_request;
    g_weapon_request = 0;
    /* A press made outside gameplay must not fire later. */
    if (ctx->completed_frames - g_weapon_request_frame > 8) return;
    if (!weapon_menu_allowed(ctx) || !pick_weapon(ctx, dir, &g_weapon_target)) return;
    write16(ctx, ctx->sp, GBRT_HOST_TRAP_ADDR);
    g_trap_state = TRAP_WEAPON_BEGIN;
}

/* ---- Password pre-fill ----------------------------------------------------- */

static void on_password_wait(GBContext* ctx) {
    const uint64_t now = ctx->completed_frames;
    const bool fresh = !g_password_seen || now - g_password_last_seen > 30;
    g_password_seen = true;
    g_password_last_seen = now;
    g_session_active = false;
    if (!fresh || !g_autosave_enabled || !g_have_save) return;
    for (unsigned i = 0; i < PASSWORD_GRID_SIZE; i++) {
        if (gb_read8(ctx, (uint16_t)(RAM_PASSWORD_SCRATCH + PASSWORD_GRID_OFFSET + i)) !=
            PASSWORD_CELL_EMPTY) {
            return;
        }
    }
    write16(ctx, ctx->sp, GBRT_HOST_TRAP_ADDR);
    g_trap_state = TRAP_PASSWORD_BEGIN;
}

/* ---- Rumble ---------------------------------------------------------------- */

static void rumble(GBContext* ctx, const char* name, uint16_t low, uint16_t high, uint32_t ms) {
    if (!gbrt_rumble_enabled) return;
    const uint64_t now = ctx->completed_frames;
    const uint32_t strength = (uint32_t)low + high;
    if (now < g_rumble_until && strength < g_rumble_strength) return;
    g_rumble_until = now + (ms * 60u + 500u) / 1000u;
    g_rumble_strength = strength;
    g_sent_low = g_sent_high = 0;
    gbrt_rumble(low, high, ms);
    if (g_debug) {
        fprintf(stderr, "[MMV] rumble %s frame=%llu ms=%u low=%04X high=%04X\n", name, (unsigned long long)now,
                (unsigned)ms, g_sent_low, g_sent_high);
    }
}

static void debug_rumble_output(uint16_t low, uint16_t high, uint32_t ms) {
    g_sent_low = low;
    g_sent_high = high;
    if (g_platform_rumble) g_platform_rumble(low, high, ms);
}

/* A hit: medium, longer and stronger the more life it took. */
static void rumble_hit(GBContext* ctx) {
    unsigned bars = g_life_lost ? (g_life_lost + 7u) / 8u : HIT_DEFAULT_BARS;
    if (bars > HIT_MAX_BARS) bars = HIT_MAX_BARS;
    const unsigned step = bars - 1u, steps = HIT_MAX_BARS - 1u;
    rumble(ctx, "hit", (uint16_t)(0x9000u + step * 0x3000u / steps), (uint16_t)(0x5000u + step * 0x3000u / steps),
           HIT_MIN_MS + step * (HIT_MAX_MS - HIT_MIN_MS) / steps);
}

static void on_sound(GBContext* ctx, uint8_t sound) {
    switch (sound) {
        case SOUND_BOSS_DESTROYED: rumble(ctx, "boss-destroyed", 0xFFFF, 0xC000, 1200); break;
        case SOUND_DESTROYED: rumble(ctx, "destroyed", 0xFFFF, 0xA000, 600); break;
        case SOUND_HIT: rumble_hit(ctx); break;
        case SOUND_CHARGED_SHOT: rumble(ctx, "charged-shot", 0x2800, 0x7000, 100); break;
        case SOUND_ENEMY_DESTROYED:
            /* Several at once, or one after another, make one tap. */
            if (g_enemy_tapped && ctx->completed_frames - g_enemy_tap_frame < ENEMY_DESTROYED_GAP) break;
            g_enemy_tapped = true;
            g_enemy_tap_frame = ctx->completed_frames;
            rumble(ctx, "enemy-destroyed", 0x1800, 0x3800, TAP_MS);
            break;
        default: break;
    }
}

/* At the gameplay wait. The queue is played and emptied after every wait, and
 * one wait can HALT more than once: the first HALT of a frame reads the life
 * and the boss bar, every HALT the sounds queued since the last. */
static void check_rumble(GBContext* ctx) {
    const uint8_t end = gb_read8(ctx, RAM_SOUND_QUEUE_END);
    if (end < SOUND_QUEUE_FIRST || end > SOUND_QUEUE_LAST + 1) return;
    const bool new_frame = ctx->completed_frames != g_queue_frame;
    if (new_frame) {
        g_queue_frame = ctx->completed_frames;
        g_queue_seen = SOUND_QUEUE_FIRST;
        const uint8_t life = gb_read8(ctx, RAM_LIFE);
        g_life_lost = life < g_life ? (unsigned)(g_life - life) : 0u;
        g_life = life;
    }
    for (; g_queue_seen < end; g_queue_seen++) on_sound(ctx, gb_read8(ctx, (uint16_t)(0xD100u | g_queue_seen)));
    if (!new_frame) return;
    /* A boss hit: its bar is its life, so it falls. It drops to 0 only when
     * the boss is destroyed, which has its own sound, or the fight ends. */
    if (gb_read8(ctx, RAM_BOSS_BAR_STATE) != BOSS_BAR_FIGHT) {
        g_boss_bar = -1;
        return;
    }
    const uint8_t bar = gb_read8(ctx, RAM_BOSS_BAR);
    if (g_boss_bar >= 0 && bar < g_boss_bar && bar > 0) rumble(ctx, "boss-hit", 0x2000, 0x4800, TAP_MS);
    g_boss_bar = bar;
}

/* ---- Runtime hooks --------------------------------------------------------- */

static void on_halt(GBContext* ctx, uint16_t next_pc) {
    if (next_pc == PC_AFTER_HALT_GAME_WAIT) check_rumble(ctx);
    if (g_debug) {
        static uint16_t seen_pc[64], seen_ret[64];
        static uint8_t seen_bank[64];
        static int seen = 0;
        const uint16_t ret = read16(ctx, ctx->sp);
        const uint8_t bank = gb_read8(ctx, RAM_CURRENT_BANK);
        int i = 0;
        for (; i < seen; i++) if (seen_pc[i] == next_pc && seen_ret[i] == ret && seen_bank[i] == bank) break;
        if (i == seen && seen < 64) {
            seen_pc[seen] = next_pc; seen_ret[seen] = ret; seen_bank[seen] = bank; seen++;
            fprintf(stderr, "[MMV] halt next_pc=%04X ret=%04X bank=%02X frame=%llu save=%d\n", next_pc, ret, bank,
                    (unsigned long long)ctx->completed_frames, g_have_save);
        }
    }
    if (g_trap_state != TRAP_IDLE) return;
    if (next_pc == PC_AFTER_HALT_GAME_WAIT) {
        if (read16(ctx, ctx->sp) == RET_GAMEPLAY_LOOP) on_gameplay_wait(ctx);
    } else if (next_pc == PC_AFTER_HALT_PLAIN_WAIT) {
        if (gb_read8(ctx, RAM_CURRENT_BANK) == BANK_PASSWORD) {
            if (read16(ctx, ctx->sp) == RET_PASSWORD_LOOP) on_password_wait(ctx);
        }
    }
}

static void on_trap(GBContext* ctx) {
    switch (g_trap_state) {
        case TRAP_WEAPON_BEGIN: {
            static const uint16_t chain[] = {
                FN_WEAPON_UNLOAD, GBRT_HOST_TRAP_ADDR,
                FN_WEAPON_LOAD, GBRT_HOST_TRAP_ADDR,
                FN_HUD_REDRAW, RET_GAMEPLAY_LOOP,
            };
            gb_write8(ctx, RAM_WEAPON_CHANGING, 1);
            push_chain(ctx, chain, 6);
            g_trap_state = TRAP_WEAPON_SET;
            break;
        }
        case TRAP_WEAPON_SET:
            gb_write8(ctx, RAM_WEAPON, g_weapon_target);
            g_trap_state = TRAP_WEAPON_END;
            break;
        case TRAP_WEAPON_END:
            gb_write8(ctx, RAM_WEAPON_CHANGING, 0);
            g_trap_state = TRAP_IDLE;
            break;
        case TRAP_PASSWORD_BEGIN: {
            static const uint16_t chain[] = {
                FN_PASSWORD_ENCODE, GBRT_HOST_TRAP_ADDR,
                FN_PASSWORD_DRAW_GRID, RET_PASSWORD_LOOP,
            };
            for (unsigned i = 0; i < PASSWORD_SCRATCH_SIZE; i++) {
                g_scratch_backup[i] = gb_read8(ctx, (uint16_t)(RAM_PASSWORD_SCRATCH + i));
            }
            read_progress(ctx, g_progress_backup);
            write_progress(ctx, g_saved);
            push_chain(ctx, chain, 4);
            g_trap_state = TRAP_PASSWORD_END;
            break;
        }
        case TRAP_PASSWORD_END:
            /* Keep the encoded grid; put back everything else the encoder touched. */
            write_progress(ctx, g_progress_backup);
            for (unsigned i = 0; i < PASSWORD_SCRATCH_SIZE; i++) {
                if (i >= PASSWORD_GRID_OFFSET && i < PASSWORD_GRID_OFFSET + PASSWORD_GRID_SIZE) continue;
                gb_write8(ctx, (uint16_t)(RAM_PASSWORD_SCRATCH + i), g_scratch_backup[i]);
            }
            g_trap_state = TRAP_IDLE;
            break;
        case TRAP_IDLE:
        default:
            /* A save state loaded mid-chain: let the remaining returns run. */
            g_trap_state = TRAP_IDLE;
            break;
    }
}

static bool env_flag(const char* name, bool fallback) {
    const char* v = getenv(name);
    if (!v || !v[0]) return fallback;
    return v[0] != '0';
}

static void initialise(void) {
    g_initialised = true;
    if (getenv("MMV_NO_SPRITE_FLICKER")) gbrt_no_sprite_limit = env_flag("MMV_NO_SPRITE_FLICKER", true);
    if (getenv("MMV_NO_SLOWDOWN")) {
        gbrt_lagfix_max_cycles = env_flag("MMV_NO_SLOWDOWN", true) ? GBRT_LAGFIX_DEFAULT_CYCLES : 0;
    }
    if (getenv("MMV_RUMBLE")) gbrt_rumble_enabled = env_flag("MMV_RUMBLE", true);
    const char* strength = getenv("MMV_RUMBLE_STRENGTH");
    if (strength && strcmp(strength, "low") == 0) gbrt_rumble_strength = GBRT_RUMBLE_LOW;
    if (strength && strcmp(strength, "medium") == 0) gbrt_rumble_strength = GBRT_RUMBLE_MEDIUM;
    if (strength && strcmp(strength, "high") == 0) gbrt_rumble_strength = GBRT_RUMBLE_HIGH;
    g_autosave_enabled = env_flag("MMV_AUTOSAVE", true);
    g_debug = env_flag("MMV_DEBUG", false);
    if (g_debug) {
        g_platform_rumble = gbrt_rumble_output;
        gbrt_rumble_output = debug_rumble_output;
    }
    if (getenv("MMV_TEST_SPRITE_SELECT_LIMIT")) {
        const int limit = atoi(getenv("MMV_TEST_SPRITE_SELECT_LIMIT"));
        if (limit >= 1 && limit <= 10) gbrt_sprite_select_limit = limit;
    }
    if (g_autosave_enabled) {
        char path[1024];
        save_path(path, sizeof(path), "");
        g_have_save = load_save_file(path, g_saved);
    }
    /* Test hook: MMV_TEST_ACTIONS="4100:next,4200:prev" presses the weapon
     * actions at those frames. */
    const char* script = getenv("MMV_TEST_ACTIONS");
    while (script && *script && g_test_action_count < MAX_TEST_ACTIONS) {
        char* end = NULL;
        const unsigned long long frame = strtoull(script, &end, 10);
        if (end == script || *end != ':') break;
        g_test_actions[g_test_action_count].frame = frame;
        g_test_actions[g_test_action_count].dir = (end[1] == 'p') ? -1 : 1;
        g_test_action_count++;
        script = strchr(end, ',');
        if (script) script++;
    }
}

static void on_frame(GBContext* ctx) {
    if (!g_initialised) initialise();
    for (int i = 0; i < g_test_action_count; i++) {
        if (g_test_actions[i].frame == ctx->completed_frames) {
            g_weapon_request = g_test_actions[i].dir;
            g_weapon_request_frame = ctx->completed_frames;
        }
    }
    if (!g_autosave_enabled || g_trap_state != TRAP_IDLE) return;
    uint8_t current[PROGRESS_SIZE];
    read_progress(ctx, current);
    /* Progress equal to the save means the saved password was just accepted. */
    if (g_have_save && memcmp(current, g_saved, PROGRESS_SIZE) == 0) {
        g_session_active = true;
        return;
    }
    if (!g_session_active || ctx->completed_frames - g_last_write_frame < 60) return;
    if (progress_is_empty(current) || !progress_is_valid(current)) return;
    g_last_write_frame = ctx->completed_frames;
    store_progress(current);
}

static void on_action(GBContext* ctx, int action) {
    g_weapon_request = action ? 1 : -1;
    g_weapon_request_frame = ctx->completed_frames;
}

__attribute__((constructor)) static void mmv_register_hooks(void) {
    gbrt_halt_hook = on_halt;
    gbrt_host_trap_hook = on_trap;
    gbrt_frame_hook = on_frame;
    gbrt_game_action_hook = on_action;
}
