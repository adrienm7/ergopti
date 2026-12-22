// tools/codegen/codegen-site-content.cjs

/**
 * ==============================================================================
 * MODULE: Site Content Model Generator
 * DESCRIPTION:
 * Writes the website's content model, apps/site/src/web/content/data/_generated/
 * site_content.json: every package and app of the module registry (its
 * README, changelog, public API and platforms), every settings module of the
 * feature manifest with its defaults, the action catalogue with each OS's
 * availability and reason, the hotstring families, the layout registry, the
 * compared products of every competitors.json, the product names and the
 * feature counts. The site renders this file; nothing
 * on a page is typed a second time.
 *
 * FEATURES & RATIONALE:
 * 1. One source each: the module registry (tools/lib/modules.cjs), the feature
 *    model (build-features-manifest.js), the action inventory
 *    (codegen-feature-inventory.cjs), the hotstring catalogue the Comparer
 *    reads, the layout index and manifest/products.json. English labels come
 *    from the app's English locale, product placeholders filled.
 * 2. Deterministic: tracked files only, sorted where the source has no order,
 *    no date and no git history (codegen-site-history.cjs owns those), so the
 *    drift gate can compare the committed file with a fresh run.
 * 3. Fail fast: a package without README, a settings row on an unknown OS, a
 *    restricted action without its reason or an API it cannot read stops the
 *    build; a missing English label stays an explicit null, counted in
 *    `gaps`, never a made-up text.
 *
 * USAGE:
 *   node tools/codegen/codegen-site-content.cjs          write the model
 *   node tools/codegen/codegen-site-content.cjs --check  fail when it is stale
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const repoPaths = require('../lib/repo-paths.cjs');
const products = require('../lib/products.cjs');
const competitors = require('../lib/competitors.cjs');
const { loadModules } = require('../lib/modules.cjs');
const { gitPaths } = require('../lib/git-paths.cjs');
const { loadInventory } = require('../test/lib/js-feature-inventory.cjs');
const { loadFeatureModel } = require('../build/build-features-manifest.js');
const { withSectionReasons } = require('./codegen-feature-inventory.cjs');
const extract = require('../lib/site-content.cjs');
const platformParity = require('./codegen-platform-parity.cjs');

const ROOT = repoPaths.REPO_ROOT;

/** The model this generator writes. */
const OUTPUT = repoPaths.rel('site', 'content/data/_generated/site_content.json');

/** The schema version of the model; bump it on a breaking change of its shape. */
const SCHEMA_VERSION = 1;

/** The feature manifest's driver ids, by OS. */
const OS = Object.freeze({ windows: 'ahk', macos: 'hs', linux: 'linux' });

/** How many entries of each hotstring section the model quotes as examples. */
const HOTSTRING_EXAMPLES = 6;

// ================================
// ======= 1/ Shared readers =======
// ================================

/**
 * Reads a repository file.
 * @param {string} rel Its repository-relative path.
 * @returns {string|null} The text, null when the file does not exist.
 */
function readRepo(rel) {
	const file = path.join(ROOT, rel);
	return fs.existsSync(file) && fs.statSync(file).isFile() ? fs.readFileSync(file, 'utf8') : null;
}

/**
 * Reads a repository JSON file.
 * @param {string} rel Its path.
 * @returns {any} The parsed value.
 * @throws {Error} When the file is missing.
 */
function readJson(rel) {
	const text = readRepo(rel);
	if (text === null) throw new Error(`${rel}: missing`);
	return JSON.parse(text);
}

/**
 * The English catalogue of the app, product placeholders filled.
 * @returns {Record<string, string>} The labels by key.
 */
function englishLocale() {
	return products.fillCatalogue(readJson(repoPaths.rel('i18n', 'data/locales/en.json')));
}

/**
 * The tracked files of the repository, as Git lists them.
 * @returns {string[]} Repository-relative paths, sorted.
 */
function trackedFiles() {
	return gitPaths(ROOT, ['ls-files', '-z']).sort();
}

