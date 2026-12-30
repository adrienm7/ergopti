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
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { parse } = require('smol-toml');
const repoPaths = require('#paths');
const Catalog = require(repoPaths.abs('tools.lib', 'language-file-catalog.cjs'));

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
/** The steps and the limits of the workflows, and how long one may wait: both are those of the computers. */
const STEPS = repoPaths.abs('workflows', 'catalog', 'common', 'steps.json');
const TIMING = repoPaths.abs('ergoptia.shared', 'core/timing/data/constants.toml');
const HOTSTRINGS = repoPaths.abs('hotstrings', '_generated/web/catalogue/index.json');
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

/** What the phone keeps of the model of a workflow. */
function workflowModel() {
	const { schema_version, limits } = readJson(STEPS);
	const { workflows } = parse(fs.readFileSync(TIMING, 'utf8'));
	return {
		schema_version,
		workflows_max: limits.workflows_max,
		steps_max: limits.steps_max,
		name_bytes: limits.name_bytes,
		wait_max_ms: workflows.wait_max_ms
	};
}

/**
 * The pages without the rows of other systems, nor those that this keyboard draws by code (Reglages.java); a page of such
 * rows alone is gone.
 */
function drawnPages(pages) {
	const isDrawn = ({ byCode, platforms }) =>
		!byCode?.includes('android') && (!platforms || platforms.includes('android'));
	return Object.fromEntries(
		Object.entries(pages)
			.map(([name, sections]) => [
				name,
				sections
					.map((section) => ({ ...section, rows: section.rows.filter(isDrawn) }))
					.filter(({ rows }) => rows.length > 0)
			])
			.filter(([, sections]) => sections.length > 0)
	);
}

/** The pages of settings, each choice with its list in place of the name of the list. */
function settingsPages() {
	const lists = {
		choices: readJson(touch('settings', 'choices.json')),
		look: readJson(touch('look.json')),
		clipboard: readJson(CLIPBOARD)
	};
	const pages = drawnPages(readJson(touch('settings', 'pages.json')).pages);
	for (const row of rowsOf(pages)) {
		if (!row.choices) continue;
		const [file, name] = row.choices.split('.');
		if (!lists[file]?.[name]) throw new Error(`settings: no list ${row.choices}`);
		// The days of the history are counts, stored as they are.
		row.choices = lists[file][name].map((item) => ({ id: item.id ?? item.count, name: item.name }));
	}
	return pages;
}

/** The times of the statistics, by the name they have on the computers. */
const TIMINGS = Object.freeze({
	pause: 'think_pause_ms',
	window: 'wpm_window_ms',
	least: 'wpm_min_duration_ms',
	idle: 'wpm_idle_reset_ms'
});

/** What both phones are tuned by, with what the computers own: the word a speed counts, the signs a hotstring shifts. */
function tuning() {
	const { hotstrings, keystats } = parse(fs.readFileSync(TIMING, 'utf8'));
	const data = readJson(touch('tuning.json'));
	return {
		...data,
		hotstrings: { ...data.hotstrings, maxShiftedSigns: hotstrings.shifted_signs_per_trigger },
		stats: { ...data.stats, wordLength: keystats.wpm_chars_per_word }
	};
}

/** The page of the typing statistics, with the times the computers count by. */
function statistics() {
	const { periods, figures } = readJson(touch('statistics.json'));
	const { keystats } = parse(fs.readFileSync(TIMING, 'utf8'));
	const timings = Object.fromEntries(
		Object.entries(TIMINGS).map(([name, id]) => {
			if (!(keystats?.[id] > 0)) throw new Error(`constants.toml: no [keystats] ${id}`);
			return [name, keystats[id]];
		})
	);
	return { periods, figures, timings };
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
 * What the keyboard knows of the files of the languages: the rules both phones share, where the files are, and the key
 * that signs their list, which is that of the updates of the computers.
 * @param {string} [key] Another key, for a build that nobody installs.
 */
function languageFiles(key) {
	const { kinds, usual_layouts: _usual, ...policy } = Catalog.buildPolicy();
	const signing = readJson(
		repoPaths.abs('updater.package', 'catalog', 'common', 'asset_signing.json')
	);
	return {
		...policy,
		kinds: Object.entries(kinds).map(([id, { parts: _parts, ...kind }]) => ({ id, ...kind })),
		// Where each part of a file is, by the name of its kind and its own.
		part: Object.fromEntries(
			Object.entries(kinds).map(([id, { parts }]) => [
				id.replace('-', '_'),
				Object.fromEntries(parts.map((name, place) => [name, place]))
			])
		),
		address: Catalog.addressOf(policy),
		releases: repoPaths.manifest.release_download,
		signature_bytes: signing.signature_bytes,
		key: key ?? signing.public_key_spki_base64
	};
}

/** The language of each family of hotstrings that comes with one; the others are in the application. */
function hotstringLanguages() {
	const { families } = readJson(HOTSTRINGS);
	const own = families.filter(({ language }) => language);
	return { family: own.map(({ id }) => id), language: own.map(({ language }) => language) };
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

/**
 * The class the application compiles: every shared file, and the table of its settings.
 * @param {string} [key] The key of the files of the languages, when it is not the published one.
 */
function sharedClass(key) {
	const files = [
		'shapes',
		'arrangements',
		'look',
		'themes',
		'hotstrings',
		'typing',
		'practice',
		'morse',
		'chords',
		'loops',
		'dates',
		'caps_word',
		'emoji',
		'mail',
		'gestures',
		'dictation',
		'fresh_words'
	].map((name) => touch(`${name}.json`));
	return javaClass(
		[...files, touch('settings', 'choices.json'), touch('settings', 'profiles.json'), CLIPBOARD],
		{
			LanguageFiles: languageFiles(key),
			HotstringLanguages: hotstringLanguages(),
			Settings: settingsTable(settingsPages()),
			Statistics: statistics(),
			Workflows: workflowModel(),
			WrapSymbols: wrapSymbols(),
			Defaults: defaultsTable(settingsPages()),
			Tuning: tuning(),
			Texts: readJson(touch('texts.json'))
		}
	);
}

module.exports = Object.freeze({
	...{ hotstringLanguages, languageFiles, settingsPages, sharedClass, statistics, tuning }
});
