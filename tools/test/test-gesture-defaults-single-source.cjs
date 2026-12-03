// tools/test/test-gesture-defaults-single-source.cjs

/**
 * ==============================================================================
 * MODULE: Gesture Recommended Actions Single-Source Guard
 * DESCRIPTION:
 * « Restaurer les valeurs conseillées » under Gestures puts every slot back to
 * Ergopti's recommended action. That value is declared once, per platform, in
 * the features manifest (`gestures.<slot>`), while neutral defaults initialize fresh
 * config.toml. macOS kept its own table (DEFAULT_GESTURES) and Windows its own
 * map (GESTURE_FACTORY_DEFAULTS); the macOS table had already drifted: the
 * manifest bound the two-finger left swipe and the three horizontal axes that
 * the macOS runtime left unbound, so a fresh configuration and a restore gave
 * two different trackpads.
 *
 * WHAT THIS PINS:
 *   1. Neither driver spells a slot's recommended action in source: macOS
 *      builds RECOMMENDED_GESTURES from the manifest reader over its slot lists,
 *      Windows builds GESTURE_FACTORY_DEFAULTS from the manifest reader over
 *      GestureSlotIds().
 *   2. Every slot each driver iterates has a manifest entry on that platform,
 *      so the build cannot fail at load.
 *   3. The swipe minimums (a pair's 3.0 mm, GSD-3) and the Linux decoder's
 *      own swipe minimum, pair-scroll travel and fallback resolution (GSD-2)
 *      are the shared timings registry's [gestures] keys, and no gesture
 *      source declares one, in millimetres or in device units.
 *   4. The three-finger horizontal swipes ship incremental, every swipe
 *      slot's step is its direction family's (25 mm
 *      horizontal and diagonal, 20 vertical), the first step is the swipe
 *      minimum, and the macOS engine keeps no step of its own (maintainer,
 *      2026-12-03).
 * A hand copy that is found is also compared value by value, so the report
 * names the slots that drifted. The Lua and AHK suites check the built values
 * at runtime.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');
const { parse: parseToml } = require('smol-toml');

const ROOT = path.resolve(__dirname, '..', '..');
const SP = path.join(ROOT, 'static', 'ergopti_plus');
const read = (rel) => fs.readFileSync(path.join(SP, rel), 'utf8');

const MACOS_FILE = 'macos/gestures/engine/init.lua';
const WINDOWS_FILE = 'windows/gestures/engine/actions.ahk';
const WINDOWS_SLOTS_FILE = 'windows/gestures/engine/constants.ahk';

const errors = [];

// One recommended gesture set on every OS (maintainer, 2026-11-03): the
// four-finger tap is the monitor-local Alt-Tab on all three.
for (const platform of ['ahk', 'hs', 'linux'])
	if (manifestDefaults(platform).get('tap_4') !== 'alt_tab_monitor')
		errors.push(`The four-finger tap must recommend monitor-local Alt-Tab on ${platform}.`);
// The macOS direction, where the content follows the fingers, on Windows and
// macOS; Linux keeps its swipes "none" because the desktop also acts on them
// (the 2026-10-24 rule), and has no Mission Control for the five-finger swipe.
const RECOMMENDED_SET = {
	swipe_3_left: ['tab_next', 'tab_next', 'none'],
	swipe_3_right: ['tab_prev', 'tab_prev', 'none'],
	swipe_3_up: ['tab_new', 'tab_new', 'none'],
	swipe_3_down: ['tab_close', 'tab_close', 'none'],
	swipe_4_left: ['desktop_next', 'space_next', 'none'],
	swipe_4_right: ['desktop_prev', 'space_prev', 'none'],
	swipe_4_up: ['win_app_next', 'win_app_next', 'none'],
	swipe_4_down: ['win_app_prev', 'win_app_prev', 'none'],
	swipe_5_up: [undefined, 'mission_control', 'none'],
	swipe_5_down: [undefined, 'app_expose', 'none'],
	tap_3: ['left_click_toggle', 'left_click_toggle', 'left_click_toggle'],
	tap_4: ['alt_tab_monitor', 'alt_tab_monitor', 'alt_tab_monitor']
};
['ahk', 'hs', 'linux'].forEach((platform, index) => {
	const actual = manifestDefaults(platform);
	for (const [slot, values] of Object.entries(RECOMMENDED_SET))
		if (actual.get(slot) !== values[index])
			errors.push(
				`${platform} must recommend ${values[index]} for ${slot}, got ${actual.get(slot)} (maintainer, 2026-11-03).`
			);
});
// The three-finger horizontal swipes step through tabs (maintainer,
// 2026-12-03): they ship incremental, and the mode's own rule keeps a normal
// swipe to one tab (incremental-step-by-direction).
const slotModes = manifestEntries('gestures.modes');
for (const slot of ['swipe_3_left', 'swipe_3_right']) {
	const mode = slotModes.get(slot);
	if (!mode || mode.default !== 'incremental' || mode.recommended !== 'incremental')
		errors.push(
			`gestures.modes.${slot} must default to and recommend "incremental", got default ${mode && mode.default}, recommended ${mode && mode.recommended}.`
		);
}
// Every swipe slot's step is its direction family's, the values the manifest's
// gestures.sensitivities header justifies from the trackpad's size, and the
// first step is the swipe minimum: a short swipe runs one action, a normal one
// one, a long sweep more (maintainer, 2026-12-03).
const timingsGestures = parseToml(read('_shared/core/timing/data/constants.toml')).gestures || {};
const FAMILY_STEP = { horizontal: 25, vertical: 20, diagonal: 25 };
if (timingsGestures.incremental_first_step_mm !== timingsGestures.swipe_minimum_mm)
	errors.push(
		`[gestures] incremental_first_step_mm (${timingsGestures.incremental_first_step_mm}) must equal swipe_minimum_mm (${timingsGestures.swipe_minimum_mm}): the first action fires once the swipe is recognised.`
	);
const stepFamily = (slot) => {
	const direction = slot.replace(/^swipe_\d_/, '');
	if (['left', 'right', 'horiz'].includes(direction)) return 'horizontal';
	if (['up', 'down'].includes(direction)) return 'vertical';
	if (/^(left|right)_(up|down)$/.test(direction)) return 'diagonal';
	return null;
};
const slotSteps = manifestEntries('gestures.sensitivities');
if (slotSteps.size === 0) errors.push('The manifest declares no gestures.sensitivities entry.');
for (const [slot, entry] of slotSteps) {
	const family = stepFamily(slot);
	if (!family) {
		errors.push(`gestures.sensitivities.${slot} has no direction family.`);
		continue;
	}
	if (entry.default !== FAMILY_STEP[family] || entry.recommended !== FAMILY_STEP[family])
		errors.push(
			`gestures.sensitivities.${slot} must default to and recommend the ${family} step ${FAMILY_STEP[family]}, got default ${entry.default}, recommended ${entry.recommended}.`
		);
}
// No gesture source keeps a step of its own: the macOS engine fell back to a
// local 3.5 (SCALE_DIV) and its init gave the axis slots DEFAULT_SENSITIVITY.
const STEP_LITERAL =
	/\b(SCALE_DIV|DEFAULT_SENSITIVITY|DEFAULT_STEP\w*|FIRST_STEP)\s*(?:=|:=)\s*-?\d/;
// The menu also marked 3.5 as every slot's default and fell back to it.
const FORMER_STEP = /(?:^|[^\d.])3\.5(?!\d)/;
for (const rel of [
	'macos/gestures/engine/engine.lua',
	'macos/gestures/engine/init.lua',
	'macos/gestures/ui/menu/gestures.lua'
])
	read(rel)
		.split('\n')
		.forEach((line, index) => {
			const code = line.replace(/--.*$/, '');
			if (STEP_LITERAL.test(code) || FORMER_STEP.test(code))
				errors.push(
					`${rel}:${index + 1} declares a swipe step locally; read the slot's manifest default.`
				);
		});

// ==================================================
// ==================================================
// ======= 1/ The manifest ==========================
// ==================================================
// ==================================================

/**
 * Every features manifest entry, each tagged with its section prefix.
 * @returns {object[]} Entries with a `path_prefix` field.
 */
