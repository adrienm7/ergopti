// tools/lib/features/user-features-check.cjs

/**
 * ==============================================================================
 * MODULE: User Features Check
 * DESCRIPTION:
 * Holds every user-features.json to what the app really has, in both directions:
 * a setting, an action, a hotstring family, a phone setting or a module that no
 * feature describes is a problem, and so is a feature that names one that is gone
 * or gives a system a state the code contradicts.
 *
 * FEATURES & RATIONALE:
 * 1. Every problem is listed at once, with the file to open and what to write.
 * 2. Pure over readAll(): a test plants a mistake in a copy and expects its line.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../repo-paths.cjs');
const { isThing, ownershipProblems } = require('./owned_things.cjs');
const { phoneNetwork } = require('./phone-network.cjs');
const { validateManifest } = require('../modules/modules.cjs');
const { DRIVERS, PHONES, SLOT, SYSTEMS } = require('./user-feature-sources.cjs');
const {
	FEATURES_FILE,
	REGISTRY_REL,
	SCHEMA_REL,
	derivedState,
	fillWords,
	matches,
	settingName
} = require('./user-features.cjs');

/** The longest name and sentence the cards, the menus and the stores can show. */
const MOST = Object.freeze({ name: 60, summary: 130 });
/** A French text addresses nobody (content/learn/TRANSLATING.md). */
const ADDRESSED = /(?<![\p{L}’'-])(?:tu|toi|te|ton|ta|tes|vous|votre|vos)(?![\p{L}’'-])/iu;
/** The system is called iOS; the names of its devices are for a sentence about the device itself. */
const DEVICE = /\biP(?:hone|ad)s?\b/;
/** The one field long enough to speak of a device. */
const DEVICE_FIELD = 'details';
/** What a label may not still hold: a value to fill, a straight apostrophe. */
const UNFILLED = /%[sd]|\{[^}]*\}/;
const PRESENT = new Set(['done', 'beta']);

const all = (files) =>
	files.flatMap(({ dir, file, data }) =>
		data.features.map((feature) => ({ dir, file, feature, where: `${file}: ${feature.id}` }))
	);

/** The names one kind of claim gives, each with its features. */
function claims(entries, kind) {
	const found = new Map();
	for (const { feature, where } of entries) {
		const named = feature.covers?.[kind] ?? [];
		for (const name of Array.isArray(named) ? named : Object.keys(named))
			found.set(name, [...(found.get(name) ?? []), where]);
	}
	return found;
}

/** The problems of a list that must be claimed whole, each name once and none that is gone. */
function unclaimed(what, names, claimed, how) {
	const known = new Set(names);
	return [
		...[...known]
			.filter((name) => !claimed.has(name))
			.map((name) => `${what} « ${name} » is in no feature: ${how}`),
		...[...claimed].flatMap(([name, by]) => [
			...(known.has(name) ? [] : [`${by[0]} covers the ${what} « ${name} », which does not exist`]),
			...(by.length > 1 ? [`${what} « ${name} » is in two features: ${by.join(', ')}`] : [])
		])
	];
}

/** The settings of the computers: each is a setting, an internal row, or one of a repeated kind. */
function settingProblems(entries, { settings }) {
	const claimed = claims(entries, 'settings');
	const internal = [...claims(entries, 'internal')].filter(([name]) => !isThing(name));
	for (const [name, by] of internal) claimed.set(name, [...(claimed.get(name) ?? []), ...by]);
	const wrong = [];
	for (const [pattern, by] of claims(entries, 'repeats')) {
		const rows = [...settings.values()].filter((row) => matches([pattern], row.path));
		if (rows.length === 0) wrong.push(`${by[0]} repeats « ${pattern} », which no setting matches`);
		if (new Set(rows.map((row) => `${row.family} ${row.type}`)).size > 1)
			wrong.push(
				`${by[0]} repeats « ${pattern} », whose settings are of several kinds: name each one`
			);
		for (const { path: name } of rows) claimed.set(name, [...(claimed.get(name) ?? []), ...by]);
	}
	return [
		...wrong,
		...unclaimed(
			'setting',
			settings.keys(),
			claimed,
			`add it to « covers.settings » of a feature, in the ${FEATURES_FILE} of its module`
		)
	];
}

/** Every setting a person finds has a name in every language, written once. */
function nameProblems(entries, sources) {
	return entries.flatMap(({ feature, where }) => {
		const { covers = {}, names = {} } = feature;
		const listed = (covers.settings ?? []).filter((name) => sources.settings.has(name));
		const stray = Object.keys(names).filter((name) => !listed.includes(name));
		return [
			...stray.map((name) => `${where} names « ${name} », which it does not cover`),
			...listed.flatMap((name) => {
				const setting = sources.settings.get(name);
				const shown = settingName(setting, names[name], sources);
				return Object.entries(shown).flatMap(([language, text]) => {
					if (text === null)
						return [
							`${where}: « ${name} » has no ${language} name: give its locale key or its words in « names »`
						];
					return UNFILLED.test(text)
						? [`${where}: the ${language} name of « ${name} » still holds a value: ${text}`]
						: [];
				});
			})
		];
	});
}

