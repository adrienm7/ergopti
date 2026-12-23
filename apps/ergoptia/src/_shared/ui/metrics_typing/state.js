// _shared/ui/metrics_typing/state.js

/**
 * ==============================================================================
 * MODULE: Application State
 * DESCRIPTION:
 * Central shared state object, chart instance references, and constants for
 * the typing metrics dashboard. All modules read from and write to these.
 *
 * FEATURES & RATIONALE:
 * 1. Single Source of Truth: All mutable UI state lives here to prevent drift.
 * 2. Constants Co-Located: Modifier config and control key sets are here so
 *    every rendering module shares the same definitions.
 * ==============================================================================
 */

window.metrics_manifest = window.metrics_manifest || {};
window.app_icons = window.app_icons || {};

// Shared i18n helper — defined here so every module loaded after state.js can call it.
// Reads from window._i18n_strings populated by the shared i18n loader (i18n.js).
function _t(key) {
	return (window._i18n_strings && window._i18n_strings[key]) || key;
}
window.keycode_layout = window.keycode_layout || {};
window._lua_request = null;

// A detached range projection normally finishes in 30–75 s on a cold DB.
// This is the final UI-side backstop when a native host or WebView callback
// disappears without a terminal response; it must stay longer than that cold
// path while remaining finite so one lost response cannot disable filters.
const RANGE_REQUEST_WATCHDOG_MS = 120_000;

const APP_SELECTION_MODE = Object.freeze({
	UNINITIALIZED: 'uninitialized',
	ALL: 'all',
	NONE: 'none',
	SUBSET: 'subset'
});

// ===================================
// ===================================
// ======= 1/ Mutable App State =======
// ===================================
// ===================================

const app_state = {
	historical_cache: null,
	// The host's hotstring usage rows of the selected range, null when it sends none.
	// Host serial of historical_cache; the macOS host omits a history it names
	historical_serial: null,
	historical_cache_incomplete: false,
	today_live_data: null,
	// Explicitly omitted live slots retain their prior same-day data until fetched.
	today_partial_types: [],
	today_live_date: '',
	data: {
		c: {},
		bg: {},
		tg: {},
		qg: {},
		pg: {},
		hx: {},
		hp: {},
		w: {},
		sc: {},
		sc_bg: {},
		w_bg: {},
		kc: {},
		// macOS only: presses the physical capture saw, the one source of the
		// physical-usage heatmap there (kc also holds Karabiner's output keys).
		kc_physical: {}
	},
	time_series: {},
	// The selection's words per minute, as the speed card writes it.
	average_wpm: 0,
	// The share of pairs typed with one finger, as the SFB card writes it, or null.
	sfb_share: null,
	// The view on screen (main.js), or null while the page has none: all is drawn.
	shown_view: null,
	// Whether the heatmaps draw Escape and F1 to F12.
	function_row: false,
	// Told after each render, so that the answer block follows (main.js).
	on_render: null,
	hourly_series: {},
	minute5_series: {},
	available_apps: [],
	selected_apps: new Set(),
	app_selection_mode: APP_SELECTION_MODE.UNINITIALIZED,
	did_apply_initial_reset: false,
	// Whether a range read has been received: an empty card then says so.
	range_data_landed: false,
	current_tab: 'c',
	sort_col: 'count',
	sort_asc: false,
	search_query: '',
	rendered_list: [],
	loading_data: false,
	range_request_sequence: 0,
	active_range_request_id: 0,
	range_request_watchdog: null,
	range_request_show_loader: false,
	range_request_previous_table_html: null,
	range_request_selection: null,
	cache_reset_sequence: 0,
	active_cache_reset_id: 0,
	cache_reset_watchdog: null,
	cache_reset_pending_range: null,
	manifest_dates_sorted: [],
	render_timer: null,
	live_update_timer: null,
	// Captured current-and-previous-hour date window for the detailed chart.
	// null retains ordinary hourly (one day) or daily (multiple days) rendering.
	hour_window: null
};

