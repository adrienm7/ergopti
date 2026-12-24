// apps/video/src/common/scripts/prepare.mjs
//
// Prepares everything the Remotion compositions read, from the repository's
// own sources and never from copies:
//   1. the app's public/: hard-link mirrors of the static/ folders the driver
//      windows need, so the windows render from the files the drivers ship.
//   2. _generated/driver-data.json: the figures the sales page measures
//      (imported from its build-time loader) and the outputs of every
//      hotstring trigger the scenes demonstrate, looked up in the driver's
//      hotstring files. A trigger that no longer exists fails the run.
//
// Run by every npm script that starts the studio or renders. --data-only
// writes the data file alone: a check of the data step must not hard-link
// the repository's files into public/, since a second link to a tracked file
// is what the macOS fixture builder refuses in the same checkout.
// Usage: node src/common/scripts/prepare.mjs [--data-only]

import {
	existsSync,
	linkSync,
	lstatSync,
	mkdirSync,
	readFileSync,
	readdirSync,
	rmSync,
	unlinkSync,
	writeFileSync
} from 'node:fs';
import { dirname, join } from 'node:path';
import { pathToFileURL } from 'node:url';
import { parse as parseToml } from 'smol-toml';
import { products, repoPaths } from './repo-paths.mjs';

const VIDEO_ROOT = repoPaths.abs('video');
const REPO_ROOT = repoPaths.REPO_ROOT;
const PATH_IDS = (() => {
	const manifest = JSON.parse(readFileSync(join(REPO_ROOT, 'manifest/paths.json'), 'utf-8'));
	return { ...manifest.roots, ...manifest.anchors };
})();

/**
 * The absolute folder of a root or anchor of the repository paths manifest,
 * which the folder mover keeps current.
 * @param {string} id
 * @returns {string}
 */
function repoFolder(id) {
	const expand = (key) => {
		if (!Object.hasOwn(PATH_IDS, key)) throw new Error(`manifest/paths.json has no id ${key}`);
		return PATH_IDS[key].replace(/\{([\w.]+)\}/g, (_, inner) => expand(inner));
	};
	return join(REPO_ROOT, expand(id));
}
const SHARED_ROOT = repoFolder('ergoptia.shared');
const HOTSTRINGS_ROOT = repoFolder('ergoptia.hotstrings_catalogue');
const ERGOPTI_EXTENSION_ROOT = repoPaths.abs('layouts.registry', 'ergopti');
const DEMO_SCRIPT_PATH = join(VIDEO_ROOT, 'catalog/common/demo-script.json');
const OUTPUT_PATH = join(VIDEO_ROOT, '_generated/driver-data.json');
const PUBLIC_ROOT = join(VIDEO_ROOT, 'public');

/** Published path under public/ → mirrored folder. */
const PUBLIC_MIRRORS = {
	'ergopti_plus/_shared': SHARED_ROOT,
	demo: repoFolder('site_demo'),
	img: repoFolder('site_img'),
	// The picture a link to the site shows.
	picture: repoPaths.abs('tools', 'social-preview', 'picture'),
	// Unedited recordings of the installed driver (src/windows/record-screen.ps1).
	real: join(VIDEO_ROOT, 'catalog/common/real')
};

// =====================================
// =====================================
// ======= 1/ Public folder mirror =====
// =====================================
// =====================================

/**
 * Rebuild one folder of public/ as a tree of hard links to its source.
 * Hard links cost no disk space, need no privilege on any system, and survive
 * Remotion's bundler, which copies public/ but cannot recreate Windows
 * symlinks. The tree is rebuilt on every run, so an editor that replaces a
 * file (and so breaks its hard link) is picked up at the next run.
 * @param {string} published - Path under public/.
 * @param {string} source - Folder it mirrors.
 */
function mirror(published, source) {
	if (!existsSync(source)) throw new Error(`Missing source folder ${source}`);
	const dest = join(PUBLIC_ROOT, published);
	if (!dest.startsWith(PUBLIC_ROOT)) throw new Error(`Refusing to write outside public/: ${dest}`);
	if (existsSync(dest) || isLink(dest)) {
		// Earlier runs created junctions; remove the link, never its target.
		if (isLink(dest)) unlinkSync(dest);
		else rmSync(dest, { recursive: true });
	}
	const walk = (from, to) => {
		mkdirSync(to, { recursive: true });
		for (const entry of readdirSync(from, { withFileTypes: true })) {
			const src = join(from, entry.name);
			const dst = join(to, entry.name);
			if (entry.isDirectory()) walk(src, dst);
			else if (entry.isFile()) linkSync(src, dst);
		}
	};
	walk(source, dest);
}

