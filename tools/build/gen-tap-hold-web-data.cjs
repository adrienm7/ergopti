// tools/build/gen-tap-hold-web-data.cjs

/**
 * ==============================================================================
 * MODULE: Tap-Hold Web Data Generator
 * DESCRIPTION:
 * Emits {packages}/features/tap-hold/_generated/web/tap_hold_data.js, the
 * browser projection of the shared tap-hold data the drivers read at runtime:
 * the key catalogue with each key's KeyboardEvent.code, the typing keys of
 * [tap_hold.rollover], the hold picker, the shipped preset ([tap_hold.keys.*]),
 * the timings of the timing registry, the bounds and default of the lone
 * modifier tap window and of the one-shot timeout, and the one-shot Shift
 * results.
 *
 * FEATURES & RATIONALE:
 * 1. A page cannot read TOML cheaply, so the projection is generated and
 *    test-tap-hold-web-data.cjs fails when the committed file disagrees with
 *    the sources: no number is copied by hand into the web engine.
 * 2. A catalogue key's KeyboardEvent.code is derived, never written: the Linux
 *    engine's KEY_CODES gives its evdev code (the column the catalogue test
 *    already holds to the engine), and physical_keys.json, the registry of
 *    physical-key identity, gives the code of that evdev position. Only the
 *    keys of the `linux` column are projected: the web engine follows the
 *    Windows and Linux semantics, and those are the keys that engine resolves
 *    to one physical key (the Copilot chord, Fn and the Mac keys are not).
 * 3. Fail fast: a key the registry cannot place, a missing timing or a bound
 *    that disagrees with its declaration stops the generator.
 *
 * USAGE:
 *     node {tools.build}/gen-tap-hold-web-data.cjs          (write)
 *     node {tools.build}/gen-tap-hold-web-data.cjs --check  (exit 1 when stale)
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');
const { parse: parseToml } = require('smol-toml');
const { KEY, LEAF } = require('../lib/_generated/config_keys.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
const { shared } = require('../lib/paths.cjs');

// ============================
// ======= 1/ Sources =========
// ============================

const ROOT = repoPaths.REPO_ROOT;
const SOURCES = Object.freeze({
	defaults: shared('tap_hold', 'data', 'defaults.toml'),
	timings: shared('core', 'timing', 'data', 'constants.toml'),
	valueSchema: shared('settings', 'data', 'value_schema', 'value_schema.json'),
	manifest: shared('settings', 'data', 'features', 'manifest.toml'),
	oneShot: shared('tap_hold', 'data', 'one_shot_shift.json'),
	physicalKeys: shared('layouts', 'data', 'keycodes', 'physical_keys.json'),
	linuxEngine: repoPaths.abs('ergoptia.linux', 'tap_hold', 'engine', 'engine.lua')
});
const OUT = repoPaths.abs(
	'packages',
	'features',
	'tap-hold',
	'_generated',
	'web',
	'tap_hold_data.js'
);
/** The engine's module, as the output imports the type of a binding from it. */
const ENGINE = path
	.relative(
		path.dirname(OUT),
		repoPaths.abs('packages', 'features', 'tap-hold', 'src', 'web', 'engine.js')
	)
	.split(path.sep)
	.join('/');
/** This generator, as the header of its output names it. */
const SCRIPT = repoPaths.rel('tools.build', path.basename(__filename));

// The eight modifier positions of a keyboard, by W3C code, and the hold-picker
// modifier each one usually is (the role infra/evdev_codes MODIFIER_OF gives
// the same evdev positions; AltRight is AltGr, never Alt).
const MODIFIER_ROLE_OF_CODE = Object.freeze({
	ControlLeft: 'ctrl',
	ControlRight: 'ctrl',
	ShiftLeft: 'shift',
	ShiftRight: 'shift',
	AltLeft: 'alt',
	AltRight: 'alt_gr',
	MetaLeft: 'win',
	MetaRight: 'win'
});

// ============================
// ======= 2/ Readers =========
// ============================

/** The repository-relative POSIX path of an absolute one. */
function relative(file) {
	return path.relative(ROOT, file).split(path.sep).join('/');
}

/**
 * Reads one source file as UTF-8.
 * @param {string} file Absolute path.
 * @returns {string} The text.
 */
function read(file) {
	return fs.readFileSync(file, 'utf8');
}

/**
 * Throws a generator error naming its source.
 * @param {string} message What is wrong.
 * @returns {never}
 */
function fail(message) {
	throw new Error('[gen-tap-hold-web-data] ' + message);
}

/**
 * Reads a whole number of milliseconds from a parsed table.
 * @param {object} table Parsed TOML table.
 * @param {string} key Field name.
 * @param {string} where Source label for the error.
 * @returns {number} The value.
 */
function wholeMs(table, key, where) {
	const value = table[key];
	if (!Number.isInteger(value) || value < 0) fail(`${where} ${key} is not a whole number of ms`);
	return value;
}

/**
 * The Linux engine's catalogue id -> evdev code table (M.KEY_CODES).
 * @returns {Map<string, number>} Id -> evdev code.
 */
