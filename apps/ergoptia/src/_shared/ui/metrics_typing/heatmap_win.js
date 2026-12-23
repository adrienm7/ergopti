// _shared/ui/metrics_typing/heatmap_win.js

/**
 * ==============================================================================
 * MODULE: PC scancode → HS keycode bridge
 * DESCRIPTION:
 * The dashboard's heatmap geometry (KEY_POSITIONS, KEYCODE_DATA, SFB_COLUMNS)
 * is keyed by Hammerspoon keycodes — the macOS driver's native identifier.
 * The Windows/AHK driver and Linux evdev hook capture hardware scancodes
 * (the common PC set-1 positions) instead. Rather than forking the entire
 * layout for PC keyboards, we translate each scancode to its
 * equivalent HS keycode at the data ingestion layer so the renderer keeps
 * working unchanged.
 *
 * FEATURES & RATIONALE:
 * 1. Single physical-key map: SC_TO_KC covers every key the heatmap can
 *    colour. Modifier identities differ (Ctrl/Alt/Win vs ⌃/⌥/⌘) but the
 *    PHYSICAL position is identical, so the same KEY_POSITIONS entry is
 *    reused with a relabel via PC_KEYCODE_KEY_IDS.
 * 2. No cross-driver leakage: the translator only kicks in for Windows and
 *    Linux physical-scancode payloads. Mac payloads
 *    fall through untouched.
 * 3. Defensive: unknown scancodes (rare extended-key edge cases) are
 *    dropped instead of crashing the render pipeline.
 * ==============================================================================
 */

// =============================================
// =============================================
// ======= 1/ Scancode → HS keycode map =======
// =============================================
// =============================================

// PC scancode set 1 / Linux evdev code → Hammerspoon keycode. Matches each physical key
// against the position the dashboard already knows about. Modifier and
// arrow keys included so heatmap colouring lights up the same cell as on
// macOS.
const SC_TO_KC = {
	// Function row
	1: 53, // Esc
	59: 122,
	60: 120,
	61: 99,
	62: 118, // F1-F4
	63: 96,
	64: 97,
	65: 98,
	66: 100, // F5-F8
	67: 101,
	68: 109,
	87: 103,
	88: 111, // F9-F12

	// Number row
	2: 18,
	3: 19,
	4: 20,
	5: 21,
	6: 23, // 1-5
	7: 22,
	8: 26,
	9: 28,
	10: 25,
	11: 29, // 6-0
	12: 27,
	13: 24,
	14: 51, // - = backspace
	41: 10, // ` (left of 1)

	// QWERTY row
	15: 48, // tab
	16: 12,
	17: 13,
	18: 14,
	19: 15,
	20: 17, // q w e r t
	21: 16,
	22: 32,
	23: 34,
	24: 31,
	25: 35, // y u i o p
	26: 33,
	27: 30,
	43: 42, // [ ] backslash

	// Home row
	58: 57, // capslock
	30: 0,
	31: 1,
	32: 2,
	33: 3,
	34: 5, // a s d f g
	35: 4,
	36: 38,
	37: 40,
	38: 37,
	39: 41, // h j k l ;
	40: 39,
	28: 36, // ' enter

	// Bottom row (ISO)
	42: 56,
	86: 50, // shift_l, ISO < >
	44: 6,
	45: 7,
	46: 8,
	47: 9,
	48: 11, // z x c v b
	49: 45,
	50: 46,
	51: 43,
	52: 47,
	53: 44, // n m , . /
	54: 60, // shift_r

	// Thumb row + modifiers.
	// Windows physical order (left→right): Ctrl | Fn | Win | Alt | Space | AltGr | (Menu) | Ctrl
	// KEY_POSITIONS reuse: kc63=x0 (fn slot) kc59=x1 kc58=x2 kc55=x3.25 | space | kc54=x9.25 kc61=x10.5
	// We map each SC to the kc whose x-position matches the physical Windows position.
	29: 63, // ctrl_l  → fn slot (x=0), leftmost key on Windows
	91: 58, // lwin    → x=2 slot, between Fn and Alt
	56: 55, // alt_l   → x=3.25 slot, right of Win
	57: 49, // space
	312: 54, // altgr (right-alt, SC 56 + 256 = 312) → x=9.25, first key right of space
	92: 61, // rwin / app menu → x=10.5
	93: 61, // app/menu key → same slot

	// Arrows (AHK extended scancodes 0xE048..0xE0CB usually surface as
	// raw codes; cover both the bare and high-byte forms).
	75: 123,
	203: 123, // left
	72: 126,
	200: 126, // up
	77: 124,
	205: 124, // right
	80: 125,
	208: 125 // down
};

// ==============================================
// ==============================================
// ======= 2/ Windows-style key labels =======
// ==============================================
// ==============================================

