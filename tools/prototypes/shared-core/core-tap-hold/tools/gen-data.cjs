// tools/prototypes/shared-core/core-tap-hold/tools/gen-data.cjs

/**
 * ==============================================================================
 * MODULE: Tap-Hold Core Data Generator
 * DESCRIPTION:
 * Writes the shared core's tap-hold data, the Rust module tap_hold_data of
 * the prototype crate core-tap-hold: the key catalogue and the number of each key, the modifier keys and their role, the typing keys of
 * the rollover, the hold picker, the shipped preset, the timings and bounds,
 * and the one-shot Shift results.
 *
 * FEATURES & RATIONALE:
 * 1. The data is the one the browser and Android engines read (collect() of
 *    gen-tap-hold-web-data.cjs), so every engine decides with the same numbers
 *    and no number is typed into the core by hand.
 * 2. A catalogue key's number is its place in the catalogue, from 1; the
 *    modifier keys the catalogue does not bind follow it. The rules of the
 *    engine name keys by these constants, so a key renamed in the catalogue
 *    fails the build of the core instead of drifting.
 *
 * USAGE:
 *     node gen-data.cjs          (write)
 *     node gen-data.cjs --check  (exit 1 when stale; the crate's cargo test runs it)
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('#paths');
const { collect } = require(repoPaths.abs('tools.build', 'site/gen-tap-hold-web-data.cjs'));

const OUT = path.join(__dirname, '..', 'src', 'keys', 'tap_hold_data.rs');
/** The roles of the hold picker, as the core's `Role` names them. */
const ROLES = Object.freeze({
	ctrl: 'Ctrl',
	shift: 'Shift',
	alt: 'Alt',
	alt_gr: 'AltGr',
	win: 'Win'
});

const relative = (file) => path.relative(repoPaths.REPO_ROOT, file).split(path.sep).join('/');
const text = (value) => JSON.stringify(value);

/**
 * The constant name of a key: its catalogue id or its code, in capitals.
 * @param {string} id
 * @returns {string}
 */
function constant(id) {
	return id
		.replace(/([a-z])([A-Z])/g, '$1_$2')
		.replace(/[^A-Za-z0-9]+/g, '_')
		.toUpperCase();
}

/**
 * Fails the generation with a reason.
 * @param {string} message
 * @returns {never}
 */
function fail(message) {
	console.error(`[gen] tap-hold core data: ${message}`);
	process.exit(1);
}

/**
 * The number of every key the data names: the catalogue, then the other
 * modifier keys.
 * @param {ReturnType<typeof collect>} data
 * @returns {{id: string, name: string, number: number}[]}
 */
function numbered(data) {
	const keys = data.catalog.map((entry, index) => ({ id: entry.id, number: index + 1 }));
	for (const id of Object.keys(data.modifier_keys)) {
		if (!keys.some((key) => key.id === id)) keys.push({ id, number: keys.length + 1 });
	}
	const names = new Set();
	return keys.map((key) => {
		const name = constant(key.id);
		if (names.has(name)) fail(`two keys are named ${name}`);
		names.add(name);
		return { ...key, name };
	});
}

/**
 * The generated file's header, naming its sources.
 * @returns {string[]}
 */
function header() {
	return [
		`// ${relative(OUT)}`,
		'',
		'// ==========================================',
		'// AUTO-GENERATED — do not edit manually',
		"// Sources: those of the browser engine's tap-hold data (its SOURCES)",
		"// Run: node gen-data.cjs, in the crate's own tools folder",
		'// ==========================================',
		'',
		'//! The shared tap-hold data, projected for the core.',
		'',
		'use super::key::{Key, Role};',
		''
	];
}

/**
 * A Rust array constant of rows.
 * @param {string} doc
 * @param {string} name
 * @param {string} type
 * @param {string[]} rows
 * @returns {string[]}
 */
function rows(doc, name, type, rows) {
	return [
		'',
		`/// ${doc}`,
		`pub const ${name}: [${type}; ${rows.length}] = [`,
		...rows.map((row) => `\t${row},`),
		'];'
	];
}

/**
 * The keys: each key's number, the catalogue and the modifier keys.
 * @param {ReturnType<typeof collect>} data
 * @param {(id: string) => string} keyName
 * @param {{name: string, number: number}[]} keys
 * @returns {string[]}
 */
