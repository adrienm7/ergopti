// apps/ergoptia/src/android/tools/make-data.cjs

/**
 * ==============================================================================
 * MODULE: Android Shared Data
 *
 * DESCRIPTION:
 * Writes the data the phone keyboards share, kept as JSON in the packages, as the
 * constants of one Java class. Nothing is parsed on the phone and a name that is
 * gone stops the build.
 *
 * FEATURES & RATIONALE:
 * 1. Each file is a nested class, named after it: shapes.json gives Shared.Shapes.
 * 2. A list of objects becomes one array for each of their fields: a list « last »
 *    of { id, name } gives LAST_ID and LAST_NAME, in the same order.
 * 3. A text of « # » and six hexadecimal digits is a color, so it becomes an opaque ARGB number.
 * 4. The limits of the hotstring engine come from the constants every system reads.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { parse } = require('smol-toml');
const repoPaths = require('#paths');

const COLOR = /^#[0-9a-f]{6}$/;
/** A color someone cut or wrote another way: it would pass for a text. */
const NEARLY = /^#[0-9a-f]{3,}$/i;

const readJson = (file) => JSON.parse(fs.readFileSync(file, 'utf8'));

/** A field name as a Java constant: spareRows gives SPARE_ROWS. */
const constant = (name) => name.replace(/([a-z0-9])([A-Z])/g, '$1_$2').toUpperCase();

/** A file name as a Java class: hotstring_families gives HotstringFamilies. */
const className = (name) => name.replace(/(?:^|_)([a-z])/g, (_, letter) => letter.toUpperCase());

/** The Java type that holds every one of these values. */
function typeOf(values, where) {
	const all = values.flat(Infinity);
	const wrong = all.find((v) => NEARLY.test(v) && !COLOR.test(v));
	if (wrong) throw new Error(`${where}: ${wrong} is no color of six hexadecimal digits`);
	if (all.every((v) => typeof v === 'boolean')) return 'boolean';
	if (all.every((v) => typeof v === 'string'))
		return all.length > 0 && all.every((v) => COLOR.test(v)) ? 'int' : 'String';
	if (all.every((v) => typeof v === 'number')) return all.every(Number.isInteger) ? 'int' : 'float';
	throw new Error(`${where}: values of several kinds`);
}

/** One value as Java writes it. */
function literal(value, type) {
	if (Array.isArray(value)) return `{ ${value.map((v) => literal(v, type)).join(', ')} }`;
	if (typeof value === 'string')
		return type === 'int' ? `0xff${value.slice(1)}` : JSON.stringify(value);
	return type === 'float' ? `${value}f` : String(value);
}

/** How many arrays stand around a value. */
const depth = (value) => (Array.isArray(value) ? 1 + Math.max(0, ...value.map(depth)) : 0);

/** The constants of one field. */
function fields(name, value, where) {
	const isObject = (v) => v !== null && typeof v === 'object' && !Array.isArray(v);
	if (isObject(value))
		return Object.entries(value).flatMap(([key, v]) =>
			fields(`${name}_${constant(key)}`, v, where)
		);
	if (Array.isArray(value) && value.length > 0 && value.every(isObject)) {
		const keys = Object.keys(value[0]);
		for (const item of value)
			if (Object.keys(item).join() !== keys.join())
				throw new Error(`${where}: every item of ${name} needs ${keys.join(', ')}`);
		return keys.flatMap((key) =>
			fields(
				`${name}_${constant(key)}`,
				value.map((item) => item[key]),
				where
			)
		);
	}
	const type = typeOf([value], `${where}: ${name}`);
	const text = literal(value, type);
	return [`\t\tstatic final ${type}${'[]'.repeat(depth(value))} ${name} = ${text};`];
}

/**
 * The class that holds some data files.
 * @param {string[]} files The JSON files; a field that starts with « _ » or « $ » is a comment.
 * @param {Record<string, object>} more Other data, by the name of its class.
 * @returns {string} The Java source.
 */
function javaClass(files, more = {}) {
	const all = [
		...files.map((file) => [className(path.basename(file, '.json')), readJson(file)]),
		...Object.entries(more)
	];
	// Constants only: a private constructor says that nobody makes one.
	const classes = all.map(([name, data]) => {
		const lines = Object.entries(data)
			.filter(([key]) => !/^[_$]/.test(key))
			.flatMap(([key, value]) => fields(constant(key), value, name));
		return `\tstatic final class ${name} {\n${lines.join('\n')}\n\t\tprivate ${name}() {}\n\t}`;
	});
	return `package keyboard;\n\n/** Written by make-data.cjs from the shared packages: edit the JSON files. */\nfinal class Shared {\n${classes.join('\n')}\n\tprivate Shared() {}\n}\n`;
}