// Chart instance references — destroyed and recreated on each render cycle
let delegation_chart_instance = null;
let wpm_chart_instance = null;
let precision_chart_instance = null;
let hs_sparkline_instance = null;
let llm_sparkline_instance = null;
let auto_refresh_bound = false;

// =================================
// =================================
// ======= 2/ UI SVG Constants =======
// =================================
// =================================

const INFO_SVG =
	'<svg class="info-icon" aria-hidden="true" xmlns="http://www.w3.org/2000/svg" width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="10"></circle><line x1="12" y1="16" x2="12" y2="12"></line><line x1="12" y1="8" x2="12.01" y2="8"></line></svg>';

// ============================================
// ============================================
// ======= 3/ Modifier & Key Definitions =======
// ============================================
// ============================================

// Canonical modifier display order: Ctrl → Cmd → Option → Shift → Fn
const MODIFIER_ORDER = ['ctrl', 'cmd', 'alt', 'shift', 'fn'];

// Per-modifier color class mapping
const MODIFIER_CONFIG = {
	cmd: { label: '⌘', color_class: 'shortcut-mod-cmd' },
	ctrl: { label: '⌃', color_class: 'shortcut-mod-ctrl' },
	alt: { label: '⌥', color_class: 'shortcut-mod-alt' },
	shift: { label: '⇧', color_class: 'shortcut-mod-shift' },
	fn: { label: 'fn', color_class: 'shortcut-mod-fn' }
};

// Keys rendered in red in both the table and shortcut chips.
// "space" and " " are included so that the bare space-bar press is styled
// consistently with other control keys in the Characters tab.
const CONTROL_KEY_LABELS = new Set([
	'escape',
	'capslock',
	'left',
	'right',
	'up',
	'down',
	'backspace',
	'delete',
	'return',
	'enter',
	'tab',
	'home',
	'end',
	'pageup',
	'pagedown',
	'space',
	' ',
	// French typographic spaces — always synthetic (hotstring output); styled as control keys
	// so they are never rendered as a blank cell in the characters tab.
	'\u00A0',
	'\u202F',
	'f1',
	'f2',
	'f3',
	'f4',
	'f5',
	'f6',
	'f7',
	'f8',
	'f9',
	'f10',
	'f11',
	'f12',
	'f13',
	'f14',
	'f15',
	// Bracketed markers logged by the keystats for navigation/control keys
	'[bs]',
	'[esc]',
	'[left]',
	'[right]',
	'[up]',
	'[down]',
	'[caps]',
	'[tab]',
	'[enter]',
	'[return]',
	'[space]',
	'[delete]',
	'[home]',
	'[end]',
	'[pageup]',
	'[pagedown]',
	'[f1]',
	'[f2]',
	'[f3]',
	'[f4]',
	'[f5]',
	'[f6]',
	'[f7]',
	'[f8]',
	'[f9]',
	'[f10]',
	'[f11]',
	'[f12]',
	'[f13]',
	'[f14]',
	'[f15]'
]);