/**
 * Availability per OS from a list of driver ids, with the reason of each absent OS.
 * @param {string[]} drivers The driver ids (ahk, hs, linux).
 * @param {string|null} reasonKey The locale key of the reason.
 * @param {Record<string, string>} en The English catalogue.
 * @param {string} where The row, for errors and gaps.
 * @param {string[]} gaps Collects the rows restricted without an English reason.
 * @returns {Record<string, {available: boolean, reason: string|null}>} By OS.
 * @throws {Error} On an unknown driver.
 */
function availability(drivers, reasonKey, en, where, gaps) {
	for (const driver of drivers)
		if (!Object.values(OS).includes(driver)) throw new Error(`${where}: unknown driver ${driver}`);
	const out = {};
	for (const [os, driver] of Object.entries(OS)) {
		const available = drivers.includes(driver);
		const reason =
			!available && reasonKey && typeof en[reasonKey] === 'string' ? en[reasonKey] : null;
		// The manifest gate owns the reason rule; the model shows a missing one as a gap.
		if (!available && reason === null) gaps.push(`${where} (${os})`);
		out[os] = { available, reason };
	}
	return out;
}

// ============================
// ======= 2/ Packages =======
// ============================

/**
 * The public API of one module entry, read by its language.
 * @param {string} rel The entry's path.
 * @returns {{style: string, items: object[]}} The API.
 */
function apiOf(rel) {
	if (/\.(c?js|mjs|ts)$/.test(rel)) return extract.jsApi(rel, readRepo);
	if (rel.endsWith('.lua')) return extract.luaApi(readRepo(rel), rel);
	// A data entry (JSON, HTML) exports its content, not functions.
	return { style: 'data', items: [] };
}

/**
 * One module of the registry, as the site presents it.
 * @param {object} module A loadModules() entry.
 * @returns {object} The package or app.
 * @throws {Error} When its README or package.json is missing.
 */
function moduleEntry(module) {
	const readmeRel = `${module.dir}/README.md`;
	const readme = readRepo(readmeRel);
	if (readme === null) throw new Error(`${readmeRel}: missing`);
	const pkg = readJson(`${module.dir}/package.json`);
	const changelogRel = `${module.dir}/CHANGELOG.md`;
	const changelog = readRepo(changelogRel);
	const published = pkg.private !== true;
	const platforms = {};
	for (const [platform, value] of Object.entries(module.platforms))
		platforms[platform] =
			value === true ? { available: true, reason: null } : { available: false, reason: value };
	const parts = extract.readmeParts(readme, readmeRel);
	const entryRel = `${module.dir}/${module.entry}`;
	return {
		name: module.name,
		package_name: pkg.name,
		kind: module.kind,
		group: module.group,
		parent: module.parent,
		dir: module.dir,
		description: module.description,
		version: pkg.version,
		published,
		install: published
			? { npm: `npm install ${pkg.name}`, reason: null }
			: { npm: null, reason: 'Private: not published to npm yet (package.json "private").' },
		platforms,
		entry: entryRel,
		test: module.test,
		where: module.where,
		readme: parts,
		changelog: changelog === null ? [] : extract.changelogReleases(changelog, changelogRel),
		// An app is run, not imported: its entry starts it and exports nothing.
		api: module.kind === 'app' ? { style: 'app', items: [] } : apiOf(entryRel)
	};
}

// =================================
// ======= 3/ Settings modules =======
// =================================

/**
 * Every section of the feature manifest with its settings and defaults.
 * @param {Record<string, string>} en The English catalogue.
 * @returns {{modules: object[], missingLabels: string[], missingReasons: string[]}} The modules,
 *   the label keys with no English text and the rows restricted without a reason.
 */
