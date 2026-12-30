// tools/test/test-i18n-product-placeholders.cjs

/**
 * ==============================================================================
 * MODULE: Product Names Are Placeholders In User Texts
 * DESCRIPTION:
 * A product name is never typed in a translation (maintainer decision
 * 2026-12-17: a name is not translated). A locale value names a product with
 * a `{@name}` placeholder of manifest/products.json `text_placeholders`, and
 * every catalogue reader fills it from the generated names, so renaming a
 * product in the manifest renames it in every window title, menu, dialog and
 * translation with no other edit (the product rename drill).
 *
 * ROOT CAUSE ENCODED:
 * After the 1.2.0 rename the catalogues still typed the old names in about a
 * hundred texts per locale, the Linux tray header said « Ergopti » next to an
 * application-named paused caption, and each later rename meant editing 21
 * files by hand.
 *
 * WHAT THIS GUARDS:
 * 1. No locale value types a current or former product name or file stem.
 * 2. Every `{@name}` placeholder is one the manifest defines.
 * 3. Every source that reads a catalogue file fills the placeholders (or is
 *    listed below with the reason it only passes the folder along).
 * 4. No user-facing call (a dialog, a notification, a window title) built in
 *    driver code types a product name: it reads the generated names.
 *
 * 5. With --expect-app NAME (the product rename drill), every filled catalogue
 *    names the application NAME in its tray header and never its former name.
 *
 * USAGE: node test-i18n-product-placeholders.cjs [--self-test | --expect-app NAME]
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const products = require('../lib/product/products.cjs');
const { gitPaths } = require('../lib/host/git-paths.cjs');

const ROOT = repoPaths.REPO_ROOT;
// {APP.x} below reads as the application's path id, derived so its name stays out.
const APP = repoPaths.APP_ID;
const appIds = (template) => template.replace(/\{APP(?=[.}])/g, `{${APP}`);
const LOCALES = repoPaths.abs(`${APP}.shared`, 'core', 'i18n', 'data', 'locales');
const APP_ROOT = repoPaths.rel(APP);

// ──────────────────────────────────────────────────────────────────────────────
// Typed names
// ──────────────────────────────────────────────────────────────────────────────

/**
 * Every product name a text could type: current and former display names,
 * the layout variant and the file stems, longest first.
 * @param {object} [manifest]
 * @returns {string[]}
 */
function typedNames(manifest = products.manifest) {
	const names = new Set();
	for (const product of Object.values(manifest.products))
		for (const values of [product.current, ...product.former.filter((entry) => !entry.folder_only)])
			for (const field of ['display', 'display_plus', 'file_stem', 'asset_stem'])
				if (typeof values[field] === 'string') names.add(values[field]);
	return [...names].sort((a, b) => b.length - a.length);
}

const esc = (s) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
// A typed name, case-sensitive: the lower-case slugs in a domain (ergopti.fr),
// a command or a file name are identifiers, not names a reader sees.
const TYPED = new RegExp(typedNames().map(esc).join('|'), 'g');

/**
 * Problems of one catalogue.
 * @param {string} file Locale file name.
 * @param {Record<string, unknown>} catalogue Parsed catalogue.
 * @param {Record<string, string>} known Placeholder names.
 * @returns {string[]}
 */
function catalogueProblems(file, catalogue, known) {
	const out = [];
	for (const [key, value] of Object.entries(catalogue)) {
		if (typeof value !== 'string') continue;
		for (const m of value.matchAll(TYPED))
			out.push(
				`${file} ${key}: types the product name « ${m[0]} »; write its {@name} placeholder.`
			);
		for (const m of value.matchAll(products.PLACEHOLDER))
			if (!Object.hasOwn(known, m[1]))
				out.push(`${file} ${key}: ${m[0]} is not a text placeholder of manifest/products.json.`);
	}
	return out;
}

/**
 * Problems of one filled catalogue after a rename to `expected`: the tray
 * header must show it, and no shown text may keep a former application name.
 * @param {string} file
 * @param {Record<string, unknown>} catalogue Raw catalogue.
 * @param {string} expected The application's new name.
 * @returns {string[]}
 */