// Text labels for named control keys when rendered as standalone chips.
// Text names are used instead of Unicode symbols so that the label cannot be
// confused with a dead-key character the user actually typed (e.g. ⌫ could be
// a dead key output, "BackSpace" is unambiguous).
const CONTROL_KEY_SYMBOLS = {
	get '[bs]'() {
		return _t('key_name.backspace');
	},
	get backspace() {
		return _t('key_name.backspace');
	},
	escape: 'Escape',
	'[esc]': 'Escape',
	return: 'Return',
	enter: 'Enter',
	'[enter]': 'Enter',
	'[return]': 'Return',
	tab: 'Tab',
	'[tab]': 'Tab',
	delete: 'Delete',
	'[delete]': 'Delete',
	left: 'Left',
	'[left]': 'Left',
	right: 'Right',
	'[right]': 'Right',
	up: 'Up',
	'[up]': 'Up',
	down: 'Down',
	'[down]': 'Down',
	home: 'Home',
	'[home]': 'Home',
	end: 'End',
	'[end]': 'End',
	pageup: 'PageUp',
	'[pageup]': 'PageUp',
	pagedown: 'PageDown',
	'[pagedown]': 'PageDown',
	capslock: 'CapsLock',
	'[caps]': 'CapsLock',
	// Named in the interface language, which lands after this file runs.
	get space() {
		return _t('key_name.space');
	},
	get ' '() {
		return _t('key_name.space');
	},
	get '[space]'() {
		return _t('key_name.space');
	},
	'\u00A0': 'NBSP',
	'\u202F': 'NNBSP',
	'[f1]': 'F1',
	'[f2]': 'F2',
	'[f3]': 'F3',
	'[f4]': 'F4',
	'[f5]': 'F5',
	'[f6]': 'F6',
	'[f7]': 'F7',
	'[f8]': 'F8',
	'[f9]': 'F9',
	'[f10]': 'F10',
	'[f11]': 'F11',
	'[f12]': 'F12',
	'[f13]': 'F13',
	'[f14]': 'F14',
	'[f15]': 'F15',
	// Bare named forms (without brackets) — used when keystats emits the key name directly
	f1: 'F1',
	f2: 'F2',
	f3: 'F3',
	f4: 'F4',
	f5: 'F5',
	f6: 'F6',
	f7: 'F7',
	f8: 'F8',
	f9: 'F9',
	f10: 'F10',
	f11: 'F11',
	f12: 'F12',
	f13: 'F13',
	f14: 'F14',
	f15: 'F15'
};

// ================================================
// ================================================
// ======= 4/ Physical Keyboard Layout Map =======
// ================================================
// ================================================

// Standard ANSI keyboard physical key positions in key-unit coordinates.
// Origin: number-row left edge. x increases rightward, y increases upward.
// 1 unit ≈ KEY_UNIT_MM millimetres (standard keycap centre-to-centre spacing).
// Row stagger: QWERTY row +0.50, Home row +0.75, Bottom row +1.25 vs. number row.
// Vertical pitch: 0.90 units per row (keys are slightly taller than wide).
const KEY_UNIT_MM = 19.05;