function settingsModules(en) {
	const model = loadFeatureModel();
	const features = withSectionReasons(model.features, model.manifest.sections);
	const missingLabels = [];
	const missingReasons = [];
	const label = (key) => {
		if (typeof en[key] === 'string') return en[key];
		missingLabels.push(key);
		return null;
	};
	const modules = model.sections.map((section) => ({
		path: section.path,
		label: label(section.description_key),
		label_key: section.description_key,
		platforms: availability(
			section.platforms,
			section.reason_key || null,
			en,
			section.path,
			missingReasons
		),
		subsections: section.subsections,
		settings: features
			.filter((feature) => feature.section === section.path)
			.map((feature) => ({
				path: feature.path,
				id: feature.id,
				family: feature.family,
				type: feature.type || null,
				default: feature.default,
				...(feature.default_per_platform
					? { default_per_platform: feature.default_per_platform }
					: {}),
				recommended: feature.recommended,
				...(feature.enum_values ? { enum_values: feature.enum_values } : {}),
				active_by_default: feature.active_by_default === true,
				label: label(feature.description_key),
				label_key: feature.description_key,
				platforms: availability(
					feature.platforms,
					feature.reason_key || null,
					en,
					feature.path,
					missingReasons
				),
				requires: feature.requires
			}))
	}));
	return { modules, missingLabels, missingReasons };
}

// ===========================
// ======= 4/ Actions =======
// ===========================

/**
 * The action catalogue, from the action inventory the feature inventory writes.
 * @returns {object[]} Each action with its kind, English label and per-OS availability.
 */
function actions() {
	const rows = readJson(repoPaths.rel('site.routes', 'ergoptia/action-inventory.json'));
	return rows.map((row) => {
		const kind = row.path.startsWith('sg_actions.')
			? 'single'
			: row.path.startsWith('ax_actions.')
				? 'axis'
				: `layer_${row.path.split('.')[1]}`;
		const platforms = {};
		for (const os of Object.keys(OS)) {
			const reason = row.reasons[os];
			if (!row.platforms[os] && !reason) throw new Error(`${row.path}: no reason on ${os}`);
			platforms[os] = row.platforms[os]
				? { available: true, reason: null, equivalents: [] }
				: { available: false, reason: reason.en, equivalents: reason.equivalents };
		}
		return { path: row.path, kind, label: row.labels.en, platforms };
	});
}

// ==============================
// ======= 5/ Hotstrings =======
// ==============================

/**
 * The hotstring families and sections a user can enable, with examples.
 * @returns {object} The catalogue summary.
 */
function hotstrings() {
	const rel = repoPaths.rel('analyzer', '_generated/hotstring_catalogue.js');
	const sandbox = {};
	vm.createContext(sandbox);
	vm.runInContext(readRepo(rel), sandbox, { filename: rel });
	const catalogue = JSON.parse(JSON.stringify(sandbox.LAYOUT_HOTSTRING_CATALOGUE));
	const families = new Map();
	for (const section of catalogue.sections) {
		if (!families.has(section.group)) families.set(section.group, []);
		families.get(section.group).push({
			id: section.id,
			section: section.section,
			language: section.language,
			label: section.label.en,
			priority: section.priority,
			count: section.entries.length,
			examples: section.entries
				.slice(0, HOTSTRING_EXAMPLES)
				.map(([trigger, output]) => ({ trigger, output }))
		});
	}
	return {
		source: rel,
		marker: catalogue.marker,
		terminators: catalogue.terminators.map((terminator) => terminator.key),
		total: catalogue.sections.reduce((sum, section) => sum + section.entries.length, 0),
		families: [...families].map(([id, sections]) => ({
			id,
			languages: [...new Set(sections.map((section) => section.language).filter(Boolean))].sort(),
			count: sections.reduce((sum, section) => sum + section.count, 0),
			sections
		}))
	};
}

// ===========================
// ======= 6/ Layouts =======
// ===========================

/**
 * The layout registry: each layout with its variants and layers.
 * @returns {object[]} The layouts.
 */