function manifestList() {
	const raw = read('_shared/settings/data/features/manifest.toml').replace(
		/^\[\[features\.([^\]]+)\]\]\r?$/gm,
		(_m, prefix) => `[[entries]]\npath_prefix = "${prefix}"`
	);
	return parseToml(raw).entries || [];
}

/**
 * The manifest entries of one section, by id.
 * @param {string} prefix Section prefix, e.g. "gestures.modes".
 * @returns {Map<string, object>} id -> entry.
 */
function manifestEntries(prefix) {
	const out = new Map();
	for (const entry of manifestList()) if (entry.path_prefix === prefix) out.set(entry.id, entry);
	return out;
}

/**
 * The gesture action defaults the manifest declares for one platform.
 * @param {string} platform "ahk", "hs" or "linux".
 * @returns {Map<string, string>} slot -> action.
 */
function manifestDefaults(platform) {
	const out = new Map();
	for (const entry of manifestList()) {
		if (entry.path_prefix !== 'gestures' || entry.type !== 'action') continue;
		if (Array.isArray(entry.platforms) && !entry.platforms.includes(platform)) continue;
		const perPlatform = entry.recommended_per_platform || {};
		out.set(
			entry.id,
			perPlatform[platform] !== undefined ? perPlatform[platform] : entry.recommended
		);
	}
	return out;
}