const KEY_POSITIONS = {
	// Home row (y = 0.12) — shifted up by half the inter-row reduction to tighten letter-row spacing
	0: { x: 1.75, y: 0.12 }, // a — left pinky home
	1: { x: 2.75, y: 0.12 }, // s — left ring home
	2: { x: 3.75, y: 0.12 }, // d — left middle home
	3: { x: 4.75, y: 0.12 }, // f — left index home (bump)
	5: { x: 5.75, y: 0.12 }, // g — left index stretch
	4: { x: 6.75, y: 0.12 }, // h — right index stretch
	38: { x: 7.75, y: 0.12 }, // j — right index home (bump)
	40: { x: 8.75, y: 0.12 }, // k — right middle home
	37: { x: 9.75, y: 0.12 }, // l — right ring home
	41: { x: 10.75, y: 0.12 }, // ;  — right pinky home
	39: { x: 11.75, y: 0.12 }, // '  — right pinky reach
	36: { x: 13.5, y: 0.12 }, // return — right-anchored; wing right edge aligns with r-shift/backspace (698 px)
	57: { x: 0.75, y: 0.12 }, // capslock — 1.75u wide, anchored so right edge has normal gap with A

	// QWERTY row (y = 0.84)
	48: { x: 0.5, y: 0.84 }, // tab — 1.5u wide, anchored so right edge has normal gap with Q
	12: { x: 1.5, y: 0.84 }, // q
	13: { x: 2.5, y: 0.84 }, // w
	14: { x: 3.5, y: 0.84 }, // e
	15: { x: 4.5, y: 0.84 }, // r
	17: { x: 5.5, y: 0.84 }, // t
	16: { x: 6.5, y: 0.84 }, // y
	32: { x: 7.5, y: 0.84 }, // u
	34: { x: 8.5, y: 0.84 }, // i
	31: { x: 9.5, y: 0.84 }, // o
	35: { x: 10.5, y: 0.84 }, // p
	33: { x: 11.5, y: 0.84 }, // [
	30: { x: 12.5, y: 0.84 }, // ]
	42: { x: 12.75, y: 0.12 }, // \ — ISO backslash is on the home row, between ' and Return

	// Number row (y = 1.80)
	// Apple ISO keyboard quirk: the OS-reported keycode for the backtick key (left of 1)
	// is kc 10, and the ISO extra key (< >, right of left-shift) is kc 50.
	// kc 10 is placed here (number row) so the ` label sits at the correct position.
	10: { x: 0, y: 1.8 }, // ` (number row, left of 1) — Apple ISO: kc10 is physically the ` key
	18: { x: 1, y: 1.8 }, // 1
	19: { x: 2, y: 1.8 }, // 2
	20: { x: 3, y: 1.8 }, // 3
	21: { x: 4, y: 1.8 }, // 4
	23: { x: 5, y: 1.8 }, // 5
	22: { x: 6, y: 1.8 }, // 6
	26: { x: 7, y: 1.8 }, // 7
	28: { x: 8, y: 1.8 }, // 8
	25: { x: 9, y: 1.8 }, // 9
	29: { x: 10, y: 1.8 }, // 0
	27: { x: 11, y: 1.8 }, // -
	24: { x: 12, y: 1.8 }, // =
	51: { x: 13.0, y: 1.8 }, // backspace — left anchor; right edge aligns with Return stem

	// Bottom row (y = -0.60) — ISO layout; shifted up by 0.24 to halve inter-row gap vs home
	// Left Shift is 0.75u on ISO (narrow); ISO extra key (kc 50) fills the gap to Z.
	// Letter keys shifted -0.50u on x so B (x=6.25) sits exactly between G (5.75) and H (6.75).
	56: { x: 0.0, y: -0.6 }, // shift (L) — 0.75u, left-anchored from left edge
	50: { x: 1.25, y: -0.6 }, // ISO extra key (< > on AZERTY)
	6: { x: 2.25, y: -0.6 }, // z
	7: { x: 3.25, y: -0.6 }, // x
	8: { x: 4.25, y: -0.6 }, // c
	9: { x: 5.25, y: -0.6 }, // v
	11: { x: 6.25, y: -0.6 }, // b — exactly between G (5.75) and H (6.75)
	45: { x: 7.25, y: -0.6 }, // n
	46: { x: 8.25, y: -0.6 }, // m
	43: { x: 9.25, y: -0.6 }, // ,
	47: { x: 10.25, y: -0.6 }, // .
	44: { x: 11.25, y: -0.6 }, // /
	60: { x: 13.5, y: -0.6 }, // shift (R) — right-anchored; right edge aligns with Return (rx_ret ≈ 698 px)

	// Thumb row (y = -1.32) — fn, ctrl-L, alt-L, cmd-L | space | cmd-R, alt-R
	// ctrl-R removed; arrow cluster sits immediately after alt-R (4 px gap)
	63: { x: 0.0, y: -1.32 }, // fn — 1u wide, right-anchored; left edge aligns with Esc/Tab/Shift
	59: { x: 1.0, y: -1.32 }, // ctrl (L)
	58: { x: 2.0, y: -1.32 }, // alt / option (L)
	55: { x: 3.25, y: -1.32 }, // cmd (L) — 1.25u, right-anchored; 4 px gap after alt-L, space left = C.left
	49: { x: 6.5, y: -1.32 }, // space
	54: { x: 9.25, y: -1.32 }, // cmd (R) — 1.25u, left-anchored; space = exactly 5u wide
	61: { x: 10.5, y: -1.32 }, // alt / option (R) — 1 normal gap after cmd-R
	// Arrow cluster: left-arrow left edge sits 4 px after alt-R right edge
	// right-arrow right edge aligns with Return and right-shift (≈ 698 px)
	123: { x: 11.5, y: -1.32 }, // left arrow  — 4 px gap after alt-R
	126: { x: 12.5, y: -1.32 }, // up arrow   — top half
	125: { x: 12.5, y: -1.32 }, // down arrow — bottom half (same x; renderer offsets y)
	124: { x: 13.5, y: -1.32 }, // right arrow — right edge aligns with Return (rx_ret ≈ 698 px)

	// Function row (y = 2.70): Esc + F1-F12
	53: { x: 0, y: 2.7 }, // escape
	122: { x: 1.0, y: 2.7 }, // f1
	120: { x: 2.0, y: 2.7 }, // f2
	99: { x: 3.0, y: 2.7 }, // f3
	118: { x: 4.0, y: 2.7 }, // f4
	96: { x: 5.0, y: 2.7 }, // f5
	97: { x: 6.0, y: 2.7 }, // f6
	98: { x: 7.0, y: 2.7 }, // f7
	100: { x: 8.0, y: 2.7 }, // f8
	101: { x: 9.0, y: 2.7 }, // f9
	109: { x: 10.0, y: 2.7 }, // f10
	103: { x: 11.0, y: 2.7 }, // f11
	111: { x: 12.0, y: 2.7 } // f12
};

