// tools/lib/features/owned_things.cjs

/**
 * ==============================================================================
 * MODULE: Owned Things
 * DESCRIPTION:
 * What a person opens, starts or keeps without it being a setting, an action or a
 * hotstring family: the windows, the entries of the menus, the notifications, the
 * widgets, the special keyboards and the pages of the phones, and the choices they store. Each must belong to a feature, or be internal with a reason, so
 * that nothing the app does is missing from the site and the documentation.
 *
 * FEATURES & RATIONALE:
 * 1. Each list is read where the app itself reads it: a new window or a new menu
 *    entry is seen without a line here.
 * 2. A menu entry that writes a setting belongs to the feature of that setting,
 *    and « menus » gives a whole section at once: only what differs is named.
 * 3. A page of the phones made of rows belongs to the features of its rows; only a
 *    page its code draws needs a feature of its own.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const TOML = require('smol-toml');
const repoPaths = require('../repo-paths.cjs');

/** The rows of a menu a person can act on; the others only group, separate or name them. */
const ENTRY_TYPES = new Set(['check', 'choice', 'command', 'letter_picker', 'toggle']);
/** The rows a menu shows in place of what is not there: a state, never a feature. */
const STATUS_ROWS = 'status_rows';
/** The claims of a feature, by the kind of thing they give it. */
const KINDS = Object.freeze({
	window: 'windows',
	command: 'commands',
	stored: 'stored',
	notice: 'notices',
	panel: 'panels',
	keyboard: 'keyboards',
	widget: 'widgets'
});
/** What ends the name of a group: all those that start so. */
const GROUP = '*';
/** The texts of the notifications, in the locales. */
const NOTICE = 'notify.';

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
 * @param {string} source The code that declares them.
 * @param {Record<string, object>} texts The shared texts of the phones, by group.
 * @returns {Map<string, string | undefined>} The titles, undefined for one that comes from
 *   neither the code nor these texts.
 */
function phonePanels(source, texts) {
	const constant = (group, name) => `${group}_${name.replace(/[A-Z]/g, '_$&')}`.toUpperCase();
	const shared = new Map(
		Object.entries(texts).flatMap(([group, words]) =>
			Object.entries(words).map(([name, text]) => [constant(group, name), text])
		)
	);
	const titleOf = (code = '') =>
		/"([^"]+)"/.exec(code)?.[1] ?? shared.get(/Shared\.Texts\.(\w+)/.exec(code)?.[1]);
	// The numbers are one declaration, from the menu to its semicolon.
	const declared = /static final int MENU = -1,([^;]*);/.exec(source)[1];
	const numbers = [...declared.matchAll(/([A-Z]+) = (\d+)/g)];
	const titles = /String\[\] PAGES = \{([^}]*)\}/.exec(source)[1].split(/,\n/);
	return new Map(numbers.map(([, name, number]) => [name.toLowerCase(), titleOf(titles[number])]));
}

/** The files where a module lists its widgets, and how each gives them. */
const WIDGETS = Object.freeze({
	'widgets.json': (text) => JSON.parse(text).widgets,
	'widgets.toml': (text) => TOML.parse(text).widget
});

/**
 * The kinds of widget, on the computers and on the phones.
 * @param {string[]} modules The folders of the modules.
 * @param {string} [root] The root of the checkout.
 * @returns {string[]} Each as « module/id »: two modules may use one id.
 */
function widgetKinds(modules, root = repoPaths.REPO_ROOT) {
	return modules.flatMap((dir) =>
		Object.entries(WIDGETS).flatMap(([name, read]) => {
			const file = path.join(root, dir, 'catalog', 'common', name);
			if (!fs.existsSync(file)) return [];
			return read(fs.readFileSync(file, 'utf8')).map(({ id }) => `${path.basename(dir)}/${id}`);
		})
	);
}

/** The special keyboards of the phones, one file each: big keys, Morse, braille and the like. */
function specialKeyboards() {
	const BOARD = /^board-(.+)\.json$/;
	return fs
		.readdirSync(repoPaths.abs('packages', 'features/touch-keyboard/catalog/common/boards'))
		.map((name) => BOARD.exec(name)?.[1])
		.filter(Boolean);
}

/**
 * Everything that must have a feature, read where the app reads it.
 * @param {string[]} modules The folders of the modules.
 * @returns {{windows: string[], menu: object, stored: string[], notices: string[],
 *   drawn: string[], keyboards: string[], widgets: string[], titles: object, panels: Map<string, string>}} The lists, and the names
 *   the guides show.
 */
function readOwnedThings(modules) {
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
	const locale = readJson(repoPaths.abs('i18n.package', 'locales', 'en.json'));
	const panels = phonePanels(
		fs.readFileSync(repoPaths.abs('ergoptia.android', 'src', 'keyboard', 'Reglages.java'), 'utf8'),
		readJson(repoPaths.abs('packages', 'features/touch-keyboard/catalog/common/texts.json'))
	);
	return {
		windows: [apps.apps, apps.native_windows, apps.native_presentations].flatMap(Object.keys),
		menu: menuEntries(menu),
		stored: phone.stored.map(({ id }) => id),
		notices: Object.keys(locale)
			.filter((key) => key.startsWith(NOTICE))
			.map((key) => key.slice(NOTICE.length)),
		drawn: [...panels.keys()].filter((panel) => !phone.pages[panel]),
		keyboards: specialKeyboards(),
		widgets: widgetKinds(modules),
		titles: Object.fromEntries(
			Object.entries(apps.apps).map(([id, { title_key: title }]) => [id, title])
		),
		panels: new Map([...panels].filter(([, title]) => title))
	};
}

/** What a feature says is internal, of one kind. */
const internalNames = ({ covers }, kind) =>
	Object.keys(covers?.internal ?? {})
		.filter((key) => key.startsWith(`${kind}:`))
		.map((key) => key.slice(kind.length + 1));

/** The names a claim gives: those of its group, or itself. */
function namesOf(claim, known) {
	if (!claim.endsWith(GROUP)) return [claim];
	const found = known.filter((name) => name.startsWith(claim.slice(0, -GROUP.length)));
	return found.length ? found : [claim];
}

/** Who claims each name of one kind, the internal ones included. */
function claimsOf(entries, kind, known) {
	const found = new Map();
	const add = (name, where) => found.set(name, [...(found.get(name) ?? []), where]);
	for (const { feature, where } of entries) {
		const claims = [...(feature.covers?.[KINDS[kind]] ?? []), ...internalNames(feature, kind)];
		for (const name of claims.flatMap((claim) => namesOf(claim, known))) add(name, where);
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
function ownership(entries, owned) {
	const { menu } = owned;
	const { owners, problems } = sectionClaims(entries, menu);
	const names = {
		window: owned.windows,
		command: [...menu.entries.keys()],
		stored: owned.stored,
		notice: owned.notices,
		panel: owned.drawn,
		keyboard: owned.keyboards,
		widget: owned.widgets
	};
	const inherited = (name) => {
		const { sections, paths } = menu.entries.get(name);
		return paths.size > 0 || [...sections].some((section) => owners.has(section));
	};
	const orphans = [];
	for (const [kind, list] of Object.entries(names)) {
		const claimed = claimsOf(entries, kind, list);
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

module.exports = Object.freeze({
	isThing,
	menuEntries,
	ownershipProblems,
	phonePanels,
	readOwnedThings,
	widgetKinds
});
