// tools/lib/features/user_guides.cjs

/**
 * ==============================================================================
 * MODULE: User Guides
 * DESCRIPTION:
 * How a person uses each feature, from the user_guides.json beside each module:
 * the steps of every system, with the names of the menus, the settings and the
 * windows filled with the exact words of the app. Every problem is a line with
 * the file to open.
 *
 * FEATURES & RATIONALE:
 * 1. A name is never typed: a reference is resolved for each system and each
 *    language, so a renamed button never leaves a false guide, and one that is
 *    gone, or that this system does not draw, is a problem.
 * 2. « related » is written on one side and shown on both.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../repo-paths.cjs');
const { validateManifest } = require('../modules/modules.cjs');
const { DRIVERS, PHONES, SYSTEMS } = require('./user-feature-sources.cjs');
const { fillText, textPlaceholders } = require('../product/products.cjs');
const { menuPlaces, wordsOf } = require('./guide_places.cjs');
const { plainLabel } = require('./user-features.cjs');

/** The file of a module's guides, beside its user-features.json. */
const GUIDES_FILE = 'user_guides.json';
const SCHEMA_REL = path.posix.join('manifest', 'user_guides.schema.json');
/** The features written before the guides. The list must be empty for 2.0. */
const WAITING_REL = repoPaths.rel('tools.lint', 'baselines', 'missing_guide_baseline.json');
/** What the lists of actions write after one that asks for a value. */
const TO_SET = /\s*\[[^\]]*\]$/;
const REFERENCE = /\{(\w+):([^{}]+)\}/g;
/** Between the names of a way, as the pages show it. */
const WAY = ' > ';
const QUOTES = Object.freeze({ en: ['“', '”'], fr: ['« ', ' »'] });
/** The longest sentence a beginner follows. */
const MOST_WORDS = 30;
/** A French text addresses nobody. */
const ADDRESSED = /(?<![\p{L}’'-])(?:tu|toi|te|ton|ta|tes|vous|votre|vos)(?![\p{L}’'-])/iu;
/** A name of the app between quotes, that a reference must give. */
const TYPED_NAME = /«|“/;
const PRESENT = new Set(['done', 'beta']);
/** The names of the products, that every text is filled with. */
const NAMES = textPlaceholders();

const readJson = (rel) => JSON.parse(fs.readFileSync(path.join(repoPaths.REPO_ROOT, rel), 'utf8'));

/**
 * The guides as they are written.
 * @param {{dir: string}[]} files The feature files, one per module.
 * @returns {{dir: string, file: string, data: object}[]} One per module that has guides.
 */
function readGuideFiles(files) {
	return files
		.map(({ dir }) => ({ dir, file: path.posix.join(dir, GUIDES_FILE) }))
		.filter(({ file }) => fs.existsSync(path.join(repoPaths.REPO_ROOT, file)))
		.map((entry) => ({ ...entry, data: readJson(entry.file) }));
}

let places;
/** The places of the menus of each computer, read once: neither changes while a tool runs. */
function menusOf() {
	places ??= readPlaces();
	return places;
}

function readPlaces() {
	const menu = readJson(repoPaths.rel('ergoptia.shared', 'menu', 'data', 'menu_manifest.json'));
	return Object.fromEntries(
		Object.entries(DRIVERS).map(([system, driver]) => [system, menuPlaces(menu, driver)])
	);
}

/** The lines of a system: its own, else those of its family. */
const linesFor = (lines, system) =>
	lines?.[system] ?? lines?.[PHONES.includes(system) ? 'phones' : 'computers'] ?? null;

/** A name between the marks of its language; the marks it holds itself become the inner ones. */
const quoted = (words, language) =>
	QUOTES[language][0] + words.replace(/«\s*/g, '“').replace(/\s*»/g, '”') + QUOTES[language][1];

/** The page of Android that draws the rows of a page of data, where the two names differ. */
const PANEL_OF = Object.freeze({ clipboard: 'clips' });

/** The way to a row of a phone: its page, its section on Android, then its label. */
function phoneWay(id, system, sources) {
	const row = system === 'ios' ? sources.ios.rows.get(id) : sources.phone.get(id);
	if (!row) return null;
	const label = row.label ?? row.title ?? sources.phone.get(id)?.label;
	if (system === 'ios') return label ? [sources.ios.places.get(id), label] : null;
	const { page, section } = sources.phonePlaces.get(id);
	const panel = sources.owned.panels.get(PANEL_OF[page] ?? page);
	// What only code draws has no label: its section leads to it. A name is never said twice.
	return [...new Set([panel, section, label])].filter(Boolean);
}

