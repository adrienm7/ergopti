// tools/build/gen-tap-hold-android-data.cjs

/**
 * ==============================================================================
 * MODULE: Tap-Hold Android Data Generator
 * DESCRIPTION:
 * Writes {tap_hold.package}/_generated/android/engine/TapHoldData.java: what the
 * Java tap-hold engine decides with, the place of every key of a physical
 * keyboard, and the names of the keys.
 *
 * FEATURES & RATIONALE:
 * 1. The tap-hold data is the one the browser engine reads (collect() of
 *    gen-tap-hold-web-data.cjs), so both engines decide with the same numbers.
 * 2. The Linux kernel of Android gives each key the code of evdev, which the
 *    registry of physical keys names: no table of places is typed on Android.
 * 3. The keyboard reads the layers themselves from their files (LayerFile.java):
 *    only the names that differ between the engines and these files are here.
 *
 * USAGE:
 *     node {tools.build}/gen-tap-hold-android-data.cjs
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const { parse: parseToml } = require('smol-toml');
const { shared } = require('../lib/paths.cjs');
const { collect, SOURCES } = require('./gen-tap-hold-web-data.cjs');

const OUT = repoPaths.abs(
	'tap_hold.package',
	'_generated',
	'android',
	'engine',
	'TapHoldData.java'
);
/** The home row modifiers and the tap dances, which the browser engine does not have. */
const HOME_ROW = shared('tap_hold', 'data', 'home_row.toml');
const SHARED_FILE = shared('tap_hold', 'data', 'shared_file.toml');
/** The system key, as the home row names it. */
const HOME_SYSTEM_KEY = 'super';

const text = (value) => JSON.stringify(value);
const texts = (name, values) =>
	`\tstatic final List<String> ${name} = Arrays.asList(${values.map(text).join(', ')});`;
const lines = (name, values) =>
	`\tpublic static final String[] ${name} = {\n${values.map((value) => `\t\t${text(value)},`).join('\n')}\n\t};`;

/** Every keyboard key of the registry, « evdev name », by the name the engine gives it. */
function keys(nameOf) {
	const registry = JSON.parse(fs.readFileSync(SOURCES.physicalKeys, 'utf8')).keys;
	return Object.entries(registry)
		.filter(([, { kind, evdev }]) => kind === 'key' && Number.isInteger(evdev))
		.map(([code, { evdev }]) => `${evdev} ${nameOf(code)}`);
}

/** The keys an engine names in its own way, « name code », as the layer files name them. */
function codes(nameOf) {
	const registry = JSON.parse(fs.readFileSync(SOURCES.physicalKeys, 'utf8')).keys;
	return Object.keys(registry)
		.filter((code) => nameOf(code) !== code)
		.map((code) => `${nameOf(code)} ${code}`);
}

/** The constants of the home row: its settings, its keys by hand, its orders. */
function homeRow(nameOf) {
	const {
		defaults,
		hands,
		flow,
		fingers,
		presets,
		modifier_keys: modifiers
	} = parseToml(fs.readFileSync(HOME_ROW, 'utf8'));
	const named = (codes) => codes.map(nameOf);
	const typed = [...hands.left, ...hands.right, ...flow.also].filter(
		(code) => !flow.except.includes(code)
	);
	return [
		`\tpublic static final int HOME_HOLD_MS = ${defaults.hold_ms};`,
		`\tpublic static final int HOME_IDLE_MS = ${defaults.prior_idle_ms};`,
		`\tpublic static final int HOME_QUICK_MS = ${defaults.quick_tap_ms};`,
		lines('HOME_LEFT', named(fingers.left)),
		lines('HOME_RIGHT', named(fingers.right)),
		lines('HAND_LEFT', named(hands.left)),
		lines('HAND_RIGHT', named(hands.right)),
		lines('TYPED', named(typed)),
		lines('HOME_MODIFIERS', named(modifiers.codes)),
		'\t/** « name modifier modifier modifier modifier », from the little finger to the index. */',
		lines(
			'HOME_ORDERS',
			Object.entries(presets).map(([name, order]) => [name, ...order].join(' '))
		),
		`\tpublic static final String HOME_SYSTEM = ${text(HOME_SYSTEM_KEY)};`
	].join('\n');
}