function linuxKeyCodes() {
	const match = read(SOURCES.linuxEngine).match(/M\.KEY_CODES\s*=\s*\{([\s\S]*?)\}/);
	if (!match) fail('linux/tap_hold/engine/engine.lua declares no M.KEY_CODES');
	const codes = new Map();
	for (const entry of match[1].matchAll(/([a-z_]+)\s*=\s*(\d+)/g))
		codes.set(entry[1], Number(entry[2]));
	if (codes.size === 0) fail('M.KEY_CODES is empty');
	return codes;
}

/**
 * The W3C code of every evdev key position of the physical-key registry.
 * @returns {Map<number, string>} Evdev code -> KeyboardEvent.code.
 */
function codeOfEvdev() {
	const registry = JSON.parse(read(SOURCES.physicalKeys)).keys;
	const out = new Map();
	for (const [code, record] of Object.entries(registry)) {
		if (record.kind !== 'key' || !Number.isInteger(record.evdev)) continue;
		if (out.has(record.evdev))
			fail(`evdev ${record.evdev} is both ${out.get(record.evdev)} and ${code}`);
		out.set(record.evdev, code);
	}
	return out;
}

/**
 * One manifest feature of [[features.tap_holds]].
 * @param {object} manifest Parsed manifest.
 * @param {string} id Feature id.
 * @returns {object} The feature.
 */
function tapHoldFeature(manifest, id) {
	const feature = (manifest.features.tap_holds || []).find((entry) => entry.id === id);
	if (!feature) fail(`manifest.toml declares no tap_holds.${id}`);
	return feature;
}

/**
 * The integer bounds of one value-schema declaration.
 * @param {object} schema Parsed value_schema.json.
 * @param {string} key Dotted setting key.
 * @returns {{min: number, max: number}} Bounds.
 */
function bounds(schema, key) {
	const declaration = schema.settings ? schema.settings[key] : schema[key];
	if (!declaration || declaration.type !== 'integer')
		fail(`value_schema.json has no integer ${key}`);
	return { min: declaration.min, max: declaration.max };
}

// ============================
// ======= 3/ Projection ======
// ============================

/**
 * The catalogue keys of the `linux` column with the W3C code of each.
 * @param {object[]} keys The keys of [tap_hold.catalog].
 * @returns {{id: string, hand: string, code: string}[]} The projected catalogue.
 */
function projectCatalog(keys) {
	const evdevOf = linuxKeyCodes();
	const codeOf = codeOfEvdev();
	const catalog = [];
	for (const entry of keys) {
		if (!entry.linux) continue;
		const evdev = evdevOf.get(entry.linux);
		if (evdev === undefined) fail(`catalogue key ${entry.id}: KEY_CODES has no '${entry.linux}'`);
		const code = codeOf.get(evdev);
		if (!code) fail(`catalogue key ${entry.id}: physical_keys.json has no evdev ${evdev}`);
		catalog.push({ id: entry.id, hand: entry.hand, code });
	}
	return catalog;
}

/**
 * The modifier each modifier position is, by catalogue id (or by code for a
 * position the catalogue does not hold).
 * @param {{id: string, code: string}[]} catalog The projected catalogue.
 * @param {string[]} modifiers The hold-picker modifiers.
 * @returns {Record<string, {role: string, code: string}>} The modifier keys.
 */
function projectModifierKeys(catalog, modifiers) {
	const idOfCode = new Map(catalog.map((entry) => [entry.code, entry.id]));
	const modifierKeys = {};
	for (const [code, role] of Object.entries(MODIFIER_ROLE_OF_CODE)) {
		if (!modifiers.includes(role)) fail(`modifier role ${role} is not a hold-picker modifier`);
		modifierKeys[idOfCode.get(code) || code] = { role, code };
	}
	return modifierKeys;
}

/**
 * The shipped preset, as the bindings the web engine takes.
 * @param {Record<string, object>} keys The [tap_hold.keys.*] tables.
 * @param {Set<string>} catalogIds The projected catalogue's ids.
 * @param {number} threshold The default activation time, in ms.
 * @returns {Record<string, object>} The binding of each preset key.
 */
function projectPreset(keys, catalogIds, threshold) {
	const preset = {};
	for (const [id, key] of Object.entries(keys)) {
		if (!catalogIds.has(id)) fail(`preset key ${id} is not a catalogue key`);
		const binding = { threshold_ms: threshold };
		if (typeof key.tap_action === 'string') binding.tap = key.tap_action;
		if (typeof key.hold_modifier === 'string') binding.hold = key.hold_modifier;
		if (typeof key.hold_layer === 'string') binding.hold_layer = key.hold_layer;
		preset[id] = binding;
	}
	return preset;
}

/**
 * Builds the projection from the shared sources.
 * @returns {object} The data the web engine reads.
 */