// Keys rendered at half the standard key height (KH / 2).
// "top" = upper half, "bottom" = lower half of the cell.
// Two keys sharing the same KEY_POSITIONS entry are stacked vertically.
const HALF_HEIGHT_KEYS = {
	126: 'top', // up arrow — upper half
	125: 'bottom' // down arrow — lower half
};

// =================================================================================
// Single source of truth for keycode → finger / hand / home assignments is
// `apps/ergoptia/src/_shared/layouts/data/keycodes/azerty.json` (DC-1). KEYCODE_DATA
// itself is generated from it by `npm run codegen:keycode-data:js` into
// _generated/keycode_data.js, loaded via a <script> tag immediately before this
// file in index.html — the global KEYCODE_DATA it declares is used below. The
// variante-en-A convention applies: the right hand types the physical left
// columns and vice-versa (so kc 0, the QWERTY 'a' key on the physical left, is
// assigned to r_pinky). The `home: true` flag marks the rest position of each
// finger.
// =================================================================================

// Fingers excluded from SFB analysis: thumbs press only space/modifiers (no content),
// and are anatomically free to alternate, so they cannot produce a same-finger bigram.
const SFB_EXCLUDED_FINGERS = new Set(['l_thumb', 'r_thumb']);
// Modifier/function-only keys excluded from SFB even though their finger is a content
// finger — pressing Shift/Ctrl/Tab etc. does not type a character, so they cannot
// participate in a content bigram.
const SFB_EXCLUDED_KCS = new Set([
	'48',
	'57',
	'56',
	'59',
	'55',
	'58',
	'61',
	'62',
	'63',
	'51',
	'36',
	'60'
]);

// Derived: kc_str → finger column (used for SFB pair detection).
const SFB_COLUMNS = (() => {
	const map = {};
	KEYCODE_DATA.forEach(({ kc, finger }) => {
		const kc_str = String(kc);
		if (SFB_EXCLUDED_FINGERS.has(finger)) return;
		if (SFB_EXCLUDED_KCS.has(kc_str)) return;
		map[kc_str] = finger;
	});
	return map;
})();

