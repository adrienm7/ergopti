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
const { sequences } = require('./sequence-texts.cjs');
const { texts: workflows } = require('./workflow-texts.cjs');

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
/** What the space before a sign of French follows, which the computers own. */
const TYPOGRAPHY = repoPaths.abs('ergoptia.shared', 'hotstrings/data/typography.json');
/** How long the keyboard waits where the computers wait too. */
const TIMING = repoPaths.abs('ergoptia.shared', 'core/timing/data/constants.toml');
/** How the readouts of the live speed look on the computers. */
const READOUT = repoPaths.abs('ergoptia.shared', 'metrics/data/wpm_widget/constants.toml');
const DICTIONARY = repoPaths.abs('dictionary.package', 'catalog/common/constants.toml');
/** The rules of the file of words, which own how it begins and the most times a line may count. */
const FILE_RULES = repoPaths.abs('dictionary.package', 'src', 'common/engine/learned_share.lua');
const FRENCH = repoPaths.abs('i18n.package', 'locales/fr.json');
/** Which finger types each key, which the analyzer owns. */
const FINGERS = repoPaths.abs('analyzer', 'catalog/common/analysis_model.json');
const CLIPBOARD = repoPaths.abs('clipboard.package', 'catalog', 'common', 'clipboard.json');
/** What a file of learned words changed, or why nothing did: the sentences of every system. */
const IMPORT_TEXT = 'learned_words.import';
const camel = (id) => id.replace(/_([a-z])/g, (_, letter) => letter.toUpperCase());
/** A constant the rules of the file of words own. */
function fileRule(name) {
	const found = new RegExp(`^local ${name} = (.+)$`, 'm').exec(fs.readFileSync(FILE_RULES, 'utf8'));
	if (!found) throw new Error(`${FILE_RULES}: no ${name}`);
	return JSON.parse(found[1]);
}

/** The numbers of the learned words every system shares, and what a file of them is. */
function learnedWords() {
	const { learned } = parse(fs.readFileSync(DICTIONARY, 'utf8'));
	const numbers = Object.entries(learned).filter(([, value]) => typeof value === 'number');
	return {
		...Object.fromEntries(numbers.map(([id, value]) => [camel(id), value])),
		exportFile: learned.export_file,
		fileHeader: fileRule('HEADER'),
		fileVersion: fileRule('VERSION'),
		mostTimes: fileRule('MOST_TIMES')
	};
}

/** The sentences about a file of learned words, each by its short name. */
const importTexts = () =>
	Object.fromEntries(
		Object.entries(readJson(FRENCH))
			.filter(([id]) => id.startsWith(IMPORT_TEXT) && id !== IMPORT_TEXT)
			.map(([id, text]) => [camel(id.slice(IMPORT_TEXT.lastIndexOf('.') + 1)), text])
	);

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