/**
 * @param {string} path
 * @returns {boolean}
 */
function isLink(path) {
	try {
		return lstatSync(path).isSymbolicLink();
	} catch {
		return false;
	}
}

// ========================================
// ========================================
// ======= 2/ Facts from the site =========
// ========================================
// ========================================

/**
 * Run the sales pages' build-time loaders, which read the driver files
 * relative to the working directory. The page is split into sub-pages whose
 * loaders share one module; the film shows the figures of several.
 * @returns {Promise<object>}
 */
async function loadSiteFacts() {
	const loaders = join(repoFolder('site.routes'), 'ergoptia', 'site-data.server.js');
	const models = join(repoFolder('site.lib'), 'server', 'ai-catalogue.server.js');
	const catalogue = join(repoFolder('site.lib'), 'server', 'hotstring-catalogue.server.js');
	const previous = process.cwd();
	process.chdir(REPO_ROOT);
	try {
		const data = await import(pathToFileURL(loaders).href);
		const ai = await import(pathToFileURL(models).href);
		const { hotstringFamilies } = await import(pathToFileURL(catalogue).href);
		return {
			families: hotstringFamilies(),
			...data.overviewData(),
			...data.hotstringsData(),
			...ai.aiData(),
			...data.featuresData()
		};
	} finally {
		process.chdir(previous);
	}
}

// =================================================
// =================================================
// ======= 3/ Hotstring outputs from the driver ====
// =================================================
// =================================================

/**
 * Read a TOML file, dropping the BOM some shared files carry.
 * @param {string} path
 * @returns {any}
 */
function readToml(path) {
	return parseToml(readFileSync(path, 'utf-8').replace(/^﻿+/, ''));
}

/**
 * Add every trigger of one hotstring file to the index under a category.
 * @param {Map<string, {output: string, category: string}>} index
 * @param {any} doc
 * @param {string} category
 */
function indexEntries(index, doc, category) {
	for (const [section, tables] of Object.entries(doc)) {
		if (section === '_meta' || !Array.isArray(tables)) continue;
		for (const table of tables) {
			for (const [trigger, entry] of Object.entries(table)) {
				if (entry && typeof entry === 'object' && 'output' in entry && !index.has(trigger)) {
					index.set(trigger, { output: entry.output, category });
				}
			}
		}
	}
}

/**
 * Index the shipped hotstrings the way the sales page groups them: root
 * categories, language packs counted with their root category, and the
 * layout extension files bound to their category by its manifest.
 * @returns {Map<string, {output: string, category: string}>}
 */
function loadHotstringIndex() {
	const index = new Map();
	const menu = readToml(join(HOTSTRINGS_ROOT, '_index.toml'));
	for (const id of menu.menu?.categories_order ?? []) {
		indexEntries(index, readToml(join(HOTSTRINGS_ROOT, `${id}.toml`)), id);
	}
	for (const lang of menu.languages?.order ?? []) {
		for (const id of menu.languages[lang]?.categories_order ?? []) {
			indexEntries(index, readToml(join(HOTSTRINGS_ROOT, lang, `${id}.toml`)), id);
		}
	}
	const bindings =
		readToml(join(ERGOPTI_EXTENSION_ROOT, 'manifest.toml')).extension?.hotstring_bindings ?? {};
	for (const file of readdirSync(join(ERGOPTI_EXTENSION_ROOT, 'hotstrings'))) {
		const stem = file.replace(/\.toml$/, '');
		const binding = bindings[stem];
		if (!binding || file === stem) continue;
		indexEntries(
			index,
			readToml(join(ERGOPTI_EXTENSION_ROOT, 'hotstrings', file)),
			binding.category
		);
	}
	return index;
}

// ==========================
// ==========================
// ======= 4/ Main ==========
// ==========================
// ==========================

const DATA_ONLY = process.argv.slice(2).includes('--data-only');
if (!DATA_ONLY)
	for (const [published, source] of Object.entries(PUBLIC_MIRRORS)) mirror(published, source);

const site = await loadSiteFacts();
const colors = Object.fromEntries(site.hotstringCategories.map((c) => [c.id, c.color]));
const index = loadHotstringIndex();
const script = JSON.parse(readFileSync(DEMO_SCRIPT_PATH, 'utf-8'));

const missing = script.hotstrings.filter((trigger) => !index.has(trigger));
if (missing.length > 0) {
	throw new Error(
		`Demo triggers absent from the driver hotstrings: ${missing.join(', ')}. ` +
			'Update catalog/common/demo-script.json.'
	);
}
const hotstrings = Object.fromEntries(
	script.hotstrings.map((trigger) => {
		const { output, category } = index.get(trigger);
		if (!colors[category]) throw new Error(`No tooltip colour for category ${category}`);
		return [trigger, { output, category, color: colors[category] }];
	})
);

