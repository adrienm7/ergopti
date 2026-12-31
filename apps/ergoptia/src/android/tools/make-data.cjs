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
const phonePages = require(repoPaths.abs('tools.lib', 'menu/phone-pages.cjs'));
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
/** The name of this system in the settings of the phones. */
const SYSTEM = 'android';
/** The version of config.toml, and how one becomes the next. */
const MIGRATIONS = repoPaths.abs('ergoptia.shared', 'settings/data/config_schema/migrations.toml');
/** What ends the name of a setting of the narrow keyboard, when each mode has its own (Mode.java). */
const NARROW = 'Fold';
/** The settings the menu itself shows, which are no page. */
const HOME = 'home';
const DICTIONARY = repoPaths.abs('dictionary.package', 'catalog/common/constants.toml');
/** The rules of the file of words, which own how it begins and the most times a line may count. */
const FILE_RULES = repoPaths.abs('dictionary.package', 'src', 'common/engine/learned_share.lua');
const FRENCH = repoPaths.abs('i18n.package', 'locales/fr.json');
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

/** The settings of the phones as this one draws them, the rows it lacks at their place. */
const forThisSystem = () => phonePages.read(repoPaths, SYSTEM);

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
	const { stored, pages: written } = forThisSystem();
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
	const { hotstrings, keystats } = parse(fs.readFileSync(TIMING, 'utf8'));
	const data = readJson(touch('tuning.json'));
	return {
		...data,
		learned: learnedWords(),
		hotstrings: { ...data.hotstrings, maxShiftedSigns: hotstrings.shifted_signs_per_trigger },
		stats: { ...data.stats, wordLength: keystats.wpm_chars_per_word },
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

/** The names of the settings in config.toml, and the version the computers stamp on theirs. */
function configNames({ declared }) {
	// Why a setting starts apart from the computers is for who reads the file, not for the phone.
	const {
		own,
		differs: _differs,
		named: _named,
		...names
	} = readJson(touch('settings', 'config.json'));
	const { registry } = parse(fs.readFileSync(MIGRATIONS, 'utf8'));
	// A setting that follows another one until it is chosen says something even with the value it has by itself.
	const isUsual = ({ id, follows }) => !follows && !own.includes(id);
	const usual = new Map();
	for (const row of [...declared.filter(isUsual), ...families()])
		usual.set(row.perMode ? `${row.id}${NARROW}` : row.id, row.default);
	const listed = (kind) =>
		[...usual]
			.filter(([, value]) => typeof value === kind)
			.map(([id, value]) => ({ id, usual: value }));
	return {
		...names,
		version: registry.current_version,
		flags: listed('boolean'),
		numbers: listed('number'),
		texts: listed('string')
	};
}

/** The families of hotstrings, each on or off until the user chooses. */
const families = () =>
	readJson(touch('hotstrings.json')).families.map(({ id, on }) => ({
		id: `family_${id}`,
		default: on
	}));

/** The same names as lists, for iOS: a place in one is the same place in the other. */
function configFile() {
	const { table, stamp, version, deepest, backup, desktop, groups, apart, apartBegins, own } = {
		...readJson(touch('settings', 'config.json')),
		version: parse(fs.readFileSync(MIGRATIONS, 'utf8')).registry.current_version
	};
	return {
		file: { table, stamp, version, deepest },
		backup,
		desktop: { ids: desktop.map(({ id }) => id), paths: desktop.map(({ path }) => path) },
		groups: {
			begins: groups.map(({ begins }) => begins),
			tables: groups.map(({ table: at }) => at)
		},
		apart: { names: apart, begins: apartBegins },
		own: { names: own }
	};
}

/** The pages of the settings in the order of the menu, each with the part it belongs to. */
function menuTable() {
	const { menu, pages, buttons } = forThisSystem();
	const listed = menu.flatMap(({ pages: inside, ...first }) =>
		[first, ...inside].map(({ id, title, help, words, reason }) => {
			if (reason) throw new Error(`settings: this keyboard draws every page, and ${id} is grayed`);
			return {
				id,
				title,
				help,
				words,
				part: first.id
			};
		})
	);
	const lost = Object.keys(pages).filter(
		(id) => id !== HOME && !listed.some((page) => page.id === id)
	);
	if (lost.length > 0) throw new Error(`settings: no way to ${lost.join(', ')} in the menu`);
	const nowhere = buttons.filter((id) => !listed.some((page) => page.id === id));
	if (nowhere.length > 0)
		throw new Error(`settings: a button leads to no page: ${nowhere.join(', ')}`);
	return { pages: listed, buttons };
}

/** Where the keyboard may be, and which settings may have a value of their own there. */
function situations() {
	const { lacks, ...table } = forThisSystem().situations;
	if (lacks.length > 0)
		throw new Error(`settings: Android has every situation, and lacks ${lacks}`);
	return table;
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
		'dictation'
	].map((name) => touch(`${name}.json`));
	return javaClass(
		[...files, touch('settings', 'choices.json'), touch('settings', 'profiles.json'), CLIPBOARD],
		{
			Settings: settingsTable(settingsPages().pages),
			Statistics: statistics(),
			Workflows: workflows(),
			Sequences: sequences(),
			WrapSymbols: wrapSymbols(),
			Defaults: defaultsTable(settingsPages().declared),
			Config: configNames(settingsPages()),
			Menu: menuTable(),
			Situations: situations(),
			Tuning: tuning(),
			Texts: texts()
		}
	);
}

module.exports = Object.freeze({
	configFile,
	settingsPages,
	sharedClass,
	statistics,
	texts,
	tuning
});