// The named keys of a PC layout, at the macOS keycode its scan code is drawn
// on: each is named from the shared key name table (key_names.js) in the
// user's language. They read « Espace », « Entrée », « Maj » in French in
// every locale. Keys NOT listed fall back to KEYCODE_NAMES (which already
// covers letters / digits / punct); the arrows keep their glyph.
const PC_KEYCODE_KEY_IDS = {
	49: 'space',
	36: 'enter',
	48: 'tab',
	51: 'backspace',
	53: 'escape',
	56: 'shift',
	60: 'shift',
	57: 'caps_lock',
	// Windows thumb row (left→right): Ctrl | Fn | Win | Alt | Space | AltGr | (Menu)
	// kc63=x0 → Ctrl (leftmost), kc59=x1 → Fn, kc58=x2 → Win, kc55=x3.25 → Alt
	// kc54=x9.25 → AltGr (first key right of Space), kc61=x10.5 → Menu
	63: 'ctrl',
	59: 'fn',
	58: 'win',
	55: 'alt',
	54: 'alt_gr',
	61: 'context_menu'
};

const PC_KEYCODE_GLYPHS = {
	123: '←',
	126: '↑',
	124: '→',
	125: '↓'
};

// The named keys of a macOS layout: hs.keycodes.map and KEYCODE_NAMES spell
// them as ids (`return`, `cmd`, `r-alt`), which the page used to print.
const MAC_KEYCODE_KEY_IDS = {
	36: 'enter',
	48: 'tab',
	49: 'space',
	51: 'backspace',
	53: 'escape',
	54: 'right_command',
	55: 'cmd',
	56: 'shift',
	57: 'caps_lock',
	58: 'option',
	59: 'ctrl',
	60: 'right_shift',
	61: 'right_option',
	62: 'right_ctrl',
	63: 'fn',
	76: 'enter',
	115: 'home',
	116: 'page_up',
	117: 'delete',
	119: 'end_key',
	121: 'page_down'
};

// The key name table's platform for each recording OS (driver_meta.os).
const DRIVER_OS_PLATFORMS = { mac: 'macos', win: 'windows', linux: 'linux' };

// The recording OSes whose dataset keys are PC scan codes (driver_meta.os of
// the blob); every other dataset records macOS keycodes.
const PC_SCANCODE_DRIVER_OSES = new Set(['win', 'linux']);

/**
 * Whether a dataset's keys are PC scan codes, from the OS that recorded it.
 * @param {Object|undefined} driver_meta - `{ os, heatmap_id }` from the blob.
 * @returns {boolean}
 */
function is_pc_scancode_driver(driver_meta) {
	return !!driver_meta && PC_SCANCODE_DRIVER_OSES.has(driver_meta.os);
}

// ==============================================
// ==============================================
// ======= 3/ Public translation API =======
// ==============================================
// ==============================================

/**
 * Translate a per-app today payload from Windows scancode-keyed n-grams
 * into the macOS keycode-keyed shape the renderer expects. Mutates a
 * shallow copy of the bucket and leaves the original untouched.
 *
 * @param {Object} app_bucket - One entry of `today_live_data` (per app).
 * @returns {Object} A new bucket with `kc` populated from `sc_kb`.
 */
function translate_win_bucket(app_bucket) {
	if (!app_bucket || !app_bucket.sc_kb) return app_bucket;
	const sc_kb = app_bucket.sc_kb;
	// Start EMPTY, never from `app_bucket.kc`. On a PC-scancode driver the `kc`
	// slot is filled from ngram_keycodes, whose values are Windows VIRTUAL KEY
	// codes — a completely different numbering from the Hammerspoon keycodes the
	// renderer's geometry is keyed by. They collide numerically without
	// overlapping in meaning (VK 65 = 'A' lands on HS keycode 65 = keypad
	// decimal), so seeding from it painted unrelated cells for every key typed.
	// `sc_kb` is the authoritative physical-key map on these drivers.
	const kc_out = {};
	Object.entries(sc_kb).forEach(([sc_str, item]) => {
		const sc_num = Number(sc_str);
		const kc_num = SC_TO_KC[sc_num];
		if (kc_num === undefined) return;
		const kc_key = String(kc_num);
		// Sum into any existing kc entry — several scancodes legitimately map to
		// the same physical position (the bare and high-byte arrow forms, rwin
		// and the app/menu key).
		const prev = kc_out[kc_key];
		if (!prev) {
			kc_out[kc_key] = { ...item };
		} else {
			kc_out[kc_key] = {
				c: (prev.c || 0) + (item.c || 0),
				t: (prev.t || 0) + (item.t || 0),
				e: (prev.e || 0) + (item.e || 0),
				hs: (prev.hs || 0) + (item.hs || 0),
				llm: (prev.llm || 0) + (item.llm || 0),
				o: (prev.o || 0) + (item.o || 0)
			};
		}
	});
	return { ...app_bucket, kc: kc_out };
}

