// tools/lib/features/user-features.cjs

/**
 * ==============================================================================
 * MODULE: User Features
 * DESCRIPTION:
 * What the app does for the people who use it, on every system, from the one
 * user-features.json beside each module. A feature names what it covers in the
 * data the app itself runs on (settings, actions, hotstring families, phone
 * settings); its systems, its defaults and the names of its settings are read
 * there, and only what no data says is written in the file.
 *
 * FEATURES & RATIONALE:
 * 1. One list: the site, the README files, the user documentation and the texts
 *    of the stores all take loadUserFeatures().
 * 2. A state is derived: a system has a feature when it has its switch or one of
 *    its settings or actions. A declared state never hides a derived one:
 *    user-features-check.cjs refuses the contradiction.
 * 3. A text quotes a count as {n:name}, in letters up to twelve, the languages of a
 *    list as {l:name} and a product as {@app}: none is typed.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../repo-paths.cjs');
const { fillText } = require('../product/products.cjs');
const stages = require('../platform-stages.cjs');
const { APP_DIR } = require('./user-feature-outputs.cjs');
const { internetFact, phoneNetwork } = require('./phone-network.cjs');
const { DRIVERS, PHONES, SLOT, SYSTEMS, readSources } = require('./user-feature-sources.cjs');

/** The file of a module's features, beside its module.json. */
const FEATURES_FILE = 'user-features.json';
const MANIFEST = path.posix.dirname(stages.SOURCE_REL);
const REGISTRY_REL = path.posix.join(MANIFEST, 'user-features.json');
const SCHEMA_REL = path.posix.join(MANIFEST, 'user-features.schema.json');
/** The kinds of gap (platform_parity.toml) that say « not written yet ». */
const NOT_YET = 'not_yet';
/** The kinds of gap the system itself imposes. */
const IMPOSED = new Set(['os_api', 'os_concept']);
const OFF_WORDS = new Set(['', 'none', 'off', 'never']);
const LETTERS = Object.freeze({
	en: 'zero one two three four five six seven eight nine ten eleven twelve'.split(' '),
	fr: 'zéro un deux trois quatre cinq six sept huit neuf dix onze douze'.split(' ')
});
const NUMBER = /\{([nN]):(\w+)\}/g;
const LIST = /\{l:(\w+)\}/g;

const readRepoJson = (rel) =>
	JSON.parse(fs.readFileSync(path.join(repoPaths.REPO_ROOT, rel), 'utf8'));

/**
 * The files as they are written, nothing derived.
 * @param {object[]} modules The module registry.
 * @returns {{dir: string, file: string, data: object}[]} One per module that has features.
 */
function readFeatureFiles(modules) {
	const dirs = modules.map(({ dir }) => dir);
	// What the application gives of its own comes after its features, on every page.
	return [...dirs.filter((dir) => dir !== APP_DIR), ...dirs.filter((dir) => dir === APP_DIR)]
		.map((dir) => ({ dir, file: path.posix.join(dir, FEATURES_FILE) }))
		.filter(({ file }) => fs.existsSync(path.join(repoPaths.REPO_ROOT, file)))
		.map((entry) => ({ ...entry, data: readRepoJson(entry.file) }));
}

// ===========================
// ======= 1/ Words =======
// ===========================

/**
 * A text with its numbers and its product names.
 * @param {string} text The text as written.
 * @param {string} language Its language.
 * @param {Record<string, string[]>} lists What a text may count or name, by name.
 * @returns {string} The text to show.
 * @throws {Error} On a list nobody keeps.
 */
function fillWords(text, language, lists) {
	const listOf = (name) => {
		if (!Object.hasOwn(lists, name)) throw new Error(`user features: no list « ${name} »`);
		return lists[name];
	};
	const counted = text.replace(NUMBER, (whole, form, name) => {
		const word = inLetters(listOf(name).length, language);
		return form === 'N' ? word[0].toUpperCase() + word.slice(1) : word;
	});
	return fillText(counted.replace(LIST, (whole, name) => languageNames(listOf(name), language)));
}