/** The settings of the phones, those iOS adds, and the English of each. */
function phoneProblems(entries, { phone, phoneWords, ios }) {
	const own = [...ios.rows.keys()].filter((id) => !phone.has(id));
	const known = [...phone.keys(), ...own];
	const worded = known.filter((id) => !id.startsWith(SLOT));
	return [
		...unclaimed(
			'phone setting',
			phone.keys(),
			claims(entries, 'phone'),
			'add it to « covers.phone » of a feature of the touch-keyboard module'
		),
		...unclaimed(
			'iOS setting',
			own,
			claims(entries, 'ios'),
			'add it to « covers.ios » of a feature of the touch-keyboard module'
		),
		...worded
			.filter((id) => !phoneWords[id]?.label)
			.map((id) => `phone setting « ${id} » has no English in settings/en.json`),
		...Object.keys(phoneWords)
			.filter((id) => !worded.includes(id))
			.map((id) => `settings/en.json translates « ${id} », which no phone has`)
	];
}

/** Every module has features, or says in the registry why it has none. */
function moduleProblems(files, { modules }, registry) {
	const described = new Set(files.map(({ dir }) => dir));
	const known = modules.filter(({ kind }) => kind !== 'catalog');
	const reasons = Object.keys(registry.without);
	return [
		...known.flatMap(({ dir, name }) => {
			const excused = reasons.includes(name);
			if (described.has(dir) && excused)
				return [`${REGISTRY_REL} says the module ${name} has no feature, and it has some`];
			return described.has(dir) || excused
				? []
				: [
						`the module ${name} has no ${dir}/${FEATURES_FILE}: write it, or say why in « without » of ${REGISTRY_REL}`
					];
		}),
		...reasons
			.filter((name) => !known.some((module) => module.name === name))
			.map((name) => `${REGISTRY_REL} excuses the module « ${name} », which does not exist`)
	];
}

/** What the data say of a system against what the feature says of it. */
function contradiction({ system, declared, derived }) {
	const [is, said] = [PRESENT.has(derived.state), PRESENT.has(declared)];
	if (is && !said) return `says « ${declared} » of ${system}, whose settings or actions have it`;
	if (!is && said) return `says « ${declared} » of ${system}, whose data say « ${derived.state} »`;
	// The phones' settings also say whether it is refused by the system or not written yet.
	return PHONES.includes(system) && !is && !['other', derived.state].includes(declared)
		? `says « ${declared} » of ${system}, whose settings.toml says « ${derived.state} »`
		: null;
}

/** What is wrong with what a feature says of a system. */
function stateProblem(feature, system, sources, registry) {
	const given = feature.systems?.[system];
	const said = typeof given === 'string' ? { state: given } : (given ?? {});
	const derived = derivedState(feature, system, sources);
	const reason = registry.reasons[said.reason];
	if (said.reason && !reason)
		return `gives ${system} the reason « ${said.reason} », which does not exist`;
	const declared = said.see ? 'other' : (reason?.state ?? said.state);
	if (declared) return derived && contradiction({ system, declared, derived });
	if (!derived) return `says nothing of ${system}, and no data do: add it to « systems »`;
	return derived.state === 'impossible' && !derived.reason
		? `does not say why ${system} cannot have it: give a reason in « systems »`
		: null;
}

/** The states, and the features that stand for another elsewhere. */
function stateProblems(entries, sources, registry) {
	const byId = new Map(entries.map(({ feature }) => [feature.id, feature]));
	const present = (feature, system) => {
		const given = feature.systems?.[system];
		const said = typeof given === 'string' ? given : given?.state;
		return PRESENT.has(said ?? derivedState(feature, system, sources)?.state);
	};
	return entries.flatMap(({ feature, where }) =>
		SYSTEMS.flatMap((system) => {
			const problem = stateProblem(feature, system, sources, registry);
			const see = feature.systems?.[system]?.see;
			const lost =
				see && !(byId.has(see) && present(byId.get(see), system))
					? `sends to « ${see} » on ${system}, which has no such feature`
					: null;
			return [problem, lost].filter(Boolean).map((text) => `${where} ${text}`);
		})
	);
}

