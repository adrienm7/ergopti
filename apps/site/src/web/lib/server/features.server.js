// apps/site/src/web/lib/server/features.server.js

/**
 * ==============================================================================
 * MODULE: Feature Lists
 * DESCRIPTION:
 * What the app does, as the feature pages show it: read from the model that
 * codegen-user-features.cjs writes from the user-features.json of each module, in
 * the language of the page. No page types a feature, a state or a reason.
 * ==============================================================================
 */

import written from '../../content/data/_generated/user_features.json';
import writtenGuides from '../../content/data/_generated/user_guides.json';
import statuses from '../../content/learn/statuses.json';
import { withFrenchSpaces } from '../i18n/core.js';
import { translator } from '../i18n/index.js';
import { DEFAULT_LANGUAGE } from '../i18n/languages.js';
import { FEATURE_PAGES, ROUTES } from '../navigation.js';

const PRESENT = Object.freeze(['done', 'beta']);
/** The model, with the spaces of its French texts as every page writes them. */
const typeset = (node) => {
	if (Array.isArray(node)) return node.map(typeset);
	if (node === null || typeof node !== 'object') return node;
	return Object.fromEntries(
		Object.entries(node).map(([key, value]) => [
			key,
			key === 'fr' ? withFrenchSpaces(value) : typeset(value)
		])
	);
};
const model = typeset(written);
const { guides } = typeset(writtenGuides);
/** The versions of a system, by the family that numbers it. */
const FAMILY = Object.freeze({
	windows: 'computers',
	macos: 'computers',
	linux: 'computers',
	android: 'android',
	ios: 'ios'
});

const has = ({ states }, system) => PRESENT.includes(states[system].state);

/** The page that says how a feature is used, null for one without a guide. */
export const guideRoute = (id) => (Object.hasOwn(guides, id) ? `${ROUTES.features}/${id}` : null);

/** The facts of the project, on every system or on one. */
const factsOf = (language, system) =>
	model.facts
		.filter(({ systems }) => (systems ? systems.includes(system) : true))
		.map((fact) => ({ id: fact.id, text: fact[language] }));

/**
 * Every system, with the page of its features.
 * @param {string} [lang] The language of the page's address, none for the default one.
 * @returns {{id: string, name: string, stage: string|null, published: boolean, count: number,
 *   route: string}[]} In the order of the pages.
 */
export function featureSystems(lang = DEFAULT_LANGUAGE) {
	return model.systems.map(({ id, name, stage, published }) => ({
		id,
		name,
		stage: stage && statuses[lang][stage],
		published,
		count: model.features.filter((feature) => has(feature, id)).length,
		route: FEATURE_PAGES[id]
	}));
}

/**
 * Every feature against the systems, by category.
 * @param {string} [lang] The language of the page's address.
 * @returns {{count: number, facts: object[], parts: {id: string, name: string,
 *   features: object[]}[]}} Each feature with its state in words, system by system, and the
 *   page of its guide, or of the first system that has it.
 */
export function comparedFeatures(lang = DEFAULT_LANGUAGE) {
	const compared = ({ id, text, states }) => {
		const { name, summary, keywords } = text[lang];
		const home = model.systems.find((system) => PRESENT.includes(states[system.id].state));
		return {
			id,
			name,
			summary,
			find: keywords.join(' '),
			route: guideRoute(id) ?? `${FEATURE_PAGES[home.id]}#${id}`,
			states: model.systems.map((system) => {
				const { state } = states[system.id];
				return { system: system.id, has: PRESENT.includes(state), word: model.states[state][lang] };
			})
		};
	};
	return {
		count: model.features.length,
		facts: factsOf(lang),
		parts: model.categories.map((category) => ({
			id: category.id,
			name: category[lang],
			features: model.features.filter((one) => one.category === category.id).map(compared)
		}))
	};
}

/**
 * Some features as a page that is not about them all shows them.
 * @param {readonly string[]} ids Their ids, in the order of the page.
 * @param {string} system A system that must have each of them.
 * @param {string} [lang] The language of the page's address.
 * @returns {{id: string, name: string, summary: string, details: string|null,
 *   example: string|null, on: boolean|null}[]} Their words, and whether each starts on.
 * @throws {Error} On a feature that does not exist, or that the system does not have.
 */
export function shownFeatures(ids, system, lang = DEFAULT_LANGUAGE) {
	return ids.map((id) => {
		const feature = model.features.find((one) => one.id === id);
		if (!feature || !has(feature, system)) throw new Error(`features: ${system} has no « ${id} »`);
		const { name, summary, details = null, example = null } = feature.text[lang];
		return { id, name, summary, details, example, on: feature.on[system] };
	});
}

/** The features a system lacks, under what explains each: one reason is written once. */
function lacking(system, lang) {
	const { t } = translator(lang);
	const groups = new Map();
	for (const { id, text, states } of model.features) {
		const { state, reason, see } = states[system];
		if (PRESENT.includes(state)) continue;
		const other = see && model.features.find((feature) => feature.id === see);
		const why = other
			? t('features.system.see', { name: other.text[lang].name })
			: (reason?.[lang] ?? `${model.states[state][lang]}.`);
		groups.set(why, [...(groups.get(why) ?? []), { id, name: text[lang].name }]);
	}
	return [...groups]
		.map(([why, features]) => ({ why, features }))
		.sort((one, two) => two.features.length - one.features.length);
}