/** What each kind of reference becomes. */
const RESOLVERS = Object.freeze({
	menu: (id, context) => menuWords(context.places[context.system]?.ids.get(id), context),
	setting: (id, context) => menuWords(context.places[context.system]?.settings.get(id), context),
	phone: (id, { system, language, sources }) => {
		const way = PHONES.includes(system) ? phoneWay(id, system, sources) : null;
		if (!way) return null;
		// The keyboards still speak French only: an English guide gives both.
		const shown = quoted(way.join(WAY), 'fr');
		const english = sources.phoneWords[id]?.label;
		return language === 'fr' || !english ? shown : `${quoted(english, language)} (${shown})`;
	},
	window: (id, { system, language, sources }) => {
		const title = PHONES.includes(system) ? undefined : sources.owned.titles[id];
		const words = title && sources.locales[language][title];
		return words ? quoted(plainLabel(fillText(words, NAMES)), language) : null;
	},
	// The pages of the phone speak French only, whatever the language of the guide.
	panel: (id, { system, sources }) => {
		const title = { android: sources.owned.panels, ios: sources.ios.panels }[system]?.get(id);
		return title ? quoted(title, 'fr') : null;
	},
	// A button or a label inside a window of the computers, by its locale key.
	text: (key, { system, language, sources }) => {
		const words = PHONES.includes(system) ? undefined : sources.locales[language][key];
		if (!words) return null;
		return quoted(plainLabel(fillText(words, NAMES)).replace(TO_SET, ''), language);
	},
	feature: (id, { language, names }) => (names.has(id) ? names.get(id)[language] : null)
});

/** The words of a way, null when this system has no such entry. */
function menuWords(way, { language, sources }) {
	if (!way) return null;
	return quoted(wordsOf(way, sources.locales[language], plainLabel).join(WAY), language);
}

/** A text with its references filled; what could not be is told to « lost ». */
function filled(text, context, lost) {
	return fillText(
		text.replace(REFERENCE, (whole, kind, id) => {
			const words = RESOLVERS[kind]?.(id, context) ?? null;
			if (words === null) lost(whole);
			return words ?? whole;
		}),
		NAMES
	);
}