function layouts() {
	const indexRel = repoPaths.rel('layouts.registry', 'index.json');
	const index = readJson(indexRel);
	const analysis = layoutLibrary();
	return index.layouts.map((layout) => {
		const analysed = analysis.get(layout.id);
		if (!analysed) throw new Error(`${indexRel}: ${layout.id} is not in the analyzer library`);
		const levels = [0, 1, 2, 3].filter((level) =>
			Object.values(analysed.rows).some((cell) => cell[level] !== null && cell[level] !== undefined)
		);
		return {
			id: layout.id,
			name: layout.name,
			family: layout.family,
			version: layout.version,
			author: layout.author,
			licence: layout.licence,
			homepage: layout.homepage,
			languages: layout.languages,
			variants: layout.variants,
			platforms: layout.platforms,
			keycode_convention: layout.keycode_convention,
			layers: levels.map((level) => analysis.layerIds[level]),
			dead_keys: Object.keys(analysed.dead || {}).length,
			keys: Object.keys(analysed.rows).length
		};
	});
}

/**
 * The analyzer's layout library, by id, loaded as the Comparer loads it.
 * @returns {Map<string, object> & {layerIds: string[]}} The layouts.
 */
function layoutLibrary() {
	const sandbox = {};
	vm.createContext(sandbox);
	for (const rel of [
		repoPaths.rel('analyzer', '_generated/analysis_data.js'),
		repoPaths.rel('analyzer', 'src/common/analysis_engine.js')
	])
		vm.runInContext(readRepo(rel), sandbox, { filename: rel });
	const engine = vm.runInContext('LAYOUT_ANALYSIS', sandbox);
	const library = new Map(engine.libraryLayouts().map((layout) => [layout.id, layout]));
	library.layerIds = [...engine.LAYER_IDS];
	return library;
}

// =================================
// ======= 7/ Platform status =======
// =================================

/**
 * The release status of the app on each OS (the badge beside an OS still short
 * of the others) and that OS's real parity gaps the badge links to.
 * @param {Record<string, string>} en The English catalogue.
 * @returns {Record<string, {status: string|null, gaps: object[]}>} By OS.
 * @throws {Error} On a status for an unknown OS or a gap without its English reason.
 */
function platformStatus(en) {
	const { table, parity } = platformParity.build();
	const declared = parity.platform_status || {};
	for (const os of Object.keys(declared))
		if (!Object.hasOwn(OS, os))
			throw new Error(`platform_parity.toml: platform_status.${os} is no OS`);
	const out = {};
	for (const os of Object.keys(OS)) {
		const status = declared[os] ? declared[os].status : null;
		if (status !== null && (typeof status !== 'string' || !status))
			throw new Error(`platform_parity.toml: platform_status.${os}.status must be a text`);
		// A real gap: possible on that OS but not delivered (kind not_yet), or
		// declared supported while no code of that driver reads it (unowned).
		const gaps = table
			.filter((row) => {
				const cell = row.cells[os];
				const kind = cell.reason_key ? parity.reasons[cell.reason_key]?.kind : null;
				return (
					(cell.status !== 'supported' && kind === 'not_yet') ||
					Boolean(parity.unowned?.[os]?.[row.path])
				);
			})
			.map((row) => {
				const reasonKey = row.cells[os].reason_key;
				if (reasonKey && typeof en[reasonKey] !== 'string')
					throw new Error(`${row.path}: no English text for ${reasonKey}`);
				return {
					kind: row.kind,
					path: row.path,
					label: typeof en[row.label_key] === 'string' ? en[row.label_key] : null,
					status: row.cells[os].status,
					reason: reasonKey ? en[reasonKey] : null,
					finding: parity.unowned?.[os]?.[row.path]?.finding || null
				};
			});
		out[os] = { status, gaps };
	}
	return out;
}

// ==========================
// ======= 8/ Counts =======
// ==========================

/**
 * The feature counts the site quotes.
 * @param {object} parts The other parts of the model.
 * @returns {object} The counts.
 */
