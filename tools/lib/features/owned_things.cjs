// tools/lib/features/owned_things.cjs

/**
 * ==============================================================================
 * MODULE: Owned Things
 * DESCRIPTION:
 * What a person opens, starts or keeps without it being a setting, an action or a
 * hotstring family: the windows, the entries of the menus and the choices the
 * phones store. Each must belong to a feature, or be internal with a reason, so
 * that nothing the app does is missing from the site and the documentation.
 *
 * FEATURES & RATIONALE:
 * 1. Each list is read where the app itself reads it: a new window or a new menu
 *    entry is seen without a line here.
 * 2. A menu entry that writes a setting belongs to the feature of that setting,
 *    and « menus » gives a whole section at once: only what differs is named.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const repoPaths = require('../repo-paths.cjs');

/** The rows of a menu a person can act on; the others only group, separate or name them. */
const ENTRY_TYPES = new Set(['check', 'choice', 'command', 'letter_picker', 'toggle']);
/** The rows a menu shows in place of what is not there: a state, never a feature. */
const STATUS_ROWS = 'status_rows';
/** The claims of a feature, by the kind of thing they give it. */
const KINDS = Object.freeze({ window: 'windows', command: 'commands', stored: 'stored' });

/** A whole section of the menu, as « internal » names it. */
const SECTION = 'menu';

const readJson = (file) => JSON.parse(fs.readFileSync(file, 'utf8'));

/** Every entry of one section of the menu, in depth. */
function entriesIn(value) {
	if (Array.isArray(value)) return value.flatMap(entriesIn);
	if (value === null || typeof value !== 'object') return [];
	const below = Object.entries(value)
		.filter(([key]) => key !== STATUS_ROWS)
		.flatMap(([, part]) => entriesIn(part));
	return ENTRY_TYPES.has(value.type) && value.id ? [value, ...below] : below;
}

/**
 * The entries of the menus.
 * @param {object} menu The menu manifest.
 * @returns {{entries: Map<string, {sections: Set<string>, paths: Set<string>}>,
 *   sections: Set<string>}} By id, where each is and the settings it writes.
 */
function menuEntries(menu) {
	const entries = new Map();
	for (const [section, rows] of Object.entries(menu))
		for (const { id, path: setting } of entriesIn(rows)) {
			const entry = entries.get(id) ?? { sections: new Set(), paths: new Set() };
			entry.sections.add(section);
			if (setting) entry.paths.add(setting);
			entries.set(id, entry);
		}
	return { entries, sections: new Set(Object.keys(menu).filter((key) => !key.startsWith('_'))) };
}

/**
 * The pages of the Android application, by the name of their number, with the title they show.
 * @returns {Map<string, string>} The titles the code writes itself; one that comes from the
 *   shared texts has no title here.
 */
function phonePanels() {
	const source = fs.readFileSync(
		repoPaths.abs('ergoptia.android', 'src', 'keyboard', 'Reglages.java'),
		'utf8'
	);
	// The numbers are one declaration, from the menu to its semicolon.
	const declared = /static final int MENU = -1,([^;]*);/.exec(source)[1];
	const numbers = [...declared.matchAll(/([A-Z]+) = (\d+)/g)];
	const titles = /String\[\] PAGES = \{([^}]*)\}/.exec(source)[1].split(/,\n/);
	return new Map(
		numbers
			.map(([, name, number]) => [name.toLowerCase(), /"([^"]+)"/.exec(titles[number] ?? '')?.[1]])
			.filter(([, title]) => title)
	);
}

/**
 * Everything that must have a feature, read where the app reads it.
 * @returns {{windows: string[], menu: object, stored: string[], titles: object,
 *   panels: Map<string, string>}} The lists, and the names the guides show.
 */