/**
 * Walk a payload and apply `translate_win_bucket` to it.
 *
 * Two payload SHAPES reach this function. The live `today` blob is a per-app
 * map (`{ "chrome.exe": bucket, … }`), but the historical block produced by the
 * AHK range reader is a single FLAT aggregate (`{ c, w, kc, sc_kb }`) with no
 * app dimension at all. Treating the flat one as a per-app map walked `c`, `w`,
 * `kc` and `sc_kb` as if they were application names, and every one of them
 * returned unchanged from `translate_win_bucket` (a token→item map has no
 * `sc_kb` field), so the historical scancode data was silently never
 * translated: the renderer reads `app_state.data.kc`, `app_state.data` declares
 * no `sc_kb` slot, and the merge simply skipped a source key with no
 * destination. The heatmap still lit up — with the Windows VK values in `kc` —
 * so it never looked blank and never looked broken.
 *
 * Detecting the flat shape here keeps ONE translator for both blocks.
 *
 * @param {Object} payload - `_prefetch_data.today` or `_prefetch_data.historical`.
 * @returns {Object} A new payload of the same shape with kc fields populated.
 */
function translate_win_today(payload) {
	if (!payload || typeof payload !== 'object') return payload;
	// A flat aggregate carries the n-gram slots directly; a per-app map never
	// has an application literally named "sc_kb".
	if (payload.sc_kb && typeof payload.sc_kb === 'object') {
		return translate_win_bucket(payload);
	}
	const out = {};
	Object.entries(payload).forEach(([app, bucket]) => {
		out[app] = translate_win_bucket(bucket);
	});
	return out;
}

/**
 * Build the unnamed keycode_layout map (kc_str → display label) appropriate
 * for the active driver; name_keycode_layout then names its special keys.
 *
 *   macOS payloads lay the labels they carry over KEYCODE_NAMES.
 *   Windows payloads merge three layers, in increasing priority:
 *     1. KEYCODE_NAMES                     — static QWERTY fallback
 *     2. AHK-provided sc → char (translated via SC_TO_KC) — reflects
 *        the user's active Windows layout (AZERTY, QWERTY-US, …).
 *     3. PC_KEYCODE_KEY_IDS / glyphs        — explicit key names.
 *
 * @param {Object} driver_meta - Optional `{ os, heatmap_id }` from blob.
 * @param {Object} ahk_layout - Optional `{ sc_str: char }` from blob.
 * @returns {Object} Map of `kc_str` → display label string.
 */
function build_keycode_layout_for_driver(driver_meta, ahk_layout) {
	const base = typeof KEYCODE_NAMES === 'object' && KEYCODE_NAMES ? KEYCODE_NAMES : {};
	// A Mac's labels are already named by its key codes.
	if (!is_pc_scancode_driver(driver_meta)) return { ...base, ...ahk_layout };
	const out = { ...base };
	if (ahk_layout && typeof ahk_layout === 'object') {
		Object.entries(ahk_layout).forEach(([sc_str, ch]) => {
			const kc = SC_TO_KC[Number(sc_str)];
			if (kc === undefined) return;
			out[String(kc)] = ch;
		});
	}
	Object.entries(PC_KEYCODE_GLYPHS).forEach(([k, v]) => {
		out[k] = v;
	});
	return out;
}

/**
 * Names the special keys of a keycode layout from the shared key name table,
 * in the user's language and for the recording OS. Called again when the
 * locale arrives (i18n:applied), so it keeps its unnamed source.
 * An empty or absent layout names the static QWERTY fallback (KEYCODE_NAMES)
 * that every reader uses without a layout: naming the special keys alone would
 * leave a non-empty map without a single letter.
 * @param {Object} layout - Map of `kc_str` → label (hs.keycodes.map or built).
 * @param {Object|undefined} driver_meta - `{ os }`; absent means macOS.
 * @returns {Object} A new map whose named keys read as key names.
 */
function name_keycode_layout(layout, driver_meta) {
	const os = driver_meta && driver_meta.os ? driver_meta.os : 'mac';
	const platform = DRIVER_OS_PLATFORMS[os];
	if (!platform) throw new Error('metrics heatmap: unknown driver OS ' + os);
	const ids = is_pc_scancode_driver(driver_meta) ? PC_KEYCODE_KEY_IDS : MAC_KEYCODE_KEY_IDS;
	const delivered = layout && typeof layout === 'object' && Object.keys(layout).length > 0;
	const fallback = typeof KEYCODE_NAMES === 'object' && KEYCODE_NAMES ? KEYCODE_NAMES : {};
	const out = { ...(delivered ? layout : fallback) };
	Object.entries(ids).forEach(([kc, id]) => {
		out[kc] = keyNameLabel(id, platform);
	});
	return out;
}

window.translate_win_today = translate_win_today;
window.build_keycode_layout_for_driver = build_keycode_layout_for_driver;
window.name_keycode_layout = name_keycode_layout;