function keyLines(data, keyName, keys) {
	return [
		...keys.map((key) => `pub const ${key.name}: Key = ${key.number};`),
		...rows(
			"The tap-hold catalogue, in its order, with each key's id.",
			'CATALOG',
			'(Key, &str)',
			data.catalog.map((entry) => `(${keyName(entry.id)}, ${text(entry.id)})`)
		),
		...rows(
			'The modifier keys and what each holds.',
			'MODIFIER_KEYS',
			'(Key, Role)',
			Object.entries(data.modifier_keys).map(
				([id, value]) =>
					`(${keyName(id)}, Role::${ROLES[value.role] || fail(`no role ${value.role}`)})`
			)
		),
		'',
		'/// The typing keys decided by the order of the releases.',
		`pub const ROLLOVER: [Key; ${data.rollover_keys.length}] = [${data.rollover_keys.map(keyName).join(', ')}];`
	];
}

/**
 * The hold picker, the preset, the timings and the one-shot results.
 * @param {ReturnType<typeof collect>} data
 * @param {(id: string) => string} keyName
 * @returns {string[]}
 */
function settingLines(data, keyName) {
	const timing = (name, value) => `pub const ${name}: u32 = ${value};`;
	return [
		'',
		'/// The modifiers of the hold picker, in their order.',
		`pub const HOLD_MODIFIERS: [Role; ${data.hold_picker.modifiers.length}] = [${data.hold_picker.modifiers
			.map((role) => `Role::${ROLES[role]}`)
			.join(', ')}];`,
		'',
		'/// The layers a hold may hold: a layer is its index here.',
		`pub const LAYERS: [&str; ${data.hold_picker.layers.length}] = [${data.hold_picker.layers.map(text).join(', ')}];`,
		...rows(
			'The shipped preset: key, tap, hold, hold layer and threshold ("" for none).',
			'PRESET',
			'(Key, &str, &str, &str, u32)',
			Object.entries(data.preset).map(
				([id, binding]) =>
					`(${keyName(id)}, ${text(binding.tap || '')}, ${text(binding.hold || '')}, ${text(
						binding.hold_layer || ''
					)}, ${binding.threshold_ms})`
			)
		),
		'',
		timing('TAP_MIN_MS', data.timings.tap_min_ms),
		timing('DEFAULT_ACTIVATION_MS', data.timings.default_activation_ms),
		timing('MAX_ACTIVATION_MS', data.timings.max_activation_ms),
		timing('ONE_SHOT_TIMEOUT_MS', data.timings.one_shot_timeout_ms),
		timing('ONE_SHOT_TIMEOUT_MIN_MS', data.one_shot_timeout_bounds.min),
		timing('ONE_SHOT_TIMEOUT_MAX_MS', data.one_shot_timeout_bounds.max),
		timing('LONE_TAP_MS', data.lone_modifier_tap_max_ms.default),
		timing('LONE_TAP_MIN_MS', data.lone_modifier_tap_max_ms.min),
		timing('LONE_TAP_MAX_MS', data.lone_modifier_tap_max_ms.max),
		...rows(
			'What the one-shot Shift types for a character instead of its capital.',
			'ONE_SHOT_RESULTS',
			'(&str, &str)',
			Object.entries(data.one_shot_shift.results).map(
				([char, result]) => `(${text(char)}, ${text(result)})`
			)
		),
		'',
		'/// What the one-shot Shift types for the magic key.',
		`pub const MAGIC_KEY_RESULT: &str = ${text(data.one_shot_shift.magic_key_result)};`,
		''
	];
}

/**
 * Renders the Rust module.
 * @param {ReturnType<typeof collect>} data
 * @returns {string}
 */
function render(data) {
	const keys = numbered(data);
	const nameOf = new Map(keys.map((key) => [key.id, key.name]));
	const keyName = (id) => nameOf.get(id) || fail(`${id} is no key of the data`);
	for (const role of data.hold_picker.modifiers) {
		if (!ROLES[role]) fail(`the hold picker's ${role} has no role in the core`);
	}
	return [...header(), ...keyLines(data, keyName, keys), ...settingLines(data, keyName)].join('\n');
}

module.exports = { render, OUT };

if (require.main === module) {
	const output = render(collect());
	if (process.argv.includes('--check')) {
		const current = fs.existsSync(OUT) ? fs.readFileSync(OUT, 'utf8') : '';
		if (current !== output) {
			console.error(
				`[gen] ${relative(OUT)} is stale: run node gen-data.cjs in the crate's own tools folder`
			);
			process.exit(1);
		}
		console.log(`[gen] ${relative(OUT)} is up to date`);
	} else {
		fs.mkdirSync(path.dirname(OUT), { recursive: true });
		fs.writeFileSync(OUT, output, 'utf8');
		console.log(`[gen] tap-hold core data → ${relative(OUT)}`);
	}
}