// Derived: kc_str → finger that types it (used by the distance metric).
const KEY_FINGER = (() => {
	const map = {};
	KEYCODE_DATA.forEach(({ kc, finger }) => {
		map[String(kc)] = finger;
	});
	return map;
})();

// Derived: finger → rest position { x, y } in KEY_POSITIONS coordinate units.
// Each finger's home key is the entry tagged `home: true` in KEYCODE_DATA;
// its physical position comes from KEY_POSITIONS.
const FINGER_HOME = (() => {
	const map = {};
	KEYCODE_DATA.forEach(({ kc, finger, home }) => {
		if (!home) return;
		const pos = KEY_POSITIONS[String(kc)];
		if (pos) map[finger] = { x: pos.x, y: pos.y };
	});
	return map;
})();

// Localised display labels for each finger identifier, resolved at render time
// from the active locale via window._i18n_strings.
// In "variante-en-A" the right hand types the physical left columns and vice-versa,
// so the display label swaps G/D vs. the logical finger name to match physical key position.
function _finger_label(key) {
	return (window._i18n_strings && window._i18n_strings['ui_typing.finger.' + key]) || key;
}

/**
 * The hand that owns a finger identifier. The identifiers are mirrored
 * (variante-en-A above): `l_*` types the physical right columns.
 * @param {string} finger - A KEYCODE_DATA finger, e.g. "l_idx".
 * @returns {'left'|'right'}
 */
function finger_hand(finger) {
	return finger.startsWith('l') ? 'right' : 'left';
}

/** The hand's letter in the interface language: G or D in French, L or R in English. */
function finger_hand_letter(finger) {
	return _finger_label(finger_hand(finger) === 'left' ? 'hand_l' : 'hand_r');
}

/** The finger's name without its hand, for the tables that give the hand its own column. */
function finger_bare_name(finger) {
	const name = _finger_label(finger);
	const letter = finger_hand_letter(finger);
	return name.endsWith(letter) ? name.slice(0, -letter.length).trim() : name;
}

// Pause-threshold buckets emitted by the keystats as cumulative cache fields.
// MUST stay in sync with UI_PAUSE_BUCKETS_MS in metrics/engine/journal/log_manager.lua
// — the JS side reads the bucket whose key matches the user-selected pause
// threshold. Adding a new value here requires also adding it to the Lua list
// and re-deploying so the buckets are populated for new data.
const UI_PAUSE_BUCKETS_MS = [1000, 2000, 3000, 5000, 10000, 20000, 30000, 60000];

/**
 * Returns the string-keyed bucket name that exactly matches `pause_thresh`.
 * If the user value is not one of the pre-aggregated thresholds (e.g. they
 * picked "sans filtrage" = 99999999), falls back to the largest bucket so
 * the cache still gives a useful answer.
 * @param {number} pause_thresh - User-selected pause threshold in ms.
 * @returns {string} The bucket key (e.g. "5000") used to index the cache maps.
 */
function pause_thresh_to_bucket_key(pause_thresh) {
	if (UI_PAUSE_BUCKETS_MS.includes(pause_thresh)) return String(pause_thresh);
	let chosen = UI_PAUSE_BUCKETS_MS[UI_PAUSE_BUCKETS_MS.length - 1];
	for (const t of UI_PAUSE_BUCKETS_MS) {
		if (t <= pause_thresh) chosen = t;
	}
	return String(chosen);
}