/**
 * The string literals of one table/array body.
 * @param {string} body Source between the braces or brackets.
 * @returns {string[]}
 */
function quoted(body) {
	return [...body.matchAll(/"([a-z0-9_]+)"/g)].map((m) => m[1]);
}

// ==================================================
// ==================================================
// ======= 2/ macOS =================================
// ==================================================
// ==================================================

{
	const src = read(MACOS_FILE);
	const hs = manifestDefaults('hs');
	if (hs.size < 30)
		errors.push(
			`the manifest declares ${hs.size} macOS gesture slot(s) — the manifest scan is broken.`
		);

	const literal = src.match(/M\.DEFAULT_GESTURES\s*=\s*\{([\s\S]*?)\n\}/);
	const pairs = literal ? [...literal[1].matchAll(/^\s*([a-z0-9_]+)\s*=\s*"([a-z0-9_]+)"/gm)] : [];
	if (pairs.length > 0) {
		const drift = pairs
			.filter(([, slot, action]) => hs.get(slot) !== action)
			.map(([, slot, action]) => `${slot} (macOS "${action}", manifest "${hs.get(slot)}")`);
		errors.push(
			`${MACOS_FILE} spells ${pairs.length} recommended action(s) by hand in DEFAULT_GESTURES` +
				(drift.length ? `, ${drift.length} of them drifted: ${drift.join(', ')}` : '') +
				'.'
		);
	}
	if (
		!/M\.DEFAULT_GESTURES\[slot\]\s*=\s*Manifest\.default_for\("gestures\."\s*\.\.\s*slot\)/.test(
			src
		)
	) {
		errors.push(
			`${MACOS_FILE} must build DEFAULT_GESTURES from Manifest.default_for("gestures." .. slot).`
		);
	}

	if (
		!src.includes('M.RECOMMENDED_GESTURES[slot] = Manifest.recommended_for("gestures." .. slot)')
	) {
		errors.push(
			`${MACOS_FILE} must project explicit recommendations separately from neutral defaults.`
		);
	}

	const slots = [];
	for (const name of ['SINGLE_SLOTS', 'AXIS_SLOTS']) {
		const m = src.match(new RegExp('M\\.' + name + '\\s*=\\s*\\{([\\s\\S]*?)\\}'));
		if (!m) errors.push(`${MACOS_FILE} declares no M.${name}.`);
		else slots.push(...quoted(m[1]));
	}
	if (slots.length < 30)
		errors.push(`${MACOS_FILE} lists ${slots.length} slot(s) — the slot scan is broken.`);
	for (const slot of slots) {
		if (typeof hs.get(slot) !== 'string')
			errors.push(`the manifest has no macOS default for gestures.${slot}.`);
	}
}

