// tools/lib/features/feature-docs.cjs

/**
 * ==============================================================================
 * MODULE: Feature Documentation
 * DESCRIPTION:
 * The Markdown written from the user features: the user documentation in each
 * language, with what each version brought, and the short lists that README files
 * hold between two markers.
 * ==============================================================================
 */

'use strict';

const PRESENT = new Set(['done', 'beta']);
/** The families of versions, each with the systems it numbers. */
const FAMILIES = Object.freeze({
	computers: ['windows', 'macos', 'linux'],
	android: ['android'],
	ios: ['ios']
});
/** The words around the features, which only these documents use. */
const WORDS = Object.freeze({
	en: {
		title: 'Everything {@app} does',
		intro:
			'What {@app} does on each system, written from the same source as the pages of the website and the texts of the stores.',
		other: 'En français',
		feature: 'Feature',
		example: 'For example',
		starts: { true: 'On at the start.', false: 'Off until it is turned on.' },
		settings: 'Settings',
		since: 'Since version',
		news: 'What each version brought',
		families: { computers: 'Computers', android: 'Android', ios: 'iOS' },
		facts: 'What holds everywhere',
		colon: ': '
	},
	fr: {
		title: 'Tout ce que fait {@app}',
		intro:
			'Ce que fait {@app} sur chaque système, écrit depuis la même source que les pages du site et les textes des magasins d’applications.',
		other: 'In English',
		feature: 'Fonction',
		example: 'Par exemple',
		starts: { true: 'Active au départ.', false: 'Coupée au départ.' },
		settings: 'Réglages',
		since: 'Depuis la version',
		news: 'Ce que chaque version a apporté',
		families: { computers: 'Ordinateurs', android: 'Android', ios: 'iOS' },
		facts: 'Ce qui vaut partout',
		colon: ' : '
	}
});

const byVersion = (a, b) => b.localeCompare(a, 'en', { numeric: true });
/** A cell or a line of Markdown says its text and nothing else. */
const escaped = (text) => text.replace(/([|*_`<>])/g, '\\$1');

/**
 * What each version brought, the last one first.
 * @param {object[]} features The features.
 * @param {string} family computers, android or ios.
 * @returns {{version: string, features: object[]}[]} The versions.
 */
function versionsOf(features, family) {
	const found = new Map();
	for (const feature of features)
		if (feature.since[family])
			found.set(feature.since[family], [...(found.get(feature.since[family]) ?? []), feature]);
	return [...found.keys()]
		.sort(byVersion)
		.map((version) => ({ version, features: found.get(version) }));
}

/** The state of a feature on each system, as the cells of a table. */
const stateCells = ({ states }, systems, registry, language) =>
	systems.map(({ id }) => registry.states[states[id].state][language]);

/** A table of some features against the systems. */
function table(features, { systems }, registry, language, link) {
	const head = [WORDS[language].feature, ...systems.map(({ name }) => name)];
	return [
		`| ${head.join(' | ')} |`,
		`| ${head.map(() => '---').join(' | ')} |`,
		...features.map((feature) => {
			const { name } = feature.text[language];
			const cells = stateCells(feature, systems, registry, language);
			return `| ${[link(feature, escaped(name)), ...cells].join(' | ')} |`;
		})
	].join('\n');
}

/** Whether it starts on, said only where every system that has it agrees. */
function startOf({ on, states }, words) {
	const said = new Set(
		Object.keys(states)
			.filter((system) => PRESENT.has(states[system].state))
			.map((system) => on[system])
	);
	const [only] = said;
	return said.size === 1 && only !== null ? words.starts[only] : null;
}

/** What differs or lacks on some systems: one line for all those that share it. */
function remarks({ states }, systems, language) {
	const lines = new Map();
	for (const { id, name } of systems) {
		const text = (states[id].note ?? states[id].reason)?.[language];
		if (text) lines.set(text, [...(lines.get(text) ?? []), name]);
	}
	const { colon } = WORDS[language];
	return [...lines].map(([text, names]) => `- ${names.join(', ')}${colon}${escaped(text)}`);
}

/** One feature, whole. */
function entry(feature, { systems }, language) {
	const words = WORDS[language];
	const { name, summary, details, example } = feature.text[language];
	const reasons = remarks(feature, systems, language);
	const start = startOf(feature, words);
	const settings = feature.settings.map((setting) => escaped(setting.name[language]));
	return [
		`<a id="${feature.id}"></a>`,
		`### ${name}`,
		escaped([summary, details].filter(Boolean).join(' ')),
		...(example ? [`${words.example}${words.colon}${escaped(example)}`] : []),
		...(start ? [start] : []),
		...(reasons.length > 0 ? [reasons.join('\n')] : []),
		...(settings.length > 0 ? [`${words.settings}${words.colon}${settings.join(' · ')}`] : [])
	].join('\n\n');
}

/** The versions of a family, each with the names of what it brought. */
function newsOf(features, family, language) {
	const versions = versionsOf(features, family);
	if (versions.length === 0) return [];
	return [
		`### ${WORDS[language].families[family]}`,
		versions
			.map(({ version, features: brought }) => {
				const names = brought.map(({ id, text }) => `[${escaped(text[language].name)}](#${id})`);
				return `- **${version}**: ${names.join(', ')}`;
			})
			.join('\n')
	];
}

/**
 * The user documentation in one language.
 * @param {object} model What loadUserFeatures() gives.
 * @param {object} registry The registry of the user features.
 * @param {{language: string, path: string, other: string, notice: string}} file Its language, its
 *   path, the same document in the other language, and how to change it.
 * @returns {string} Markdown, before its formatting.
 */
function userDocumentation(model, registry, { language, path, other, notice }) {
	const words = WORDS[language];
	const anchor = (feature, name) => `[${name}](#${feature.id})`;
	const chapters = model.categories.flatMap((category) => {
		const features = model.features.filter((feature) => feature.category === category.id);
		return [
			`## ${category[language]}`,
			table(features, model, registry, language, anchor),
			...features.map((feature) => entry(feature, model, language))
		];
	});
	const facts = registry.facts.map((fact) => {
		const names = (fact.systems ?? []).map((id) => model.systems.find((one) => one.id === id).name);
		return `- ${names.length > 0 ? names.join(', ') + words.colon : ''}${escaped(fact[language])}`;
	});
	return `${[
		`<!-- ${path} -->`,
		`<!-- ${notice} -->`,
		`# ${words.title}`,
		words.intro,
		`[${words.other}](${other})`,
		`## ${words.facts}`,
		facts.join('\n'),
		...chapters,
		`## ${words.news}`,
		...Object.keys(FAMILIES).flatMap((family) => newsOf(model.features, family, language))
	].join('\n\n')}\n`;
}

/**
 * The main features against the systems, for a README file.
 * @param {object} model What loadUserFeatures() gives.
 * @param {object} registry The registry of the user features.
 * @param {string} documentation The link to the user documentation.
 * @returns {string} Markdown, before its formatting.
 */
function mainFeatures(model, registry, documentation) {
	const main = model.features.filter(({ importance }) => importance === 1);
	const link = (feature, name) =>
		`[**${name}**](${documentation}#${feature.id})<br>${escaped(feature.text.en.summary)}`;
	return [
		table(main, model, registry, 'en', link),
		`[All ${model.features.length} features](${documentation}), system by system.`
	].join('\n\n');
}

module.exports = Object.freeze({ FAMILIES, mainFeatures, userDocumentation, versionsOf });