// Counted per driver exactly like the sales page's OS toggle does.
const { isActionOnPlatform } = await import(
	pathToFileURL(join(REPO_ROOT, 'apps/site/src/web/routes/ergoptia/action-platforms.js')).href
);
// Ids starting with "_" are catalogue placeholders, not actions a user picks.
const allActions = site.actionGroups
	.flatMap((g) => g.sections.flatMap((s) => s.actions))
	.filter((a) => !a.id.startsWith('_'));
const actionsOn = (tag) => allActions.filter((a) => isActionOnPlatform(a.platform, tag)).length;

// English labels, through the same locale keys the driver menus use.
const en = JSON.parse(readFileSync(join(SHARED_ROOT, 'core/i18n/data/locales/en.json'), 'utf-8'));
/**
 * @param {string} key
 * @returns {string}
 */
const t = (key) => {
	if (!(key in en)) throw new Error(`Locale key ${key} missing from en.json`);
	return en[key];
};

/** Drops the picker's "[configurable]" note from a label. */
const bareLabelOf = (label) => label.replace(/\s*\[[^\]]+\]$/, '');

const tapHoldDefaults = readToml(join(SHARED_ROOT, 'tap_hold/data/defaults.toml')).tap_hold;
// The one table naming a key in visible text: key id → { i18n } (its locale key).
const keyNames = JSON.parse(
	readFileSync(join(SHARED_ROOT, 'layouts/data/keycodes/key_names.json'), 'utf-8')
).keys;
/**
 * The visible name of a key, from key_names.json.
 * @param {string} id
 * @returns {string}
 */
function keyName(id) {
	if (!keyNames[id]) throw new Error(`key_names.json names no key ${id}`);
	return t(keyNames[id].i18n);
}
const tapHolds = Object.entries(tapHoldDefaults.keys).map(([id, key]) => ({
	id,
	// The Windows column of _shared/layouts/data/keycodes/key_names.json names these ids.
	key: t(`key_name.${id}`),
	tap: t(`sg_actions.${key.tap_action}`),
	hold: key.hold_layer
		? t(`tap_hold.hold.${key.hold_layer}_layer`)
		: key.hold_modifier
				.split('+')
				.map((modifier) => t(`key_name.${modifier.trim()}`))
				.join(' + ')
}));

const windowsActions = allActions
	.filter((a) => !a.axis && isActionOnPlatform(a.platform, 'ahk'))
	.map((a) => ({ id: a.id, label: t(`sg_actions.${a.id}`) }));

const gestureSlots = Object.values(
	JSON.parse(readFileSync(join(SHARED_ROOT, 'menu/data/menu_manifest.json'), 'utf-8')).gesture_slots
).reduce((sum, slots) => sum + slots.length, 0);

// ======= Tap-hold keys every system has, and option labels =======
const tapHoldCatalog = tapHoldDefaults.catalog.keys
	.filter((key) => key.ahk && key.hs && key.linux)
	.map((key) => ({ id: key.id, name: keyName(key.id) }));
// Example options shown as choices, never as what the driver imposes.
const tapHoldOptions = {
	taps: ['enter', 'escape', 'backspace', 'tab', 'copy', 'paste'].map((id) =>
		bareLabelOf(t(`sg_actions.${id}`))
	),
	// A modifier hold is named by its key, as the trays name it (hold_options.lua).
	holds: [keyName('shift'), t('tap_hold.hold.nav_layer'), t('tap_hold.hold.none')]
};

// ======= Tray menu, exactly as the manifest lays it out =======
// Top-level titles are hard-coded by each driver's builder; these are the
// keys they use (windows/menu/ui/builder/menu_init.ahk).
const MENU_TITLES = {
	tap_holds: 'menu.tapholds.title',
	shortcuts: 'menu.shortcuts.title',
	gestures: 'menu.gestures.title',
	keyboard_layout: 'menu.layout.title',
	hotstrings: 'menu.hotstrings.title',
	metrics: 'menu.metrics.title',
	llm: 'menu.llm.title',
	agent: 'menu.agent.title',
	about: 'menu.about.title',
	configuration: 'menu.configuration.title',
	language: 'menu.global.language',
	suspend: 'menu.global.suspend',
	debug: 'menu.debug.title'
};
const MENU_SUBMENUS = {
	tap_holds: 'tap_holds_menu',
	shortcuts: 'shortcuts_menu',
	gestures: 'gestures_menu',
	keyboard_layout: 'layout_menu',
	hotstrings: 'hotstrings_menu',
	metrics: 'metrics_menu',
	llm: 'llm_menu',
	agent: 'agent_menu',
	about: 'about_menu',
	configuration: 'configuration_menu',
	language: 'language_menu',
	debug: 'debug_menu'
};
const menuManifest = JSON.parse(
	readFileSync(join(SHARED_ROOT, 'menu/data/menu_manifest.json'), 'utf-8')
);
const featureTree = readToml(join(SHARED_ROOT, 'settings/data/features/manifest.toml')).features;
/**
 * The description key of a feature row, found by its manifest path.
 * @param {string} path - e.g. "shortcuts.wrap_text_if_selected".
 * @returns {string}
 */