// ==================================================
// ==================================================
// ======= 3/ Windows ===============================
// ==================================================
// ==================================================

{
	const src = read(WINDOWS_FILE);
	const ahk = manifestDefaults('ahk');
	if (ahk.size < 10)
		errors.push(
			`the manifest declares ${ahk.size} Windows gesture slot(s) — the manifest scan is broken.`
		);

	const literal = src.match(/GESTURE_FACTORY_DEFAULTS\s*:=\s*Map\(([\s\S]*?)\n\)/);
	if (literal) {
		const values = quoted(literal[1]);
		const drift = [];
		for (let i = 0; i + 1 < values.length; i += 2) {
			if (ahk.get(values[i]) !== values[i + 1])
				drift.push(`${values[i]} (Windows "${values[i + 1]}", manifest "${ahk.get(values[i])}")`);
		}
		errors.push(
			`${WINDOWS_FILE} spells ${values.length / 2} recommended action(s) by hand in GESTURE_FACTORY_DEFAULTS` +
				(drift.length ? `, ${drift.length} of them drifted: ${drift.join(', ')}` : '') +
				'.'
		);
	}
	if (!/global GESTURE_FACTORY_DEFAULTS\s*:=\s*GestureRecommendedActions\(\)/.test(src)) {
		errors.push(
			`${WINDOWS_FILE} must take GESTURE_FACTORY_DEFAULTS from GestureRecommendedActions().`
		);
	}

	if (
		!src.includes(
			'GestureAssignments[_GestureAssignmentSlot] := ManifestDefaultFor("gestures." . _GestureAssignmentSlot)'
		)
	) {
		errors.push(`${WINDOWS_FILE} must initialize assignments with neutral defaults.`);
	}

	const constants = read(WINDOWS_SLOTS_FILE);
	if (!/ManifestRecommendedFor\("gestures\."\s*\.\s*Slot\)/.test(constants)) {
		errors.push(
			`${WINDOWS_SLOTS_FILE} must read each recommended action with ManifestRecommendedFor("gestures." . Slot).`
		);
	}
	const slotList = constants.match(/GestureSlotIds\(\)\s*\{[\s\S]*?static Slots := \[([\s\S]*?)\]/);
	const slots = slotList ? quoted(slotList[1]) : [];
	if (slots.length < 10)
		errors.push(`${WINDOWS_SLOTS_FILE} lists ${slots.length} slot(s) — the slot scan is broken.`);
	for (const slot of slots) {
		if (typeof ahk.get(slot) !== 'string')
			errors.push(`the manifest has no Windows default for gestures.${slot}.`);
	}
}

// ==================================================
// ==================================================
// ======= 4/ Report ================================
// ==================================================
// ==================================================

const linuxSource = read('linux/gestures/engine/manager.lua');
if (
	!linuxSource.includes(
		'M.RECOMMENDED_GESTURES[slot] = Manifest.recommended_for("gestures." .. slot)'
	) ||
	!/function M\.reset_defaults\(\)[\s\S]*?pairs\(M\.RECOMMENDED_GESTURES\)/.test(linuxSource)
) {
	errors.push(
		'Linux must project and restore explicit gesture recommendations separately from initialization.'
	);
}
// Linux recommends the Windows binding of every slot both drivers have
// (decision of 2026-10-22), except what the desktop also does: the touchpad is
// read without being grabbed, so the three- and four-finger swipes recommend
// "none" (decision of 2026-10-24, test-recommended-defaults-rule.cjs). Fresh
// configurations still start neutral: only an explicit restore applies these.
const windowsRecommendations = manifestDefaults('ahk');
const LINUX_UNASSIGNED = (slot) => /^swipe_[34]_/.test(slot);
for (const [slot, action] of manifestDefaults('linux')) {
	if (!windowsRecommendations.has(slot)) continue;
	const expected = LINUX_UNASSIGNED(slot) ? 'none' : windowsRecommendations.get(slot);
	if (action !== expected)
		errors.push(
			`Linux gesture recommendation gestures.${slot} must be ${expected}, found ${action}.`
		);
}
const linuxDefaults = (() => {
	const entries = parseToml(read('_shared/settings/data/features/manifest.toml')).features.gestures;
	return entries.filter((entry) => (entry.platforms || []).includes('linux'));
})();
for (const entry of linuxDefaults) {
	const neutral = entry.default_per_platform?.linux ?? entry.default;
	if (entry.type === 'action' && neutral !== 'none')
		errors.push(`Linux gesture default gestures.${entry.id} must stay neutral (none).`);
}

// ==================================================
// ==================================================
// ======= 5/ Swipe minimums ========================
// ==================================================
// ==================================================

// GSD-3 (maintainer, 2026-11-11): the swipe minimums, a pair's 3.0 mm among
// them, live once in the shared timings registry; macOS and Linux read them
// through timings.count and no gesture source spells a copy.
// GSD-2 (maintainer, 2026-11-11): the Linux decoder's swipe minimum and
// pair-scroll travel moved from 120 device units to millimetres through the
// pad's resolution, beside them in the same registry.
const SWIPE_MINIMUMS = {
	swipe_minimum_mm: 1.5,
	pair_swipe_minimum_mm: 3.0,
	pair_diagonal_minimum_mm: 5.0,
	decoder_swipe_minimum_mm: 10.0,
	pair_scroll_travel_mm: 10.0,
	touchpad_fallback_units_per_mm: 12
};
const registryGestures = parseToml(read('_shared/core/timing/data/constants.toml')).gestures || {};
for (const [key, value] of Object.entries(SWIPE_MINIMUMS))
	if (registryGestures[key] !== value)
		errors.push(
			`[gestures] ${key} must be ${value} in the shared timings registry, found ${registryGestures[key]}.`
		);
const MINIMUM_LITERAL =
	/\b(SWIPE_MIN\w*|DIAG_MIN\w*|\w*_MINIMUM_MM|PAIR_SCROLL_TRAVEL\w*|\w*SWIPE_THRESHOLD|\w*UNITS_PER_MM)\s*(?:=|:=)\s*-?\d/;
const gestureSources = (dir) =>
	fs.existsSync(path.join(SP, dir))
		? fs
				.readdirSync(path.join(SP, dir), { recursive: true })
				.filter((name) => /\.(lua|ahk)$/.test(name))
				.map((name) => path.join(dir, name))
		: [];
for (const rel of [
	...gestureSources('_shared/gestures/engine'),
	...gestureSources('macos/gestures'),
	...gestureSources('linux/gestures'),
	...gestureSources('windows/gestures')
]) {
	read(rel)
		.split('\n')
		.forEach((line, index) => {
			if (MINIMUM_LITERAL.test(line))
				errors.push(
					`${rel}:${index + 1} declares a swipe minimum locally; read [gestures] *_minimum_mm from the timings registry.`
				);
		});
}

if (errors.length > 0) {
	console.error('\x1b[31m[FAIL] Gesture recommended actions are not single-sourced:\x1b[0m');
	for (const error of errors) console.error(`  - ${error}`);
	process.exit(1);
}

console.log(
	'\x1b[32m[OK] macOS and Windows build their recommended gesture actions from the manifest; the swipe minimums come from the shared timings registry.\x1b[0m'
);
