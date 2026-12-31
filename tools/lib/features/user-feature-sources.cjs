// tools/lib/features/user-feature-sources.cjs

/**
 * ==============================================================================
 * MODULE: Sources Of The User Features
 * DESCRIPTION:
 * Everything the code and its data already say about what the app does: the
 * settings of the computers and of the phones, the actions, the hotstring
 * families, the modules, the lists a text may count. The user features are
 * read against it, so no text can say something the code does not.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const phonePages = require('../menu/phone-pages.cjs');
const toml = require('smol-toml');
const repoPaths = require('../repo-paths.cjs');
const { fillCatalogue } = require('../product/products.cjs');
const { loadModules } = require('../modules/modules.cjs');
const { readPhoneSources } = require('./phone-network.cjs');
const { loadFeatureModel } = require('../../build/build-features-manifest.js');

/** The driver of each computer system, as the features manifest names it. */
const DRIVERS = Object.freeze({ windows: 'ahk', macos: 'hs', linux: 'linux' });
const PHONES = Object.freeze(['android', 'ios']);
/** Every system, in the order the pages show them. */
const SYSTEMS = Object.freeze([...Object.keys(DRIVERS), ...PHONES]);
/** The settings of the phones, in the module both phones share. */
const TOUCH_SETTINGS = ['features', 'touch-keyboard', 'catalog', 'common'];
/** A row that only code draws, as the pages of the phones and iOS name it. */
const SLOT = 'slot:';

const read = (file) => fs.readFileSync(file, 'utf8');
const readJson = (file) => JSON.parse(read(file));
const readToml = (file) => toml.parse(read(file));
const touch = (...parts) => path.join(repoPaths.abs('packages'), ...TOUCH_SETTINGS, ...parts);

/** The app's texts in some languages, product names filled. */
function locales(languages) {
	return Object.fromEntries(
		languages.map((language) => [
			language,
			fillCatalogue(readJson(repoPaths.abs('i18n', `data/locales/${language}.json`)))
		])
	);
}

/** Every row of the phones' shared pages, by id; a slot by « slot:name ». One that leads to another is no setting. */
function phoneRows() {
	const { pages } = readJson(touch('settings', 'pages.json'));
	const rows = Object.values(pages).flatMap((sections) =>
		sections.flatMap((section) => section.rows)
	);
	const settings = rows.filter(({ type }) => type !== 'link');
	return new Map(settings.map((row) => [phonePages.nameOf(row), row]));
}

/** What the iOS keyboard has of those pages, what it adds, and what it lacks. */
function iosSettings() {
	const { rows: groups, fills } = readToml(repoPaths.abs('ergoptia.ios', 'data', 'settings.toml'));
	// A row without a name takes that of the shared place where it stands.
	const shared = phoneRows();
	const places = new Map(
		Object.entries(fills).flatMap(([slot, ids]) => ids.map((id) => [id, slot]))
	);
	const named = (row) => {
		const label = row.label ?? shared.get(places.get(row.id))?.label;
		return label ? { ...row, label } : row;
	};
	const rows = Object.values(groups)
		.flat()
		.map((row) => [row.id ?? SLOT + row.each, named(row)]);
	const lacks = phonePages.lacks(readJson(touch('settings', 'pages.json')), 'ios');
	return { rows: new Map(rows), lacks };
}

/** The headings of the list of actions, each with the systems of its actions. */
function actionHeadings() {
	const file = repoPaths.abs('ergoptia.shared', 'shortcuts', 'data', 'actions', 'actions.toml');
	const catalogue = readToml(file);
	const found = new Map();
	let heading;
	for (const item of catalogue.sg_order.items) {
		if (item.startsWith('#')) heading = item.replace(/^#+/, '');
		const action = catalogue.sg_actions[item];
		if (!action || action.is_header || heading === undefined) continue;
		const drivers = action.platform === 'all' ? Object.values(DRIVERS) : action.platform.split(',');
		found.set(heading, new Set([...(found.get(heading) ?? []), ...drivers]));
	}
	return found;
}

/** The hotstring families, by the names of their files: the catalog's, then those of the layouts. */
function hotstringFamilies() {
	const root = repoPaths.abs('ergoptia.hotstrings_catalogue');
	const { languages } = readToml(path.join(root, '_index.toml'));
	const named = (folder, prefix) =>
		fs
			.readdirSync(folder)
			.filter((file) => file.endsWith('.toml') && !['_index.toml', 'defaults.toml'].includes(file))
			.map((file) => prefix + path.basename(file, '.toml'));
	return [
		...named(root, ''),
		...languages.order.flatMap((language) => named(path.join(root, language), `${language}_`)),
		...layoutFamilies(named)
	];
}

/** The families a layout of the library brings with it. */
function layoutFamilies(named) {
	const library = repoPaths.abs('layouts.registry');
	return fs
		.readdirSync(library)
		.map((layout) => path.join(library, layout, 'hotstrings'))
		.filter((folder) => fs.existsSync(folder))
		.flatMap((folder) => named(folder, ''));
}

/** Why a system lacks a setting: the kind the parity table gives each reason. */
function reasonKinds() {
	const { reasons } = readToml(
		repoPaths.abs('ergoptia.shared', 'settings', 'data', 'features', 'platform_parity.toml')
	);
	return Object.fromEntries(Object.entries(reasons).map(([key, { kind }]) => [key, kind]));
}

/** What a text may count or name, each list read where it is kept. */
function lists() {
	// Two lists: the languages every system corrects, and those only the phones do.
	const words = [
		path.join('common', 'dictionaries', 'sources.json'),
		path.join('languages', 'words_sources.json')
	].flatMap(
		(file) => readJson(path.join(repoPaths.abs('dictionary.package'), 'catalog', file)).dictionaries
	);
	const interfaces = fs
		.readdirSync(repoPaths.abs('i18n', 'data/locales'))
		.filter((file) => /^[a-z]{2}\.json$/.test(file));
	return {
		emoji_styles: readJson(touch(path.join('emoji', 'styles.json'))).sets.map(({ id }) => id),
		interface_languages: interfaces.map((file) => path.basename(file, '.json')),
		word_languages: [...new Set(words.map(({ language }) => language))],
		shapes: readJson(touch('shapes.json')).keyboards.map(({ id }) => id)
	};
}

/**
 * Reads everything once.
 * @param {string[]} languages The languages the features are described in.
 * @returns {object} The settings, actions, families, modules, texts and lists.
 */
function readSources(languages) {
	const { features } = loadFeatureModel();
	return {
		settings: new Map(features.map((feature) => [feature.path, feature])),
		network: readPhoneSources(),
		phone: phoneRows(),
		phoneWords: readJson(touch('settings', 'en.json')).rows,
		ios: iosSettings(),
		actions: actionHeadings(),
		families: hotstringFamilies(),
		kinds: reasonKinds(),
		modules: loadModules(),
		locales: locales(languages),
		lists: lists()
	};
}

module.exports = Object.freeze({ DRIVERS, PHONES, SLOT, SYSTEMS, readSources });