/** The JSON files of the packages. */
const touch = (...file) =>
	repoPaths.abs('packages', 'features', 'touch-keyboard', 'catalog', 'common', ...file);
/** The signs that wrap a selection, which the computers own. */
const WRAPS = repoPaths.abs('ergoptia.shared', 'keyboard/data/wrap_symbols/wrap_symbols.json');
/** The constants every system reads. */
const CONSTANTS = repoPaths.abs('ergoptia.shared', 'core/timing/data/constants.toml');
const CLIPBOARD = repoPaths.abs('clipboard.package', 'catalog', 'common', 'clipboard.json');

/** The pairs of the computers in their order, each with the short name of its group, and which groups wrap at first. */
function wrapSymbols() {
	const name = (group) => group.i18n.replace(/^menu\.shortcuts\.wrap_group_/, '');
	const { groups } = readJson(WRAPS);
	return {
		groups: groups.map((group) => ({ id: name(group), usual: group.default_enabled })),
		pairs: groups.flatMap((group) =>
			group.pairs.map(({ left, right }) => ({ left, right, group: name(group) }))
		)
	};
}

/** The pages of settings, each choice with its list in place of the name of the list. */
function settingsPages() {
	const lists = {
		choices: readJson(touch('settings', 'choices.json')),
		look: readJson(touch('look.json')),
		clipboard: readJson(CLIPBOARD)
	};
	const { pages } = readJson(touch('settings', 'pages.json'));
	for (const row of rowsOf(pages)) {
		if (!row.choices) continue;
		const [file, name] = row.choices.split('.');
		if (!lists[file]?.[name]) throw new Error(`settings: no list ${row.choices}`);
		// The days of the history are counts, stored as they are.
		row.choices = lists[file][name].map((item) => ({ id: item.id ?? item.count, name: item.name }));
	}
	return pages;
}
const rowsOf = (pages) =>
	Object.values(pages).flatMap((sections) => sections.flatMap(({ rows }) => rows));

/**
 * What each setting may hold, for the judge of the stored values. A name that ends with « * » is one setting for each
 * mode of the keyboard.
 */
function settingsTable(pages) {
	const rows = rowsOf(pages).map((row) => ({ ...row, id: row.perMode ? `${row.id}*` : row.id }));
	const of = (type) => rows.filter((row) => row.type === type);
	const listed = (kind) =>
		of('choice')
			.filter((row) => typeof row.default === kind)
			.map(({ id, choices }) => ({ id, values: choices.map((choice) => choice.id) }));
	return {
		switches: of('switch').map(({ id }) => id),
		sliders: of('slider').map(({ id, min, max }) => ({ id, least: min, most: max })),
		choices: listed('string'),
		counts: listed('number')
	};
}

/**
 * The default of each setting, the one source of the value Java passes when it reads a setting
 * (`prefs.getBoolean("caps", Shared.Defaults.CAPS)`): test-phone-setting-defaults.cjs
 * refuses a default typed again in Java.
 */
function defaultsTable(pages) {
	const defaults = {};
	for (const row of rowsOf(pages).filter((item) => 'default' in item)) {
		if (row.id in defaults && defaults[row.id] !== row.default)
			throw new Error(
				`settings: ${row.id} has the defaults ${defaults[row.id]} and ${row.default}`
			);
		defaults[row.id] = row.default;
	}
	const names = new Map();
	for (const id of Object.keys(defaults)) {
		const name = constant(id);
		if (names.has(name))
			throw new Error(`settings: ${id} and ${names.get(name)} are both Shared.Defaults.${name}`);
		names.set(name, id);
	}
	return defaults;
}

/** What bounds the hotstring engine on every system; a limit that is gone stops the build. */
function hotstringLimits() {
	const signs = parse(fs.readFileSync(CONSTANTS, 'utf8')).hotstrings?.shifted_signs_per_trigger;
	if (!Number.isSafeInteger(signs) || signs < 1)
		throw new Error('constants.toml: [hotstrings] shifted_signs_per_trigger is no positive count');
	return { shiftedSignsPerTrigger: signs };
}

/** The class the application compiles: every shared file, and the table of its settings. */
function sharedClass() {
	const files = [
		'shapes',
		'arrangements',
		'look',
		'themes',
		'hotstrings',
		'typing',
		'practice',
		'morse',
		'braille',
		'chords',
		'loops',
		'dates',
		'caps_word',
		'emoji',
		'mail',
		'gestures',
		'dictation'
	].map((name) => touch(`${name}.json`));
	return javaClass([...files, touch('settings', 'choices.json'), CLIPBOARD], {
		Settings: settingsTable(settingsPages()),
		WrapSymbols: wrapSymbols(),
		HotstringLimits: hotstringLimits(),
		Defaults: defaultsTable(settingsPages())
	});
}

module.exports = Object.freeze({ settingsPages, sharedClass });