/** The constants of the tap dances. */
function dances() {
	const { tap_dance: dance } = parseToml(fs.readFileSync(SHARED_FILE, 'utf8'));
	const { keys } = parseToml(fs.readFileSync(SOURCES.defaults, 'utf8')).tap_hold;
	const shipped = Object.entries(keys).flatMap(([id, fields]) =>
		Object.entries(fields).flatMap(([name, action]) => {
			const [, kind, count] = /^(tap_action|hold_after_taps)_(\d+)$/.exec(name) ?? [];
			// A hold after one tap is that of the second press
			if (kind)
				return [
					`${id} ${kind === 'tap_action' ? 'tap' : 'hold'} ${kind === 'tap_action' ? count : Number(count) + 1} ${action}`
				];
			return [];
		})
	);
	const superseded = Object.entries(dance.superseded_by).map(([action, later]) =>
		[action, ...later].join(' ')
	);
	return [
		`\tpublic static final int MOST_TAPS = ${dance.max_tap_count};`,
		texts('AT_ONCE', dance.at_once_keys),
		'\t/** « action later », an action that leaves no trace once one of the later ones ran. */',
		lines('SUPERSEDED', superseded),
		'\t/** « key tap|hold press what », the several taps the computers advise. */',
		lines('PRESET_DANCES', shipped)
	].join('\n');
}

/** The Java source. */
function render() {
	const data = collect();
	const ids = new Map(data.catalog.map(({ id, code }) => [code, id]));
	const nameOf = (code) => ids.get(code) ?? code;
	const preset = Object.entries(data.preset).map(([id, { tap, hold, hold_layer: layer }]) =>
		[id, tap ?? '', hold ?? '', layer ?? ''].join(' ')
	);
	const results = Object.entries(data.one_shot_shift.results).map(([from, to]) => from + to);
	return `// TapHoldData.java
package ergopti.taphold;

import java.util.Arrays;
import java.util.List;

/**
 * GENERATED by ${path.basename(__filename)} from the shared tap-hold, key and
 * layer files. Do not edit: change them, then run npm run gen.
 */
public final class TapHoldData {
	/** The keys that may have two roles, in the order of the menus of the computers. */
	public static final List<String> IDS = Arrays.asList(
${data.catalog.map(({ id }) => `\t\t${text(id)}`).join(',\n')}
	);
${texts('MODIFIERS', Object.keys(data.modifier_keys))}
${texts('ROLLOVER', data.rollover_keys)}
${texts('HOLD_MODIFIERS', data.hold_picker.modifiers)}
${texts('HOLD_LAYERS', data.hold_picker.layers)}
	public static final int TAP_MIN_MS = ${data.timings.tap_min_ms};
	public static final int ACTIVATION_MS = ${data.timings.default_activation_ms};
	public static final int MAX_ACTIVATION_MS = ${data.timings.max_activation_ms};
	public static final int ONE_SHOT_TIMEOUT_MS = ${data.timings.one_shot_timeout_ms};
	public static final int LONE_TAP_MAX_MS = ${data.lone_modifier_tap_max_ms.default};
	/** What the one-shot Shift writes: the sign of the key, then its result. */
${lines('ONE_SHOT_RESULTS', results)}
	public static final String ONE_SHOT_MAGIC = ${text(data.one_shot_shift.magic_key_result)};
	/** « key tap hold layer », separated by one space each; a missing one is empty. */
${lines('PRESET', preset)}
	/** « evdev name » of every key of a keyboard. */
${lines('KEYS', keys(nameOf))}
	/** « name code » of the keys the engines name in their own way. */
${lines('CODES', codes(nameOf))}
${homeRow(nameOf)}
${dances()}

	private TapHoldData() {}
}
`;
}

module.exports = { OUT, render };

if (require.main === module) {
	fs.mkdirSync(path.dirname(OUT), { recursive: true });
	fs.writeFileSync(OUT, render());
}