// Centralised tooltip text for the finger-travel distance metric. Reused by
// every UI surface that exposes "km parcourus" so the explanation stays
// consistent and updates in a single place.
const FINGER_DISTANCE_TOOLTIP_HTML = (() => {
	const NBSP = String.fromCharCode(160);
	return (
		`<strong>Calcul de la distance${NBSP}:</strong><br>` +
		`&nbsp;&nbsp;Pour chaque touche frappée, on calcule la distance euclidienne (en unités de touche, 1${NBSP}u${NBSP}=${NBSP}19,05${NBSP}mm) entre le centre de la touche et la position de repos du doigt qui l'a tapée${NBSP}: F${NBSP}/${NBSP}J pour les index, A${NBSP}S${NBSP}D et K${NBSP}L${NBSP};${NBSP}pour les autres, espace pour le pouce gauche, cmd droite pour le pouce droit. ` +
		`On compte un aller-retour (×${NBSP}2) puisque le doigt revient au repos.<br><br>` +
		`<strong>Cas particuliers${NBSP}:</strong><br>` +
		`&nbsp;&nbsp;• Si la touche frappée est la touche de repos elle-même (espace pour le pouce gauche par exemple), la distance est de 0.<br>` +
		`&nbsp;&nbsp;• Le décalage horizontal entre rangées d'un clavier ISO n'est pas pris en compte${NBSP}: on traite le clavier comme une grille orthogonale, ce qui simplifie le calcul et reste valide pour les claviers ortholinéaires.<br>` +
		`&nbsp;&nbsp;• Frapper deux fois la même touche ne compte pas deux allers-retours complets : la distance est sommée par-dessus le compteur de la touche, ce qui sous-estime légèrement les répétitions mais reflète bien la fatigue cumulée.<br><br>` +
		`<strong>Effet des toggles${NBSP}:</strong> diminue significativement quand les hotstrings ou l'IA génèrent des caractères à votre place — vos doigts ne se déplacent plus pour ces caractères-là.`
	);
})();

// Standard 2–3-letter abbreviations for ASCII non-printable characters (codes 0–31 and 127).
// These appear in the n-gram data when control characters are captured by the keystats.
const CONTROL_CHAR_NAMES = {
	0: 'NUL',
	1: 'SOH',
	2: 'STX',
	3: 'ETX',
	4: 'EOT',
	5: 'ENQ',
	6: 'ACK',
	7: 'BEL',
	8: 'BS',
	9: 'HT',
	10: 'LF',
	11: 'VT',
	12: 'FF',
	13: 'CR',
	14: 'SO',
	15: 'SI',
	16: 'DLE',
	17: 'DC1',
	18: 'DC2',
	19: 'DC3',
	20: 'DC4',
	21: 'NAK',
	22: 'SYN',
	23: 'ETB',
	24: 'CAN',
	25: 'EM',
	26: 'SUB',
	27: 'ESC',
	28: 'FS',
	29: 'GS',
	30: 'RS',
	31: 'US',
	127: 'DEL'
};

// =====================================================
// =====================================================
// ======= 5/ Control-Key Canonicalization Map =======
// =====================================================
// =====================================================