function counts({ modules, actionRows, hotstringSummary, layoutRows }) {
	const files = trackedFiles();
	const countFiles = (prefix, pattern) =>
		files.filter((file) => file.startsWith(prefix) && pattern.test(path.posix.basename(file)))
			.length;
	const ergoptia = repoPaths.rel('ergoptia');
	const locales = files.filter((file) =>
		new RegExp(`^${repoPaths.rel('i18n', 'data/locales')}/[a-z]{2}(-[A-Za-z]+)?\\.json$`).test(file)
	);
	const settings = modules.flatMap((module) => module.settings);
	const perOs = (rows) =>
		Object.fromEntries(
			Object.keys(OS).map((os) => [os, rows.filter((row) => row.platforms[os].available).length])
		);
	return {
		hotstrings: hotstringSummary.total,
		hotstring_sections: hotstringSummary.families.reduce(
			(sum, family) => sum + family.sections.length,
			0
		),
		hotstring_families: hotstringSummary.families.length,
		actions: actionRows.length,
		actions_per_os: perOs(actionRows),
		settings: settings.length,
		settings_per_os: perOs(settings),
		settings_modules: modules.length,
		layouts: layoutRows.length,
		ui_languages: locales.map((file) => path.posix.basename(file, '.json')).sort(),
		hotstring_languages: [
			...new Set(hotstringSummary.families.flatMap((family) => family.languages))
		].sort(),
		tests: {
			js_checks: loadInventory(ROOT).checks.length,
			windows_ahk_files: countFiles(`${ergoptia}/windows/tests/`, /^test_.*\.ahk$/),
			macos_lua_files: countFiles(`${ergoptia}/macos/tests/`, /^test_.*\.lua$/),
			linux_lua_files: countFiles(`${ergoptia}/linux/tests/`, /^test_.*\.lua$/),
			shared_lua_files: countFiles(`${ergoptia}/_shared/tests/`, /^test_.*\.lua$/)
		}
	};
}

// ==========================
// ======= 9/ Output =======
// ==========================

/**
 * Builds the whole model.
 * @returns {object} The model.
 */
function buildModel() {
	const en = englishLocale();
	const registry = loadModules();
	const all = registry.map(moduleEntry).sort((a, b) => a.dir.localeCompare(b.dir));
	const { modules, missingLabels, missingReasons } = settingsModules(en);
	const actionRows = actions();
	const hotstringSummary = hotstrings();
	const layoutRows = layouts();
	const productNames = Object.fromEntries(
		Object.entries(readJson(products.MANIFEST_REL).products).map(([id, product]) => [
			id,
			product.current
		])
	);
	return {
		schema_version: SCHEMA_VERSION,
		generator: 'tools/codegen/codegen-site-content.cjs',
		locale: 'en',
		products: productNames,
		packages: all.filter((entry) => entry.kind === 'package'),
		apps: all.filter((entry) => entry.kind === 'app'),
		modules,
		actions: actionRows,
		hotstrings: hotstringSummary,
		layouts: layoutRows,
		platforms: platformStatus(en),
		comparisons: competitors.siteProducts(competitors.loadCompetitors()),
		counts: counts({ modules, actionRows, hotstringSummary, layoutRows }),
		gaps: {
			missing_english_labels: [...new Set(missingLabels)].sort(),
			missing_platform_reasons: [...new Set(missingReasons)].sort()
		}
	};
}

/**
 * The model's file text.
 * @returns {string} Tab-indented JSON with a final newline.
 */
function render() {
	return `${JSON.stringify(buildModel(), null, '\t')}\n`;
}

if (require.main === module) {
	const text = render();
	const file = path.join(ROOT, OUTPUT);
	if (process.argv.includes('--check')) {
		if (!fs.existsSync(file) || fs.readFileSync(file, 'utf8') !== text) {
			console.error(`${OUTPUT} is stale; run node tools/codegen/codegen-site-content.cjs`);
			process.exit(1);
		}
	} else {
		fs.mkdirSync(path.dirname(file), { recursive: true });
		fs.writeFileSync(file, text);
	}
}

module.exports = Object.freeze({ OUTPUT, SCHEMA_VERSION, buildModel, render });