/** One text: filled, short enough, one sentence, addressed to nobody in French. */
function wordProblems(words, language, lists) {
	const problems = [];
	const shown = {};
	for (const [field, value] of Object.entries(words)) {
		const texts = [value].flat().map((text) => fillWords(text, language, lists));
		shown[field] = texts[0];
		for (const text of texts) {
			if (/'/.test(text)) problems.push(`${field}: write ’, not ' : ${text}`);
			if (/ - |\.\.\./.test(text))
				problems.push(`${field}: a dash or three dots typed by hand: ${text}`);
			if (field !== DEVICE_FIELD && DEVICE.test(text))
				problems.push(`${field}: call the system iOS, not by its devices: ${text}`);
			if (language === 'fr' && ADDRESSED.test(text))
				problems.push(`${field} speaks to someone: ${text}`);
		}
	}
	for (const [field, most] of Object.entries(MOST))
		if (shown[field].length > most)
			problems.push(`${field}: ${shown[field].length} characters, at most ${most}`);
	if (!/^[^.!?]*[.]$/.test(shown.summary))
		problems.push('summary: one sentence, ended by a period');
	for (const field of ['details', 'example'])
		if (shown[field] && !/[.!?”»]$/.test(shown[field])) problems.push(`${field}: no period`);
	return problems.map((problem) => `${language} ${problem}`);
}

const textProblems = (entries, { lists }) =>
	entries.flatMap(({ feature, where }) =>
		Object.entries(feature.text).flatMap(([language, words]) =>
			wordProblems(words, language, lists).map((problem) => `${where}: ${problem}`)
		)
	);

/** Ids, categories, versions and media. */
function identityProblems(entries, registry) {
	const categories = new Set(registry.categories.map(({ id }) => id));
	const exists = (id, ...parts) => fs.existsSync(repoPaths.abs(id, ...parts));
	const media = fs.readdirSync(repoPaths.abs('docs', 'media'));
	const clips = new Set(media.map((file) => path.basename(file)));
	const seen = new Map();
	return entries.flatMap(({ feature, where }) => {
		const problems = [];
		const { id, category, picture, clip, since } = feature;
		if (seen.has(id)) problems.push(`has the id of ${seen.get(id)}`);
		seen.set(id, where);
		if (!categories.has(category))
			problems.push(`is in the category « ${category} », which does not exist`);
		if (Object.keys(since).length === 0) problems.push('does not say since which version');
		for (const look of ['light', 'dark'])
			if (picture && !exists('site_img', 'phone', `${picture}-${look}.png`))
				problems.push(`shows the picture « ${picture} », which has no ${look} look`);
		if (clip && !clips.has(`${clip}.gif`))
			problems.push(`shows the clip « ${clip} », which does not exist`);
		return problems.map((problem) => `${where} ${problem}`);
	});
}

/** Two features never bear one name: a list could not tell them apart. */
function sharedNames(entries, { languages }) {
	return languages.flatMap((language) => {
		const seen = new Map();
		return entries.flatMap(({ feature, where }) => {
			const { name } = feature.text[language];
			const other = seen.get(name);
			seen.set(name, where);
			return other ? [`${where} has the ${language} name of ${other}: ${name}`] : [];
		});
	});
}

/** Every text below a value, whatever its depth. */
const textsIn = (value) =>
	typeof value === 'string' ? [value] : value ? Object.values(value).flatMap(textsIn) : [];

/** The registry's own words: every language, and no reason nobody gives. */
function registryProblems(entries, registry) {
	const given = new Set(
		entries.flatMap(({ feature }) =>
			Object.values(feature.systems ?? {}).map((said) => said?.reason)
		)
	);
	const used = new Set(entries.map(({ feature }) => feature.category));
	return [
		...textsIn(registry)
			.filter((text) => DEVICE.test(text))
			.map((text) => `${REGISTRY_REL}: call the system iOS, not by its devices: ${text}`),
		...Object.keys(registry.reasons)
			.filter((id) => !given.has(id))
			.map((id) => `${REGISTRY_REL}: no feature gives the reason « ${id} »`),
		...registry.categories
			.filter(({ id }) => !used.has(id))
			.map(({ id }) => `${REGISTRY_REL}: the category « ${id} » is empty`)
	];
}

/** Every file against the schema. */
function schemaProblems(files) {
	const schema = JSON.parse(fs.readFileSync(path.join(repoPaths.REPO_ROOT, SCHEMA_REL), 'utf8'));
	return files.flatMap(({ file, data }) =>
		validateManifest(data, schema).map((problem) => `${file}: ${problem}`)
	);
}

/**
 * Everything wrong with the features.
 * @param {{registry: object, sources: object, files: object[]}} read What readAll() gives.
 * @returns {string[]} One line per problem, empty when all is well.
 */
function featureProblems({ registry, sources, files }) {
	const shape = schemaProblems(files);
	// The other checks read fields the schema promises.
	if (shape.length > 0) return shape;
	const entries = all(files);
	return [
		...identityProblems(entries, registry),
		...settingProblems(entries, sources),
		...nameProblems(entries, sources),
		...phoneProblems(entries, sources),
		...unclaimed(
			'action heading',
			sources.actions.keys(),
			claims(entries, 'actions'),
			`add it to « covers.actions » of a feature`
		),
		...unclaimed(
			'hotstring family',
			sources.families,
			claims(entries, 'hotstrings'),
			`add it to « covers.hotstrings » of a feature`
		),
		...ownershipProblems(entries, sources.owned),
		...moduleProblems(files, sources, registry),
		...stateProblems(entries, sources, registry),
		...textProblems(entries, sources),
		...phoneNetwork(registry.internet, sources.network).problems,
		...sharedNames(entries, registry),
		...registryProblems(entries, registry)
	];
}

module.exports = Object.freeze({ DRIVERS, featureProblems });
