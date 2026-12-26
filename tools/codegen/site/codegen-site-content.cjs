// tools/codegen/site/codegen-site-content.cjs

/**
 * ==============================================================================
 * MODULE: Site Content Model Generator
 * DESCRIPTION:
 * Writes the website's content model, {site}/content/data/_generated/
 * site_content.json: every package and app of the module registry (its
 * README, changelog, public API and platforms), every settings module of the
 * feature manifest with its defaults, the action catalogue with each OS's
 * availability and reason, the hotstring families, the layout registry, the
 * compared products of every competitors.json, the product names and the
 * feature counts. The site renders this file; nothing
 * on a page is typed a second time.
 *
 * FEATURES & RATIONALE:
 * 1. One source each: the module registry ({tools.lib}/modules/modules.cjs), the feature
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
 *   node {tools.codegen}/site/codegen-site-content.cjs          write the model
 *   node {tools.codegen}/site/codegen-site-content.cjs --check  fail when it is stale
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../../lib/repo-paths.cjs');
const { writeOrCheck } = require('../../lib/host/generated-file.cjs');
const products = require('../../lib/product/products.cjs');
const competitors = require('../../lib/site/competitors/competitors.cjs');
const { siteOurs, siteProducts } = require('../../lib/site/competitors/competitors-site.cjs');
const translation = require('../../lib/site/competitors/competitors-translation.cjs');
const { translatedReadme } = require('../../lib/modules/readme-translation.cjs');
const { loadModules } = require('../../lib/modules/modules.cjs');
const { gitPaths } = require('../../lib/host/git-paths.cjs');
const { loadInventory } = require('../../test/lib/js-feature-inventory.cjs');
const { loadFeatureModel } = require('../../build/generators/build-features-manifest.js');
const {
	project,
	readSources,
	withSectionReasons
} = require('../settings/codegen-feature-inventory.cjs');
const extract = require('../../lib/site/site-content.cjs');
const { jsApi } = require('../../lib/site/site-js-api.cjs');
const { hotstrings, layouts } = require('../../lib/site/site-analyzer-data.cjs');
const platformParity = require('../settings/codegen-platform-parity.cjs');

const ROOT = repoPaths.REPO_ROOT;

/** This generator, as its output and its messages name it. */
const SCRIPT = repoPaths.rel('tools.codegen', 'site', path.basename(__filename));

/** The model this generator writes. */
const OUTPUT = repoPaths.rel('site', 'content/data/_generated/site_content.json');

/** The schema version of the model; bump it on a breaking change of its shape. */
const SCHEMA_VERSION = 1;

/** The feature manifest's driver ids, by OS. */
const OS = Object.freeze({ windows: 'ahk', macos: 'hs', linux: 'linux' });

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
	if (/\.(c?js|mjs|ts)$/.test(rel)) return jsApi(rel, readRepo);
	if (rel.endsWith('.lua')) return extract.luaApi(readRepo(rel), rel);
	// A data entry (JSON, HTML) exports its content, not functions.
	return { style: 'data', items: [] };
}

/**
 * The README of a package in the other languages of the site.
 * @param {string} dir The package's folder.
 * @param {object} english The parts of its README.md.
 * @param {{files: object[], byId: Map<string, object>, texts: object}} compared The products
 *   compared, whose section nobody writes.
 * @returns {Record<string, {description: string, sections: object[]}>} The words by language.
 * @throws {Error} When a package has none.
 */
function readmeTranslations(dir, english, { files, byId, texts }) {
	const file = files.find((entry) => entry.dir === dir);
	return Object.fromEntries(
		translation.LANGUAGES.map((language) => {
			const rel = `${dir}/README.${language}.md`;
			const text = readRepo(rel);
			if (text === null) throw new Error(`${rel}: missing; the site shows every package in it`);
			const { description, sections } = translatedReadme(english, text, rel);
			if (file) sections.push(translation.translatedSection(file, byId, language, texts[language]));
			return [language, { description, sections }];
		})
	);
}

/**
 * One module of the registry, as the site presents it.
 * @param {object} module A loadModules() entry.
 * @param {object} compared The products compared, for readmeTranslations().
 * @returns {object} The package or app.
 * @throws {Error} When its README or package.json is missing.
 */
function moduleEntry(module, compared) {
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
		...(module.kind === 'package' && {
			translations: readmeTranslations(module.dir, parts, compared)
		}),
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
 * The action catalogue, from the rows of the feature inventory.
 * @returns {object[]} Each action with its kind, English label and per-OS availability.
 */
function actions() {
	return project(...readSources()).actions.map((row) => {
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

// =================================
// ======= 5/ Platform status =======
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
// ======= 6/ Counts =======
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
			windows_ahk_files: countFiles(
				`${repoPaths.rel('ergoptia.windows')}/tests/`,
				/^test_.*\.ahk$/
			),
			macos_lua_files: countFiles(`${repoPaths.rel('ergoptia.macos')}/tests/`, /^test_.*\.lua$/),
			linux_lua_files: countFiles(`${repoPaths.rel('ergoptia.linux')}/tests/`, /^test_.*\.lua$/),
			shared_lua_files: countFiles(`${repoPaths.rel('ergoptia.shared')}/tests/`, /^test_.*\.lua$/)
		}
	};
}

// ==========================
// ======= 7/ Output =======
// ==========================

/**
 * Builds the whole model.
 * @returns {object} The model.
 */
function buildModel() {
	const en = englishLocale();
	const registry = loadModules();
	const files = competitors.loadCompetitors();
	const texts = translation.loadTranslations(files);
	const compared = { files, byId: competitors.products(files), texts };
	const all = registry
		.map((module) => moduleEntry(module, compared))
		.sort((a, b) => a.dir.localeCompare(b.dir));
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
		generator: SCRIPT,
		locale: 'en',
		products: productNames,
		packages: all.filter((entry) => entry.kind === 'package'),
		apps: all.filter((entry) => entry.kind === 'app'),
		recipes: extract.recipes(repoPaths.rel('docs', 'howto'), readRepo),
		modules,
		actions: actionRows,
		hotstrings: hotstringSummary,
		layouts: layoutRows,
		platforms: platformStatus(en),
		comparisons: siteProducts(files),
		comparison_ours: siteOurs(files),
		comparison_translations: texts,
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

if (require.main === module) writeOrCheck({ output: OUTPUT, script: SCRIPT, render });

module.exports = Object.freeze({ OUTPUT, SCHEMA_VERSION, buildModel, render });