function shownNameProblems(file, catalogue, expected) {
	const shown = products.fillCatalogue(catalogue);
	const out = [];
	if (shown['menu.builder.active_brand'] !== expected)
		out.push(
			`${file}: the tray header shows « ${shown['menu.builder.active_brand']} », not « ${expected} ».`
		);
	// A former name another product still carries (the app's first name is also
	// the layout variant's) is that product's, not a leftover.
	const current = new Set(Object.values(products.textPlaceholders()));
	const formers = products.manifest.products.app.former
		.filter((entry) => !entry.folder_only && entry.display && !current.has(entry.display))
		.map((entry) => entry.display);
	for (const [key, value] of Object.entries(shown))
		for (const former of formers)
			if (typeof value === 'string' && value.includes(former) && !value.includes(expected))
				out.push(`${file} ${key}: shows the former name « ${former} ».`);
	return out;
}

// ──────────────────────────────────────────────────────────────────────────────
// Catalogue readers
// ──────────────────────────────────────────────────────────────────────────────

// A source that names the locales folder must fill what it reads, with one of
// these helpers of its language.
const FILLERS =
	/fill_catalogue|ProductNames\.fill|I18nFillProductNames|fillCatalogue|fillText|fillProductNames|fill_product_names|ergopti_product_fill|readLocale\(|core\.i18n\.engine\.core|_I18nLoadLocaleMap/;

// Sources that name the folder without reading a text from it, and why.
const PATH_ONLY = {
	'{APP.linux}/core/i18n/engine/i18n.lua':
		'lists the locale codes; texts go through the shared core',
	'{APP.linux}/core/i18n/engine/locale.lua': 'injects the paths into the shared core, which fills',
	'{APP.macos}/core/i18n/engine/locale.lua': 'injects the paths into the shared core, which fills',
	'{APP.linux}/core/fs/engine/paths.lua': 'probes en.json to find the shared folder',
	'{APP.linux}/core/ui/ui/webkit_host.lua': 'hands the folder to the page, whose i18n.js fills',
	'{APP.macos}/core/ui/ui/builder.lua': 'hands the folder to the page, whose i18n.js fills',
	'{APP.linux}/apps/ui/bundled_apps.lua':
		'hands the folder to the app, which reads through apps/strings.lua',
	'{APP.linux}/apps/cloner.lua': 'reads through apps/strings.lua',
	'{APP.linux}/apps/encryptor.lua': 'reads through apps/strings.lua',
	'{APP.linux}/hotstrings/engine/dynamic/manager.lua': 'names the folder in a comment',
	'{APP.linux}/install/launch.sh': 'reads the generated shell messages, filled by their codegen',
	'{APP.linux}/install/ownership_schema.sh': 'lists the shipped files',
	'{APP.linux}/install/start_at_login.sh':
		'reads the generated shell messages, filled by their codegen',
	'{APP.linux}/uninstall.sh': 'reads the generated shell messages, filled by their codegen',
	'{APP.macos}/apps/ui/menu/apps.lua': 'hands the folder to the bundled apps, which fill',
	'{APP.shared}/ui/layout_editor/editor_page.js': 'names the folder in a comment',
	'{APP.shared}/ui/metrics_apps/helpers.js': 'reads the store i18n.js filled',
	'{APP.windows}/ai/engine/ollama/webview.ahk': 'hands the folder to the page, whose i18n.js fills',
	'{APP.windows}/ai/ui/model_browser/init.ahk': 'hands the folder to the page, whose i18n.js fills',
	'{APP.windows}/ai/ui/prompt_editor/init.ahk': 'hands the folder to the page, whose i18n.js fills',
	'{APP.windows}/apps/bundled_apps.ahk': 'hands the folder to apps/strings.ahk, which fills',
	'{APP.windows}/apps/ui/menu/apps.ahk': 'hands the folder to the bundled app',
	'{APP.windows}/core/i18n/engine/i18n.ahk': 'lists the locale codes; texts go through locale.ahk',
	'{APP.windows}/core/ui/engine/webview/utils.ahk':
		'hands the folder to the page, whose i18n.js fills',
	'{APP.windows}/diagnostics/ui/error_dialog.ahk':
		'hands the folder to the page, whose i18n.js fills',
	'{APP.windows}/hotstrings/ui/hotstrings_config_window/webview.ahk':
		'hands the folder to the page',
	'{APP.windows}/hotstrings/ui/personal_toml_editor_webview.ahk': 'hands the folder to the page',
	'{APP.windows}/metrics/engine/view/webview.ahk':
		'hands the folder to the page, whose i18n.js fills',
	'{APP.windows}/shortcuts/engine/workflows/editor_host.ahk': 'hands the folder to the page',
	'{APP.windows}/shortcuts/ui/action_picker_webview.ahk': 'hands the folder to the page',
	'{APP.windows}/updater/engine/changelog.ahk': 'hands the folder to the page, whose i18n.js fills',
	'{APP.windows}/updater/ui/changelog/init.ahk':
		'hands the folder to the page, whose i18n.js fills',
	'{APP.windows}/updater/ui/update_check.ahk': 'hands the folder to the page, whose i18n.js fills',
	[`${repoPaths.rel('tools.build')}/linux/add-linux-legacy-update-probes.sh`]:
		'copies the folder into a package',
	[`${repoPaths.rel('tools.build')}/linux/appimage/build-linux-appimage.sh`]:
		'copies the folder into a package',
	[`${repoPaths.rel('tools.build')}/linux/build-linux-driver.sh`]:
		'copies the folder into a package',
	[`${repoPaths.rel('tools.build')}/generators/gen-metrics-category-aliases.cjs`]:
		'reads keys, not texts',
	[`${repoPaths.rel('tools.build')}/generators/generators.cjs`]:
		'declares the folder as a generator input',
	[`${repoPaths.rel('tools.codegen')}/menu/codegen-linux-menu-icons.cjs`]:
		'reads the flags, not texts',
	[`${repoPaths.rel('tools')}/diagnostics/macos/windows/macos_metrics_apps_page.py`]:
		'hands the folder to the page',
	[`${repoPaths.rel('tools.lib')}/menu/menu-native-startup-binding.cjs`]:
		'checks the generator source; codegen-startup-tray fills',
	[`${repoPaths.rel('tools.lib')}/paths.py`]: 'resolves the folder',
	[`${repoPaths.rel('tools.lint')}/audit-gui-titles.cjs`]: 'checks keys, not shown texts',
	[`${repoPaths.rel('tools.lint')}/audit-translations.cjs`]:
		'compares the catalogues, placeholders included',
	[`${repoPaths.rel('tools')}/locale/check_locales.py`]:
		'compares the catalogues, placeholders included',
	[`${repoPaths.rel('tools')}/locale/check_locales_cases_test.py`]:
		'runs the key comparison over made-up catalogues',
	[`${repoPaths.rel('tools')}/locale/fix_locale_control_chars.py`]:
		'repairs raw bytes, placeholders untouched',
	[`${repoPaths.rel('tools')}/locale/fix_locale_control_chars_mutation_test.py`]:
		'runs the repair over made-up catalogues',
	[`${repoPaths.rel('tools')}/locale/inject-locales.cjs`]: 'writes catalogue entries',
	[`${repoPaths.rel('tools')}/locale/translate_radio_labels.ps1`]: 'writes catalogue entries',
	[`${repoPaths.rel('tools')}/locale/translate_welcome_keys.ps1`]: 'writes catalogue entries',
	[`${repoPaths.rel('tools')}/locale/update_locales_onboarding.ps1`]: 'writes catalogue entries',
	[`${repoPaths.rel('tools')}/locale/update_onboarding_style.ps1`]: 'writes catalogue entries'
};

// Where the shipped and build sources live; tests, history and generated
// outputs are not readers.
const READER_SCOPE = new RegExp(
	`^(?:${esc(APP_ROOT)}/|src/|${repoPaths.rel('tools')}/|${repoPaths.rel('packages')}/)`
);
const NOT_READER = new RegExp(
	String.raw`(?:^|/)(?:[Tt]ests?|_generated|old)/|^${repoPaths.expand('{tools}')}/(?:test|audit)/|\.(?:md|json|tsv|msg|txt)$|^${repoPaths.expand('{tools.lint}')}/.*baseline`
);
// The folder is spelled literally, segment by segment ('i18n', 'data',
// 'locales'), or derived from its manifest id i18n as
// rel('i18n', 'data/locales/en.json') or join(rel('i18n'), 'data', 'locales').
const NAMES_FOLDER =
	/i18n\}?[/\\]+data[/\\]+locales|["']i18n["']\s*\)?\s*,\s*["']data(?:[/\\]+|["']\s*,\s*["'])locales|LOCALES_DIR|locales_dir|LocalesDir/;
// A package source the app reads through a module mount (restructure plan
// section 9.12) is the same file as its mount, so it takes its mount's entry.
const MOUNT_OF = new Map(
	require('../build/mounts/build-module-mounts.cjs')
		.mountFiles()
		.map((file) => [file.source, file.mount])
);

/**
 * Readers of the catalogues that fill nothing and are not path-only.
 * @param {string[]} files Repository-relative tracked files.
 * @param {(rel: string) => string} read
 * @returns {{unfilled: string[], stale: string[]}}
 */
function readerProblems(files, read) {
	const pathOnly = new Set(Object.keys(PATH_ONLY).map((p) => repoPaths.expand(appIds(p))));
	const unfilled = [];
	const seen = new Set();
	for (const rel of files) {
		if (!READER_SCOPE.test(rel) || NOT_READER.test(rel)) continue;
		const text = read(rel);
		if (text === null || !NAMES_FOLDER.test(text)) continue;
		seen.add(rel);
		if (FILLERS.test(text) || pathOnly.has(rel) || pathOnly.has(MOUNT_OF.get(rel))) continue;
		unfilled.push(rel);
	}
	const stale = [...pathOnly].filter((rel) => !seen.has(rel));
	return { unfilled, stale };
}

// ──────────────────────────────────────────────────────────────────────────────
// User-facing calls in code
// ──────────────────────────────────────────────────────────────────────────────

const UI_CALL =
	/(?:MsgBox|TrayTip|ToolTip|Gui\(|\.Title\b|hs\.alert|hs\.notify|hs\.dialog|notify-send|zenity|kdialog|display dialog|display notification|messageText|informativeText|window_title|setTitle)/;
const CODE_FILE = /\.(?:ahk|lua|js|swift|py|sh|applescript)$/;

/**
 * Lines of driver code that type a product name in a user-facing call.
 * @param {string[]} files
 * @param {(rel: string) => string} read
 * @returns {string[]}
 */
function uiCallProblems(files, read) {
	const literal = new RegExp(`["'\`][^"'\`\\n]*(?:${typedNames().map(esc).join('|')})`);
	const out = [];
	for (const rel of files) {
		if (!rel.startsWith(`${APP_ROOT}/`) || !CODE_FILE.test(rel) || NOT_READER.test(rel)) continue;
		const text = read(rel);
		if (text === null) continue;
		text.split('\n').forEach((line, index) => {
			const code = line.replace(/^\s*(?:;|--|\/\/|#).*$/, '');
			if (UI_CALL.test(code) && literal.test(code))
				out.push(
					`${rel}:${index + 1}: types a product name in a user-facing call; read the generated product names.`
				);
		});
	}
	return out;
}

// ──────────────────────────────────────────────────────────────────────────────
// Self-test and main
// ──────────────────────────────────────────────────────────────────────────────

function selfTest() {
	const known = products.textPlaceholders();
	const app = products.manifest.products.app;
	const former = app.former.find((entry) => !entry.folder_only);
	assert.deepEqual(catalogueProblems('x.json', { a: 'Open {@app} with {@layout}' }, known), []);
	assert.equal(catalogueProblems('x.json', { a: `Open ${app.current.display}` }, known).length, 1);
	assert.equal(catalogueProblems('x.json', { a: `Open ${former.display}` }, known).length, 1);
	assert.equal(catalogueProblems('x.json', { a: 'See {@nope}' }, known).length, 1);
	assert.deepEqual(catalogueProblems('x.json', { a: 'See https://ergopti.fr' }, known), []);
	const reads = {
		[`${APP_ROOT}/x/reader.lua`]: 'io.open(dir .. "/i18n/data/locales/en.json")',
		[`${APP_ROOT}/x/derived.cjs`]: "fs.readFileSync(repoPaths.abs('i18n', 'data/locales/en.json'))",
		[`${APP_ROOT}/x/pieces.cjs`]:
			"read(path.join(ROOT, repoPaths.rel('i18n'), 'data', 'locales', 'en.json'))",
		[`${APP_ROOT}/x/segments.cjs`]: "shared('core', 'i18n', 'data', 'locales', 'en.json')",
		[`${APP_ROOT}/x/filled.lua`]:
			'local c = ProductNames.fill_catalogue(decode(read("i18n/data/locales/en.json")))'
	};
	const found = readerProblems(Object.keys(reads), (rel) => reads[rel]);
	assert.deepEqual(
		found.unfilled.sort(),
		[
			`${APP_ROOT}/x/reader.lua`,
			`${APP_ROOT}/x/derived.cjs`,
			`${APP_ROOT}/x/pieces.cjs`,
			`${APP_ROOT}/x/segments.cjs`
		].sort()
	);
	const ui = { [`${APP_ROOT}/x/a.ahk`]: `MsgBox("x", "${app.current.display} Demo")` };
	assert.equal(uiCallProblems(Object.keys(ui), (rel) => ui[rel]).length, 1);
	console.log('product placeholders self-test: OK');
}

function main() {
	if (process.argv.includes('--self-test')) return selfTest();
	const known = products.textPlaceholders();
	const errors = [];
	let values = 0;
	const expectAt = process.argv.indexOf('--expect-app');
	const expected = expectAt === -1 ? null : process.argv[expectAt + 1];
	if (expectAt !== -1 && !expected) throw new Error('--expect-app needs the application name.');
	for (const file of fs
		.readdirSync(LOCALES)
		.filter((f) => f.endsWith('.json'))
		.sort()) {
		const catalogue = JSON.parse(fs.readFileSync(path.join(LOCALES, file), 'utf8'));
		values += Object.keys(catalogue).length;
		errors.push(...catalogueProblems(file, catalogue, known));
		if (expected) errors.push(...shownNameProblems(file, catalogue, expected));
	}
	const files = gitPaths(ROOT, ['ls-files', '-z']);
	const read = (rel) => {
		try {
			return fs.readFileSync(path.join(ROOT, rel), 'utf8');
		} catch (error) {
			if (error.code === 'ENOENT' || error.code === 'EISDIR') return null;
			throw error;
		}
	};
	const readers = readerProblems(files, read);
	for (const rel of readers.unfilled)
		errors.push(`${rel}: reads the locale catalogues without filling the product placeholders.`);
	for (const rel of readers.stale)
		errors.push(
			`${rel}: listed as a path-only reader but no longer names the locales folder; drop it.`
		);
	errors.push(...uiCallProblems(files, read));
	if (errors.length) {
		console.error(errors.join('\n'));
		console.error(`\n${errors.length} product-name problem(s).`);
		process.exit(1);
	}
	console.log(
		`OK: ${values} locale values name the products through placeholders; every reader fills them.`
	);
}

if (require.main === module) main();

module.exports = {
	typedNames,
	catalogueProblems,
	shownNameProblems,
	readerProblems,
	uiCallProblems
};