function readOwnedThings() {
	const apps = readJson(repoPaths.abs('ergoptia.shared', 'ui', 'apps.manifest.json'));
	const menu = readJson(repoPaths.abs('ergoptia.shared', 'menu', 'data', 'menu_manifest.json'));
	const phone = readJson(
		repoPaths.abs(
			'packages',
			'features',
			'touch-keyboard',
			'catalog',
			'common',
			'settings',
			'pages.json'
		)
	);
	return {
		windows: [apps.apps, apps.native_windows, apps.native_presentations].flatMap(Object.keys),
		menu: menuEntries(menu),
		stored: phone.stored.map(({ id }) => id),
		titles: Object.fromEntries(
			Object.entries(apps.apps).map(([id, { title_key: title }]) => [id, title])
		),
		panels: phonePanels()
	};
}

/** What a feature says is internal, of one kind. */
const internalNames = ({ covers }, kind) =>
	Object.keys(covers?.internal ?? {})
		.filter((key) => key.startsWith(`${kind}:`))
		.map((key) => key.slice(kind.length + 1));

/** Who claims each name of one kind, the internal ones included. */
function claimsOf(entries, kind) {
	const found = new Map();
	const add = (name, where) => found.set(name, [...(found.get(name) ?? []), where]);
	for (const { feature, where } of entries) {
		for (const name of feature.covers?.[KINDS[kind]] ?? []) add(name, where);
		for (const name of internalNames(feature, kind)) add(name, where);
	}
	return found;
}

/** Whether a row of « internal » is about one of these things, and not about a setting. */
const isThing = (key) =>
	[SECTION, ...Object.keys(KINDS)].some((kind) => key.startsWith(`${kind}:`));

/** The sections of the menu a feature takes whole, each once and none that is gone. */
function sectionClaims(entries, { sections }) {
	const owners = new Map();
	const problems = [];
	for (const { feature, where } of entries)
		for (const section of [...(feature.covers?.menus ?? []), ...internalNames(feature, SECTION)]) {
			if (!sections.has(section))
				problems.push(`${where} covers the menu « ${section} », which does not exist`);
			if (owners.has(section))
				problems.push(`menu « ${section} » is in two features: ${owners.get(section)}, ${where}`);
			owners.set(section, where);
		}
	return { owners, problems };
}

/** The names of one kind that several features claim, or that no longer exist. */
function claimProblems(kind, known, claimed) {
	return [...claimed].flatMap(([name, by]) => [
		...(known.has(name) ? [] : [`${by[0]} covers the ${kind} « ${name} », which does not exist`]),
		...(by.length > 1 ? [`${kind} « ${name} » is in two features: ${by.join(', ')}`] : [])
	]);
}

/**
 * The things no feature owns, and the claims that are wrong.
 * @param {object[]} entries Every feature with where it is written.
 * @param {object} owned What readOwnedThings() gives.
 * @returns {{orphans: string[], problems: string[]}} The orphans as « kind:name », sorted.
 */
function ownership(entries, { windows, menu, stored }) {
	const { owners, problems } = sectionClaims(entries, menu);
	const names = { window: windows, command: [...menu.entries.keys()], stored };
	const inherited = (name) => {
		const { sections, paths } = menu.entries.get(name);
		return paths.size > 0 || [...sections].some((section) => owners.has(section));
	};
	const orphans = [];
	for (const [kind, list] of Object.entries(names)) {
		const claimed = claimsOf(entries, kind);
		problems.push(...claimProblems(kind, new Set(list), claimed));
		for (const name of list)
			if (!claimed.has(name) && !(kind === 'command' && inherited(name)))
				orphans.push(`${kind}:${name}`);
	}
	return { orphans: orphans.sort(), problems };
}

/**
 * Everything wrong with what the features own.
 * @param {object[]} entries Every feature with where it is written.
 * @param {object} owned What readOwnedThings() gives.
 * @returns {string[]} One line per problem.
 */
function ownershipProblems(entries, owned) {
	const { orphans, problems } = ownership(entries, owned);
	return [
		...problems,
		...orphans.map(
			(name) =>
				`« ${name} » is in no feature: add it to « covers » of the feature it serves, or to its « internal » with the reason`
		)
	];
}

module.exports = Object.freeze({ isThing, menuEntries, ownershipProblems, readOwnedThings });