// Maps sc/kc key names (lowercase) to the canonical form produced by merge_dict
// for the same key in the c dict. merge_dict converts raw control chars as follows:
//   \x08 → "[BS]",  \x09 → "[TAB]",  \x0A/\x0D → "[ENTER]",  \x1B → "[ESC]",  \x1E → " "
// Any sc/kc entry whose lowercase name maps here will be merged into the same
// char_accum bucket as the c-dict entry, preventing duplicate rows in the
// characters tab for Space, BackSpace, Tab, Enter, Escape, and nav keys.
const SC_TO_CHAR_CANONICAL = {
	backspace: '[BS]',
	space: ' ',
	tab: '[TAB]',
	enter: '[ENTER]',
	return: '[ENTER]',
	escape: '[ESC]',
	// Navigation keys: sc dict may have bare "left"/"home"/etc. from older builds;
	// map them to the same bracket-marker keys logged by the c-dict path.
	left: '[LEFT]',
	right: '[RIGHT]',
	up: '[UP]',
	down: '[DOWN]',
	delete: '[DELETE]',
	home: '[HOME]',
	end: '[END]',
	pageup: '[PAGEUP]',
	pagedown: '[PAGEDOWN]',
	'[bs]': '[BS]',
	'[space]': ' ',
	'[tab]': '[TAB]',
	'[enter]': '[ENTER]',
	'[return]': '[ENTER]',
	'[esc]': '[ESC]',
	'[left]': '[LEFT]',
	'[right]': '[RIGHT]',
	'[up]': '[UP]',
	'[down]': '[DOWN]',
	'[delete]': '[DELETE]',
	'[home]': '[HOME]',
	'[end]': '[END]',
	'[pageup]': '[PAGEUP]',
	'[pagedown]': '[PAGEDOWN]',
	// F-keys: kc-fallback emits bare names ("f1") while c-dict logs bracket markers ("[F1]");
	// both must collapse into the same row in the Characters tab.
	f1: '[F1]',
	f2: '[F2]',
	f3: '[F3]',
	f4: '[F4]',
	f5: '[F5]',
	f6: '[F6]',
	f7: '[F7]',
	f8: '[F8]',
	f9: '[F9]',
	f10: '[F10]',
	f11: '[F11]',
	f12: '[F12]',
	f13: '[F13]',
	f14: '[F14]',
	f15: '[F15]',
	'[f1]': '[F1]',
	'[f2]': '[F2]',
	'[f3]': '[F3]',
	'[f4]': '[F4]',
	'[f5]': '[F5]',
	'[f6]': '[F6]',
	'[f7]': '[F7]',
	'[f8]': '[F8]',
	'[f9]': '[F9]',
	'[f10]': '[F10]',
	'[f11]': '[F11]',
	'[f12]': '[F12]',
	'[f13]': '[F13]',
	'[f14]': '[F14]',
	'[f15]': '[F15]',
	// CapsLock: same deduplication need between c-dict "[CAPS]" and kc-fallback "capslock"
	capslock: '[CAPS]',
	'[caps]': '[CAPS]'
};

// macOS virtual keycode → human-readable key name.
// Used by the Keycodes tab to display readable labels instead of raw integers.
// Source: HIToolbox/Events.h (kVK_* constants), macOS Carbon reference.
const KEYCODE_NAMES = {
	0: 'a',
	1: 's',
	2: 'd',
	3: 'f',
	4: 'h',
	5: 'g',
	6: 'z',
	7: 'x',
	8: 'c',
	9: 'v',
	10: '< >',
	11: 'b',
	12: 'q',
	13: 'w',
	14: 'e',
	15: 'r',
	16: 'y',
	17: 't',
	18: '1',
	19: '2',
	20: '3',
	21: '4',
	22: '6',
	23: '5',
	24: '=',
	25: '9',
	26: '7',
	27: '-',
	28: '8',
	29: '0',
	30: ']',
	31: 'o',
	32: 'u',
	33: '[',
	34: 'i',
	35: 'p',
	36: 'return',
	37: 'l',
	38: 'j',
	39: "'",
	40: 'k',
	41: ';',
	42: '\\',
	43: ',',
	44: '/',
	45: 'n',
	46: 'm',
	47: '.',
	48: 'tab',
	49: 'space',
	50: '`',
	51: 'backspace',
	53: 'escape',
	54: 'r-cmd',
	55: 'cmd',
	56: 'shift',
	57: 'capslock',
	58: 'alt',
	59: 'ctrl',
	60: 'r-shift',
	61: 'r-alt',
	62: 'r-ctrl',
	63: 'fn',
	76: 'enter',
	96: 'f5',
	97: 'f6',
	98: 'f7',
	99: 'f3',
	100: 'f8',
	101: 'f9',
	103: 'f11',
	105: 'f13',
	107: 'f14',
	109: 'f10',
	111: 'f12',
	113: 'f15',
	114: 'help',
	115: 'home',
	116: 'pageup',
	117: 'delete',
	118: 'f4',
	119: 'end',
	120: 'f2',
	121: 'pagedown',
	122: 'f1',
	123: 'left',
	124: 'right',
	125: 'down',
	126: 'up'
};