function collect() {
	const defaults = parseToml(read(SOURCES.defaults)).tap_hold;
	const timing = parseToml(read(SOURCES.timings)).tap_hold;
	const schema = JSON.parse(read(SOURCES.valueSchema));
	const manifest = parseToml(read(SOURCES.manifest));
	const oneShot = JSON.parse(read(SOURCES.oneShot));

	const catalog = projectCatalog(defaults.catalog.keys);
	const modifiers = defaults.hold_picker.modifiers;
	const modifierKeys = projectModifierKeys(catalog, modifiers);
	const catalogIds = new Set(catalog.map((entry) => entry.id));
	for (const id of defaults.rollover.keys) {
		if (!catalogIds.has(id)) fail(`rollover key ${id} is not a catalogue key`);
	}

	const defaultThreshold = wholeMs(timing, 'default_activation_ms', 'constants.toml [tap_hold]');
	const preset = projectPreset(defaults.keys, catalogIds, defaultThreshold);

	const lone = tapHoldFeature(manifest, LEAF.LONE_MODIFIER_TAP_MAX_MS);
	const loneBounds = bounds(schema, KEY.TAP_HOLDS_LONE_MODIFIER_TAP_MAX_MS);
	const oneShotBounds = bounds(schema, KEY.TAP_HOLDS_STICKY_TIMEOUT_MS);
	if (!lone.preset_values.includes(lone.default))
		fail('the lone tap default is not a preset value');

	const results = {};
	for (const row of oneShot.results) results[row.char] = row.result;

	return {
		catalog,
		modifier_keys: modifierKeys,
		rollover_keys: defaults.rollover.keys,
		hold_picker: { modifiers, layers: defaults.hold_picker.layers },
		preset,
		timings: {
			tap_min_ms: wholeMs(timing, 'tap_min_duration_ms', 'constants.toml [tap_hold]'),
			default_activation_ms: defaultThreshold,
			max_activation_ms: wholeMs(timing, 'max_activation_ms', 'constants.toml [tap_hold]'),
			one_shot_timeout_ms: wholeMs(timing, 'one_shot_shift_timeout_ms', 'constants.toml [tap_hold]')
		},
		lone_modifier_tap_max_ms: {
			default: lone.default,
			preset_values: lone.preset_values,
			min: loneBounds.min,
			max: loneBounds.max
		},
		one_shot_timeout_bounds: oneShotBounds,
		one_shot_shift: { results, magic_key_result: oneShot.magic_key_result }
	};
}

/**
 * Renders the ES module of the projection.
 * @param {object} data What collect() returns.
 * @returns {string} The module text, LF terminated.
 */
function render(data) {
	const sources = Object.values(SOURCES)
		.map((file) => '// - ' + relative(file))
		.join('\n');
	return (
		`// ${relative(OUT)}\n\n` +
		'// ==========================================\n' +
		'// AUTO-GENERATED — do not edit manually\n' +
		'// Sources:\n' +
		sources +
		`\n// Run: node ${SCRIPT}\n` +
		'// ==========================================\n\n' +
		'// The shared tap-hold data the drivers read, projected for the browser engine.\n' +
		'/**\n' +
		' * @typedef {object} TapHoldData\n' +
		' * @property {{id: string, hand: string, code: string}[]} catalog\n' +
		' * @property {Record<string, {role: string, code: string}>} modifier_keys\n' +
		' * @property {string[]} rollover_keys\n' +
		' * @property {{modifiers: string[], layers: string[]}} hold_picker\n' +
		` * @property {Record<string, import('${ENGINE}').Binding>} preset\n` +
		' * @property {{tap_min_ms: number, default_activation_ms: number, max_activation_ms: number,\n' +
		' *   one_shot_timeout_ms: number}} timings\n' +
		' * @property {{default: number, preset_values: number[], min: number, max: number}} lone_modifier_tap_max_ms\n' +
		' * @property {{min: number, max: number}} one_shot_timeout_bounds\n' +
		' * @property {{results: Record<string, string>, magic_key_result: string}} one_shot_shift\n' +
		' */\n\n' +
		'/** @type {TapHoldData} */\n' +
		'export const TAP_HOLD_DATA = deepFreeze(' +
		JSON.stringify(data, null, '\t') +
		');\n\n' +
		'/**\n' +
		' * Freezes a JSON value and everything in it.\n' +
		' * @template T\n' +
		' * @param {T} value The value.\n' +
		' * @returns {T} The same value, frozen.\n' +
		' */\n' +
		'function deepFreeze(value) {\n' +
		"\tif (value && typeof value === 'object') {\n" +
		'\t\tfor (const item of Object.values(value)) deepFreeze(item);\n' +
		'\t\tObject.freeze(value);\n' +
		'\t}\n' +
		'\treturn value;\n' +
		'}\n'
	);
}

module.exports = { collect, render, OUT, SOURCES };

if (require.main === module) {
	const text = render(collect());
	if (process.argv.includes('--check')) {
		const current = fs.existsSync(OUT) ? read(OUT) : '';
		if (current !== text) {
			console.error(`[gen] ${relative(OUT)} is stale: run node ${SCRIPT}`);
			process.exit(1);
		}
		console.log(`[gen] ${relative(OUT)} is up to date`);
	} else {
		fs.mkdirSync(path.dirname(OUT), { recursive: true });
		fs.writeFileSync(OUT, text, 'utf8');
		console.log(`[gen] tap-hold web data → ${relative(OUT)}`);
	}
}