function featureDescriptionKey(path) {
	const id = path.split('.').pop();
	const found = [];
	const walk = (node) => {
		if (Array.isArray(node)) node.forEach(walk);
		else if (node && typeof node === 'object') {
			if (node.id === id && node.description_key) found.push(node.description_key);
			Object.values(node).forEach(walk);
		}
	};
	walk(featureTree[path.split('.')[0]]);
	if (found.length === 0) throw new Error(`No feature description for menu path ${path}`);
	return found[0];
}
const onWindows = (row) => !row.platforms || row.platforms.includes('ahk');
// Menu labels follow the webviews' fallback cascade (English, then French) so
// one missing key does not stop the film; every gap is reported.
const fr = JSON.parse(readFileSync(join(SHARED_ROOT, 'core/i18n/data/locales/fr.json'), 'utf-8'));
const missingMenuKeys = new Set();
const driverBuiltLabels = new Set();
const menuLabel = (key) => {
	if (key in en) return en[key];
	if (!(key in fr)) throw new Error(`Menu label ${key} is in neither en.json nor fr.json`);
	missingMenuKeys.add(key);
	return fr[key];
};
/**
 * Every row of a manifest section as Windows shows it, includes expanded.
 * Rows the driver fills at run time keep their place as a placeholder.
 * @param {string} key
 * @returns {Array<{type: string, label: string | null}>}
 */
function menuRows(key) {
	const section = menuManifest[key];
	if (!Array.isArray(section)) throw new Error(`The menu manifest has no section ${key}`);
	return section.filter(onWindows).flatMap((row) => {
		if (row.type === '---') return [{ type: '---', label: null }];
		if (row.type === 'include') return menuRows(row.section);
		if (row.i18n) return [{ type: row.type, label: menuLabel(row.i18n) }];
		if (row.type === 'feature') {
			// Some features (the layout rows) get their label from driver code,
			// not from a locale key: they stay placeholders.
			const key = featureDescriptionKey(row.path);
			if (!(key in en) && !(key in fr)) {
				driverBuiltLabels.add(key);
				return [{ type: 'runtime', label: null }];
			}
			return [{ type: 'feature', label: menuLabel(key) }];
		}
		return [{ type: 'runtime', label: null }];
	});
}
const menu = menuManifest.top_level.filter(onWindows).map((row) => {
	if (row.id === '---') return { id: '---' };
	const titleKey = row.i18n ?? MENU_TITLES[row.id];
	if (!titleKey) throw new Error(`No title for top-level menu row ${row.id}`);
	const submenu = MENU_SUBMENUS[row.id];
	return { id: row.id, label: menuLabel(titleKey), children: submenu ? menuRows(submenu) : [] };
});
if (driverBuiltLabels.size > 0) {
	console.warn(`prepare: menu rows labelled by driver code: ${driverBuiltLabels.size}`);
}
if (missingMenuKeys.size > 0) {
	console.warn(
		`prepare: menu keys missing from en.json (shown in French): ${[...missingMenuKeys].join(', ')}`
	);
}

// ======= Wrap-selection symbols (shared catalogue) =======
const wrapCatalogue = JSON.parse(
	readFileSync(join(SHARED_ROOT, 'keyboard/data/wrap_symbols/wrap_symbols.json'), 'utf-8')
);
const wrapSymbols = {
	label: t('shortcuts.label_wrap_text'),
	groups: wrapCatalogue.groups.map((g) => ({ label: t(g.i18n), pairs: g.pairs }))
};
// ======= Best-of abbreviations (the site's showcase list) =======
// The ★ replacements the site lists, family by family. Outputs come from the driver files; an entry the driver
// no longer ships is left out and reported, since the list belongs to the site.
const bestOfTriggers = [
	...new Set(
		site.families
			.filter(({ category }) => category === 'magickey')
			.flatMap(({ sections }) => sections)
			.flatMap(({ entries }) => entries.map(([trigger]) => trigger))
	)
];
const bestOfMissing = bestOfTriggers.filter((trigger) => !index.has(trigger));
if (bestOfMissing.length > 0) {
	console.warn(`prepare: best-of triggers absent from the driver: ${bestOfMissing.join(', ')}`);
}
const bestOf = bestOfTriggers
	.filter((trigger) => index.has(trigger))
	.map((trigger) => {
		const { output, category } = index.get(trigger);
		const keys = [...trigger].length;
		return { trigger, output, color: colors[category], ratio: [...output].length / keys };
	})
	.sort((a, b) => b.ratio - a.ratio);