/** A small number in letters. */
const inLetters = (count, language) => LETTERS[language][count] ?? String(count);

/** The names of some languages, as a sentence lists them. */
function languageNames(codes, language) {
	const names = new Intl.DisplayNames(language, { type: 'language' });
	return new Intl.ListFormat(language).format(codes.map((code) => names.of(code)));
}

/** A label of the menu without the pictures, the value and the dots around its words. */
function plainLabel(label) {
	return label
		.replace(/\s*\(?(?:%s|%d|\{\d\})\)?/g, '')
		.replace(/^[^\p{L}\p{N}«“"]+/u, '')
		.replace(/[\s:…]+$/u, '')
		.replaceAll("'", '’');
}

/** The name of a setting of the computers in every language, null where nobody wrote it. */
function settingName(setting, given, { locales, lists }) {
	const key = typeof given === 'string' ? given : setting.description_key;
	return Object.fromEntries(
		Object.entries(locales).map(([language, texts]) => {
			if (given && typeof given === 'object')
				return [language, fillWords(given[language], language, lists)];
			return [language, texts[key] === undefined ? null : plainLabel(texts[key])];
		})
	);
}

// ===========================
// ======= 2/ States =======
// ===========================

/** Whether a path matches one of the patterns with a *. */
function matches(patterns, name) {
	return patterns.some((pattern) => {
		const [start, end] = pattern.split('*');
		return name.length > start.length + end.length && name.startsWith(start) && name.endsWith(end);
	});
}

/** The rows of the computers' settings that say whether a system has the feature. */
function decidingRows({ covers = {}, switch: switches }, { settings }) {
	const own = (switches ?? []).filter((name) => settings.has(name));
	if (own.length > 0) return own.map((name) => settings.get(name));
	const repeats = covers.repeats ?? [];
	return [
		...(covers.settings ?? [])
			.filter((name) => settings.has(name))
			.map((name) => settings.get(name)),
		...[...settings.values()].filter((setting) => matches(repeats, setting.path))
	];
}

/** Why a computer lacks every one of these settings. */
function computerReason(rows, { kinds, locales }) {
	const key = rows.find((row) => row.reason_key)?.reason_key;
	if (!key) return { state: 'absent', reason: null };
	const kind = kinds[key];
	const state = kind === NOT_YET ? 'planned' : IMPOSED.has(kind) ? 'impossible' : 'absent';
	return {
		state,
		reason: Object.fromEntries(
			Object.entries(locales).map(([language, texts]) => [language, texts[key] ?? null])
		)
	};
}

/** What the data say of a computer, null when they say nothing. */
function computerState(feature, system, sources) {
	const { covers = {} } = feature;
	const driver = DRIVERS[system];
	const rows = decidingRows(feature, sources);
	if (rows.length > 0)
		return rows.some((row) => row.platforms.includes(driver))
			? { state: 'done' }
			: computerReason(rows, sources);
	const headings = (covers.actions ?? []).filter((heading) => sources.actions.has(heading));
	if (headings.length > 0)
		return headings.some((heading) => sources.actions.get(heading).has(driver))
			? { state: 'done' }
			: { state: 'absent', reason: null };
	return covers.hotstrings ? { state: 'done' } : null;
}

/** What the data say of Android: a row draws the setting, a slot only leaves a place for it. */
function androidState({ covers = {} }, { phone }) {
	const rows = (covers.phone ?? []).filter((id) => !id.startsWith(SLOT) && phone.has(id));
	if (rows.length > 0)
		return rows.some((id) => phone.get(id).platforms?.includes('android') ?? true)
			? { state: 'done' }
			: { state: 'absent', reason: null };
	return null;
}

/** What settings.toml says of iOS: there, refused by the system, or not written yet, before or after 2.0. */
function iosState({ covers = {} }, { ios }) {
	const ids = covers.phone ?? [];
	const there = (covers.ios ?? []).concat(ids).some((id) => ios.rows.has(id));
	if (there) return { state: 'done' };
	const known = (group) => ids.filter((id) => Object.hasOwn(ios.skipped[group], id));
	if (known('elsewhere').length > 0) return null;
	if (known('later').length + known('after_2_0').length > 0) return { state: 'planned' };
	return known('system').length > 0 ? { state: 'impossible' } : null;
}

const DERIVED = Object.freeze({ android: androidState, ios: iosState });

/**
 * What the data say of a feature on a system.
 * @param {object} feature A feature as written.
 * @param {string} system The system.
 * @param {object} sources What readSources() gives.
 * @returns {{state: string, reason?: object|null}|null} Null when they say nothing.
 */
function derivedState(feature, system, sources) {
	return DRIVERS[system]
		? computerState(feature, system, sources)
		: DERIVED[system](feature, sources);
}

/** A note in every language, its counts filled. */
const filledNote = (note, lists) =>
	Object.fromEntries(
		Object.entries(note).map(([language, text]) => [language, fillWords(text, language, lists)])
	);

/**
 * The state to show: the declared one where there is one, otherwise the derived one.
 * @returns {{state: string|null, reason: object|null, see: string|null, note: object|null}}
 */
function systemState(feature, system, sources, registry) {
	const given = feature.systems?.[system];
	const said = typeof given === 'string' ? { state: given } : (given ?? {});
	const derived = derivedState(feature, system, sources);
	const reason = said.reason ? registry.reasons[said.reason] : null;
	return {
		state: said.see ? 'other' : (said.state ?? reason?.state ?? derived?.state ?? null),
		reason: reason ? { en: reason.en, fr: reason.fr } : (derived?.reason ?? null),
		see: said.see ?? null,
		note: said.note ? filledNote(said.note, sources.lists) : null
	};
}

// ==============================
// ======= 3/ Settings =======
// ==============================

/** Whether a default turns the feature on. */
function isOn(value) {
	if (value && typeof value === 'object' && !Array.isArray(value)) return value.enabled !== false;
	return typeof value === 'string' ? !OFF_WORDS.has(value) : value !== false;
}

/** Whether one of the lists or gestures it repeats starts on; null when it repeats none. */
function listsOn({ covers = {} }, settings, driver) {
	const rows = [...settings.values()].filter(
		(row) =>
			row.family === 'feature' &&
			row.platforms.includes(driver) &&
			matches(covers.repeats ?? [], row.path)
	);
	return rows.length > 0 ? rows.some((row) => isOn(row.default)) : null;
}

/** Whether each system starts with the feature on: true, false, or null when nothing says it. */
function defaults(feature, { settings, phone }) {
	const switches = feature.switch;
	const of = (system) => {
		// Without a switch it is there as soon as the app is; the page then says nothing.
		if (!switches) return listsOn(feature, settings, DRIVERS[system]);
		const rows = DRIVERS[system]
			? switches
					.map((name) => settings.get(name))
					.filter((row) => row?.platforms.includes(DRIVERS[system]))
					.map((row) => row.default_per_platform?.[DRIVERS[system]] ?? row.default)
			: switches
					.filter((id) => phone.has(id) && !id.startsWith(SLOT))
					.map((id) => phone.get(id).default);
		return rows.length > 0 ? rows.some(isOn) : null;
	};
	return Object.fromEntries(SYSTEMS.map((system) => [system, of(system)]));
}

/** The settings a person finds, with their names and the systems that have each. */
function listedSettings(feature, sources) {
	const { covers = {}, names = {} } = feature;
	const computers = (covers.settings ?? [])
		.filter((name) => sources.settings.has(name))
		.map((name) => {
			const setting = sources.settings.get(name);
			return {
				id: name,
				name: settingName(setting, names[name], sources),
				systems: Object.keys(DRIVERS).filter((os) => setting.platforms.includes(DRIVERS[os]))
			};
		});
	const phones = [...(covers.phone ?? []), ...(covers.ios ?? [])]
		.filter((id) => !id.startsWith(SLOT))
		.map((id) => {
			const row = sources.phone.get(id) ?? sources.ios.rows.get(id);
			const systems = [
				...(sources.phone.has(id) ? ['android'] : []),
				...(sources.ios.rows.has(id) ? ['ios'] : [])
			];
			return {
				id,
				name: { en: sources.phoneWords[id]?.label ?? null, fr: row?.label ?? null },
				systems
			};
		});
	return [...computers, ...phones];
}

/**
 * How many settings say the same thing for each key, gesture or list.
 * @returns {Record<string, number>} By computer system.
 */
function repeated({ covers = {} }, { settings }) {
	const rows = [...settings.values()].filter((row) => matches(covers.repeats ?? [], row.path));
	return Object.fromEntries(
		Object.entries(DRIVERS).map(([system, driver]) => [
			system,
			rows.filter((row) => row.platforms.includes(driver)).length
		])
	);
}

// ==========================
// ======= 4/ Model =======
// ==========================

/** The words of a feature, filled, in every language. */
function filledText(text, lists) {
	return Object.fromEntries(
		Object.entries(text).map(([language, words]) => [
			language,
			Object.fromEntries(
				Object.entries(words).map(([field, value]) => [
					field,
					Array.isArray(value)
						? value.map((word) => fillWords(word, language, lists))
						: fillWords(value, language, lists)
				])
			)
		])
	);
}

/** The systems with their names, their stage, and whether anything can be downloaded. */
function systemsOf(registry) {
	return SYSTEMS.map((id) => {
		const own = registry.unpublished[id];
		if (own) return { id, name: own.name, stage: null, published: false };
		return {
			id,
			name: stages.manifest.systems[id].name,
			stage: stages.stageOf(id).shown,
			published: true
		};
	});
}

/** The facts of the project, the one about the Internet read in the code of the keyboard. */
function factsOf({ facts, internet }, { network, phone }) {
	const { uses } = phoneNetwork(internet, network);
	const text = internetFact(internet, uses, phone, inLetters);
	return [...facts, { id: 'internet', systems: [internet.system], ...text }];
}

/** One feature as every page and text reads it. */
function resolved(feature, dir, sources, registry) {
	return {
		id: feature.id,
		module: dir,
		category: feature.category,
		importance: feature.importance,
		since: feature.since,
		page: feature.page ?? null,
		picture: feature.picture ?? null,
		clip: feature.clip ?? null,
		states: Object.fromEntries(
			SYSTEMS.map((system) => [system, systemState(feature, system, sources, registry)])
		),
		on: defaults(feature, sources),
		settings: listedSettings(feature, sources),
		repeated: repeated(feature, sources),
		text: filledText(feature.text, sources.lists)
	};
}

/** Everything the checks need: the files, the registry and the sources. */
function readAll() {
	const registry = readRepoJson(REGISTRY_REL);
	const sources = readSources(registry.languages);
	return { registry, sources, files: readFeatureFiles(sources.modules) };
}

/**
 * Every feature, in the order of the categories, the important ones first.
 * @param {object} [all] What readAll() gives.
 * @returns {{languages: string[], categories: object[], systems: object[], facts: object[],
 *   features: object[]}} The model.
 */
function loadUserFeatures({ registry, sources, files } = readAll()) {
	const rank = new Map(registry.categories.map(({ id }, i) => [id, i]));
	const features = files
		.flatMap(({ dir, data }) =>
			data.features.map((feature) => resolved(feature, dir, sources, registry))
		)
		.sort((a, b) => rank.get(a.category) - rank.get(b.category) || a.importance - b.importance);
	return {
		languages: registry.languages,
		categories: registry.categories,
		systems: systemsOf(registry),
		facts: factsOf(registry, sources),
		features
	};
}

module.exports = Object.freeze({
	FEATURES_FILE,
	PHONES,
	REGISTRY_REL,
	SCHEMA_REL,
	derivedState,
	fillWords,
	loadUserFeatures,
	matches,
	plainLabel,
	readAll,
	settingName
});