/**
 * What the app does on one system.
 * @param {string} system A key of FEATURE_PAGES.
 * @param {string} [lang] The language of the page's address.
 * @returns {{count: number, notice: string|null, facts: object[], parts: object[],
 *   lacks: object[], versions: object[]}} Its features by category, what it lacks and what each
 *   version brought.
 */
export function systemFeatures(system, lang = DEFAULT_LANGUAGE) {
	const present = model.features.filter((feature) => has(feature, system));
	const family = FAMILY[system];
	const { published } = model.systems.find(({ id }) => id === system);
	const shown = (feature) => {
		const { name, summary, details, example } = feature.text[lang];
		return {
			id: feature.id,
			name,
			summary,
			// What is written of a feature was read on a system that is published.
			details: published ? (details ?? null) : null,
			example: example ?? null,
			note: feature.states[system].note?.[lang] ?? null,
			on: feature.on[system],
			since: feature.since[family] ?? null,
			page: feature.page,
			guide: guideRoute(feature.id),
			picture: system === 'android' ? feature.picture : null,
			settings: feature.settings
				.filter(({ systems }) => systems.includes(system))
				.map((setting) => ({ id: setting.id, name: setting.name[lang] })),
			repeated: feature.repeated[system] ?? 0
		};
	};
	const names = new Map(present.map(({ id, text }) => [id, text[lang].name]));
	return {
		count: present.length,
		notice: model.unpublished[system]?.[lang] ?? null,
		facts: factsOf(lang, system),
		parts: model.categories
			.map((category) => ({
				id: category.id,
				name: category[lang],
				features: present.filter((one) => one.category === category.id).map(shown)
			}))
			.filter(({ features }) => features.length > 0),
		lacks: lacking(system, lang),
		versions: model.versions
			.find((one) => one.family === family)
			.versions.map(({ version, features }) => ({
				version,
				features: features.filter((id) => names.has(id)).map((id) => ({ id, name: names.get(id) }))
			}))
			.filter(({ features }) => features.length > 0)
	};
}

/**
 * The features that have a guide.
 * @returns {string[]} Their ids.
 */
export const guidedFeatures = () => Object.keys(guides);

/**
 * How one feature is used.
 * @param {string} id A feature of guidedFeatures().
 * @param {string} [lang] The language of the page's address.
 * @returns {{id: string, name: string, summary: string, details: string|null,
 *   example: string|null, picture: string|null, windows: object[], ways: object[], limits: object[],
 *   tips: object[], states: object[],
 *   related: {id: string, name: string, route: string}[]}} Its words, the ways to use it (the
 *   systems that share one are together), where it exists and the features beside it.
 */
export function featureGuide(id, lang = DEFAULT_LANGUAGE) {
	const { t, locale } = translator(lang);
	const together = new Intl.ListFormat(locale, { type: 'conjunction' });
	const { ways, limits, tips, related, windows } = guides[id];
	const named = (other) => model.features.find((feature) => feature.id === other);
	const feature = named(id);
	const { name, summary, details = null, example = null } = feature.text[lang];
	const nameOf = (system) => model.systems.find((one) => one.id === system).name;
	const namesOf = (systems) => together.format(systems.map(nameOf));
	const notes = (lines) =>
		lines.map(({ systems, words }) => ({
			systems: systems && namesOf(systems),
			text: words[lang]
		}));
	return {
		id,
		name,
		summary,
		details,
		example,
		picture: feature.picture,
		windows: windows.map(({ window, title, width, height }) => ({
			light: `img/windows/${window}-${lang}-light.webp`,
			dark: `img/windows/${window}-${lang}-dark.webp`,
			alt: t('features.guide.window.alt', { title: title[lang] }),
			caption: t('features.guide.window.caption', { title: title[lang] }),
			width,
			height
		})),
		ways: ways.map(({ systems, steps }) => ({
			systems,
			title: t('features.guide.on', { systems: namesOf(systems) }),
			steps: steps.map((step) => step[lang])
		})),
		limits: notes(limits),
		tips: notes(tips),
		states: model.systems.map((system) => {
			const { state, reason, note, see } = feature.states[system.id];
			return {
				id: system.id,
				name: system.name,
				word: model.states[state][lang],
				since: feature.since[FAMILY[system.id]] ?? null,
				why: see
					? t('features.system.see', { name: named(see).text[lang].name })
					: ((reason ?? note)?.[lang] ?? null)
			};
		}),
		related: related.map((other) => {
			const { text, states } = named(other);
			const home = model.systems.find((system) => PRESENT.includes(states[system.id].state));
			return {
				id: other,
				name: text[lang].name,
				route: guideRoute(other) ?? `${FEATURE_PAGES[home.id]}#${other}`
			};
		})
	};
}