// ======= Navigation layer (recommended bindings) =======
const actionLabel = (id) => {
	if (id.startsWith('keystroke:')) return id.slice('keystroke:'.length);
	for (const key of [`sg_actions.${id}`, `layer_actions.${id}`]) if (key in en) return en[key];
	throw new Error(`No English label for navigation action ${id}`);
};
const navLayer = Object.entries(
	readToml(join(SHARED_ROOT, 'layouts/data/layers.recommended.toml')).layers.nav.all
).map(([code, action]) => ({ code, action, label: actionLabel(action) }));

// ======= Recommended Win+letter shortcuts and their macOS twins =======
// [[features.shortcuts]] is an array of tables; its keyboard/keys arrays hang
// off whichever element precedes them, so collect them across elements.
const shortcutTables = readToml(join(SHARED_ROOT, 'settings/data/features/manifest.toml')).features
	.shortcuts;
const shortcutRows = (field) => shortcutTables.flatMap((table) => table[field] ?? []);
// A slot is named by its modifier's role (slot_roles.json): « meta » is Win on
// Windows, « secondary » is Ctrl on macOS.
const recommendedSlots = (role) =>
	shortcutRows('keyboard').filter(
		(slot) =>
			new RegExp(`^${role}_[a-z]$`).test(slot.id) && slot.recommended && slot.recommended !== 'none'
	);
const macSlots = new Map(recommendedSlots('secondary').map((slot) => [slot.id.slice(-1), slot]));
const shortcuts = recommendedSlots('meta')
	.filter((slot) => slot.platforms.includes('ahk'))
	.map((slot) => {
		const letter = slot.id.slice(-1);
		return {
			action: slot.recommended,
			label: t(`sg_actions.${slot.recommended}`),
			windows: `Win + ${letter.toUpperCase()}`,
			// The same letter can run another action on macOS: keep its own label.
			macos: macSlots.has(letter)
				? {
						keys: `Ctrl + ${letter.toUpperCase()}`,
						label: t(`sg_actions.${macSlots.get(letter).recommended}`)
					}
				: null
		};
	});
if (shortcuts.length === 0) throw new Error('No recommended Win + letter shortcut in the manifest');

const data = {
	// The application's names, from manifest/products.json: the film shows the
	// current name, so a product rename needs no edit here.
	product: {
		name: products.name('app', 'display'),
		route: products.name('app', 'route')
	},
	facts: {
		hotstringTotal: site.hotstringTotal,
		hotstringCategories: site.hotstringCategories.map(({ id, count, color }) => ({
			id,
			count,
			color
		})),
		aiModels: site.aiTotalModels,
		aiModelProviders: site.aiTotalProviders,
		apiProviders: site.apiProviders.length,
		locales: site.localesCount,
		actions: { windows: actionsOn('ahk'), macos: actionsOn('hs') },
		gestureSlots,
		llm: site.llmDefaults
	},
	webviews: site.webviews,
	tapHolds,
	windowsActions,
	tapHoldCatalog,
	tapHoldOptions,
	menu,
	wrapSymbols,
	bestOf,
	navLayer,
	shortcuts,
	// The native tooltip's spec (colours, radius, padding, LLM line colours),
	// so the drawn tooltips match the driver's.
	tooltip: readToml(join(SHARED_ROOT, 'core/ui/data/tooltip/constants.toml')),
	hotstrings
};

mkdirSync(dirname(OUTPUT_PATH), { recursive: true });
writeFileSync(OUTPUT_PATH, `${JSON.stringify(data, null, '\t')}\n`);
console.log(
	`prepare: ${Object.keys(hotstrings).length} triggers resolved, ${data.facts.hotstringTotal} hotstrings, ` +
		`${data.facts.aiModels} models, ${data.facts.actions.windows}/${data.facts.actions.macos} actions (Windows/macOS), ${data.facts.locales} locales`
);