/** What is wrong with the way one line is written. */
function lineProblems(text, language) {
	const bare = text.replace(REFERENCE, 'x');
	const longest = Math.max(
		...bare.split(/[.!?;:]/).map((part) => part.split(/\s+/).filter(Boolean).length)
	);
	return [
		...(longest > MOST_WORDS ? [`a sentence of ${longest} words, at most ${MOST_WORDS}`] : []),
		...(language === 'fr' && ADDRESSED.test(bare) ? ['speaks to someone'] : []),
		...(TYPED_NAME.test(bare) ? ['a name between quotes: give its reference'] : []),
		...(/'|\.\.\./.test(bare) ? ["write ’ and …, not ' nor ..."] : []),
		...(/[.!?…]$/.test(bare) ? [] : ['no period'])
	];
}

/** Every list of lines of a guide that a system shows. */
const partsFor = (guide, system) => ({
	steps: linesFor(guide.steps, system) ?? [],
	limits: linesFor(guide.limits, system) ?? [],
	tips: guide.tips ?? []
});

/** One guide on one system, in every language. */
function resolvedParts(guide, system, base, report) {
	return Object.fromEntries(
		Object.entries(partsFor(guide, system)).map(([part, lines]) => [
			part,
			lines.map((words) =>
				Object.fromEntries(
					Object.entries(words).map(([language, text]) => [
						language,
						filled(text, { ...base, system, language }, (reference) =>
							report(`${part}: ${system} has no ${reference}`)
						)
					])
				)
			)
		])
	);
}

/** The features each one leads to, whichever side named the other. */
function relatedBothWays(guides) {
	const found = new Map();
	const add = (from, to) => found.set(from, new Set([...(found.get(from) ?? []), to]));
	for (const { id, guide } of guides)
		for (const other of guide.related ?? []) {
			add(id, other);
			add(other, id);
		}
	return found;
}

/** Every line of a guide with where it stands. */
function everyLine({ steps, limits, tips }) {
	const listed = (part, lists) =>
		Object.entries(lists ?? {}).flatMap(([system, lines]) =>
			lines.map((words, i) => ({ where: `${part}.${system}[${i}]`, words }))
		);
	return [
		...listed('steps', steps),
		...listed('limits', limits),
		...(tips ?? []).map((words, i) => ({ where: `tips[${i}]`, words }))
	];
}

/**
 * The guides, filled, and everything wrong with them.
 * @param {object} sources What readSources() gives.
 * @param {object[]} files The guide files.
 * @param {object} model What loadUserFeatures() gives.
 * @returns {{guides: Record<string, object>, missing: string[], problems: string[]}} By feature.
 */
function loadGuides(sources, files, model) {
	const places = menusOf();
	const features = new Map(model.features.map((feature) => [feature.id, feature]));
	const names = new Map(
		model.features.map(({ id, text }) => [
			id,
			Object.fromEntries(Object.entries(text).map(([language, { name }]) => [language, name]))
		])
	);
	const schema = readJson(SCHEMA_REL);
	const problems = files.flatMap(({ file, data }) =>
		validateManifest(data, schema).map((problem) => `${file}: ${problem}`)
	);
	if (problems.length > 0) return { guides: {}, missing: [], problems };
	const written = files.flatMap(({ dir, file, data }) =>
		Object.entries(data.guides).map(([id, guide]) => ({ id, dir, guide, where: `${file}: ${id}` }))
	);
	const related = relatedBothWays(written);
	const guides = {};
	for (const { id, dir, guide, where } of written) {
		const feature = features.get(id);
		if (feature?.module !== dir) {
			problems.push(`${where} is no feature of this module`);
			continue;
		}
		for (const other of guide.related ?? [])
			if (!features.has(other))
				problems.push(`${where} leads to « ${other} », which does not exist`);
		for (const line of everyLine(guide))
			for (const [language, text] of Object.entries(line.words))
				for (const problem of lineProblems(text, language))
					problems.push(`${where} ${line.where} ${language}: ${problem}: ${text}`);
		const systems = SYSTEMS.filter((system) => PRESENT.has(feature.states[system].state));
		guides[id] = {
			systems: Object.fromEntries(
				systems.map((system) => [
					system,
					resolvedParts(guide, system, { places, names, sources }, (problem) =>
						problems.push(`${where} ${problem}`)
					)
				])
			),
			related: [...(related.get(id) ?? [])].sort()
		};
		for (const system of systems)
			if (guides[id].systems[system].steps.length === 0)
				problems.push(`${where} has no steps for ${system}, which has the feature`);
	}
	return {
		guides,
		missing: model.features.map(({ id }) => id).filter((id) => !guides[id]),
		problems: [...new Set(problems)]
	};
}

/** What several systems say, once each, with the systems that say it. */
function saidOnce(entries) {
	const found = new Map();
	for (const [system, words] of entries) {
		const said = JSON.stringify(words);
		found.set(said, { words, systems: [...(found.get(said)?.systems ?? []), system] });
	}
	return [...found.values()];
}

/**
 * The guides as the site shows them: what several systems share is written once.
 * @param {Record<string, object>} guides What loadGuides() gives.
 * @returns {Record<string, {ways: {systems: string[], steps: object[]}[], limits: object[],
 *   tips: object[], related: string[]}>} By feature. A limit and a tip have their words and
 *   their systems, null when it is all those of the feature.
 */
function siteGuides(guides) {
	const site = ({ systems, related }) => {
		const all = Object.entries(systems);
		const notes = (part) =>
			saidOnce(all.flatMap(([system, parts]) => parts[part].map((words) => [system, words]))).map(
				(note) => ({ ...note, systems: note.systems.length === all.length ? null : note.systems })
			);
		return {
			ways: saidOnce(all.map(([system, { steps }]) => [system, steps])).map(
				({ words, systems: same }) => ({ systems: same, steps: words })
			),
			limits: notes('limits'),
			tips: notes('tips'),
			related
		};
	};
	return Object.fromEntries(
		Object.entries(guides)
			.sort(([one], [two]) => (one < two ? -1 : 1))
			.map(([id, guide]) => [id, site(guide)])
	);
}

/**
 * The features without a guide against the list of those that wait for one, which can only shrink.
 * @param {string[]} missing What loadGuides() gives.
 * @param {string[]} [waiting] The list.
 * @returns {string[]} One line per problem.
 */
function waitingProblems(missing, waiting = readJson(WAITING_REL).waiting) {
	const [found, known] = [new Set(missing), new Set(waiting)];
	return [
		...missing
			.filter((id) => !known.has(id))
			.map(
				(id) => `the feature « ${id} » has no guide: write it in the ${GUIDES_FILE} of its module`
			),
		...waiting
			.filter((id) => !found.has(id))
			.map((id) => `« ${id} » has its guide: take its line out of ${WAITING_REL}`)
	];
}

module.exports = Object.freeze({ loadGuides, readGuideFiles, siteGuides, waitingProblems });