/** The pages without the rows that this keyboard draws by code (Reglages.java); a page of such rows alone is gone. */
function drawnPages(pages) {
	const isDrawn = ({ byCode }) => !byCode?.includes('android');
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

/**
 * The pages of settings, each choice with its list in place of the name of the list, and every setting that has a
 * default: those of the pages, the ones this keyboard draws by code included, and those stored without a row.
 * @returns {{pages: object, declared: object[]}}
 */
function settingsPages() {
	const lists = {
		choices: readJson(touch('settings', 'choices.json')),
		look: readJson(touch('look.json')),
		clipboard: readJson(CLIPBOARD)
	};
	const { pages: written, stored } = readJson(touch('settings', 'pages.json'));
	const pages = drawnPages(written);
	for (const row of rowsOf(pages)) {
		if (!row.choices) continue;
		const [file, name] = row.choices.split('.');
		if (!lists[file]?.[name]) throw new Error(`settings: no list ${row.choices}`);
		// The days of the history are counts, stored as they are.
		row.choices = lists[file][name].map((item) => ({ id: item.id ?? item.count, name: item.name }));
	}
	return { pages, declared: [...rowsOf(written), ...stored].filter((row) => 'default' in row) };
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
	const { hotstrings, keystats, ui } = parse(fs.readFileSync(TIMING, 'utf8'));
	const { compact, graph, colors } = parse(fs.readFileSync(READOUT, 'utf8'));
	const data = readJson(touch('tuning.json'));
	return {
		...data,
		learned: learnedWords(),
		hotstrings: { ...data.hotstrings, maxShiftedSigns: hotstrings.shifted_signs_per_trigger },
		stats: { ...data.stats, wordLength: keystats.wpm_chars_per_word },
		live: {
			...data.live,
			idle: ui.wpm_widget_idle_hide_ms,
			samples: graph.history_samples,
			top: graph.scale_max,
			line: graph.height / graph.line_width,
			width: compact.width,
			height: compact.height,
			radius: compact.corner_radius,
			number: compact.number_font_size,
			color: colors.bg_manual,
			ink: colors.text_active
		},
		typography: { ...data.typography, ...signSpaces() }
	};
}

/** What the space before a sign of French follows, as the computers read it (typography.json). */
function signSpaces() {
	const { languages, code, ...data } = readJson(TYPOGRAPHY);
	const french = languages.fr;
	return {
		quotes: french.quote_open + french.quote_close,
		quoteSpace: french.quote_space,
		signSpaces: Object.entries(french.sign_spaces).map(([sign, space]) => sign + space),
		afterSign: Object.entries(data.after_sign).map(([sign, next]) => sign + next),
		noBreak: data.no_break,
		beforeSpacedSign: data.before_spaced_sign,
		beforeGluedSign: data.before_glued_sign,
		wordChars: code.word_chars,
		lineMarkers: code.line_markers,
		urlSchemes: code.url_schemes
	};
}

/** The texts of the phones, with those that the page of the learned words shows on every system. */
function texts() {
	return {
		...readJson(touch('texts.json')),
		learned: importTexts()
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

/** The notifications, each with the hour and the days its settings have until the user chooses. */
function notices() {
	const { rules, kinds } = readJson(touch('notices.json'));
	const usual = new Map(settingsPages().declared.map((row) => [row.id, row.default]));
	const defaultOf = (id) => {
		if (!usual.has(id)) throw new Error(`pages.json: no row is called ${id}, of a notification`);
		return usual.get(id);
	};
	return {
		rules,
		kinds: kinds.map((kind) => ({
			...kind,
			on: defaultOf(kind.id),
			hour: defaultOf(`${kind.id}Hour`),
			days: defaultOf(`${kind.id}Days`)
		}))
	};
}

/** The widgets of the home screen that this system has; the reasons of the others stay in their file. */
function widgets() {
	const { widgets: all, absent, ...rest } = readJson(touch('widgets.json'));
	const here = ({ platforms }) => platforms.includes('android');
	const shown = (list) => list.filter(here).map(({ platforms, ...item }) => item);
	return { ...rest, widgets: shown(all), tips: shown(rest.tips) };
}

/** The finger of each key, for the usual typing with ten of them. */
const fingers = () => ({
	keys: Object.entries(readJson(FINGERS).fingerings.standard).map(([code, finger]) => ({
		code,
		finger
	}))
});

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
function defaultsTable(declared) {
	const defaults = {};
	for (const row of declared) {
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
		'chords',
		'loops',
		'dates',
		'caps_word',
		'emoji',
		'mail',
		'gestures',
		'strikes',
		'drawn',
		'dictation',
		'phrases'
	].map((name) => touch(`${name}.json`));
	return javaClass(
		[...files, touch('settings', 'choices.json'), touch('settings', 'profiles.json'), CLIPBOARD],
		{
			Settings: settingsTable(settingsPages().pages),
			Statistics: statistics(),
			Notices: notices(),
			Workflows: workflows(),
			Sequences: sequences(),
			WrapSymbols: wrapSymbols(),
			Defaults: defaultsTable(settingsPages().declared),
			Tuning: tuning(),
			Texts: texts(),
			Widgets: widgets(),
			Fingers: fingers()
		}
	);
}

module.exports = Object.freeze({ settingsPages, sharedClass, notices, statistics, texts, tuning });
