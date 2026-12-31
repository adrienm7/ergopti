// tools/lint/audit-translations.cjs

/**
 * ==============================================================================
 * MODULE: Translation Key Audit
 * DESCRIPTION:
 * Checks the shared localization catalogue against the code in both directions.
 *
 * 1. Missing keys: every static key passed to the translation accessor of the
 *    Windows, macOS and Linux drivers, of the shared Lua modules and of the
 *    shared webviews (`t("key")`, `i18n_safe("key")`, `data-i18n="key"`, ...)
 *    and every `i18n` field of the menu manifest must exist in en.json.
 * 2. Unused keys: a key of en.json that no source file names, neither as a full
 *    string literal nor under a dynamic prefix literal ("group.item."), is dead
 *    weight in 21 catalogues. The keys known to be in that state live in
 *    `audit-translations-unused-baseline.json`; the audit fails when a new key
 *    becomes unused AND when a baseline key is used again or deleted, so the
 *    baseline can only shrink.
 *
 * FEATURES & RATIONALE:
 * 1. Every driver is scanned. The audit used to read Windows and macOS only, so
 *    a missing key in the Linux driver or in a shared webview rendered as a raw
 *    key name in the field and failed no gate.
 * 2. Usage is searched in every text source the repository ships (AutoHotkey,
 *    Lua, JavaScript, HTML, TOML, JSON, AppleScript, shell and Python), not only
 *    the three that call the accessor: the macOS helper applications read their
 *    keys from AppleScript, and treating those as unused would delete live text.
 * 3. A dynamic prefix keeps its whole family alive. A key built at run time
 *    cannot be traced statically, so any literal ending in "." protects the keys
 *    below it; that errs towards keeping a key, never towards deleting one.
 * 4. A manifest row's label key is used. The drivers derive it from the row's
 *    description_key and path (tools/lib/menu/manifest-label-keys.cjs ports that
 *    chain), so it appears in no source; only a coincidental prefix literal
 *    used to keep the folded French autocorrection labels alive.
 *
 * 5. Every function takes the checkout's root, so the tests run it on planted
 *    trees.
 *
 * USAGE:  node tools/lint/audit-translations.cjs [--write-baseline]
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');
const { shared, sharedRel, appPath } = require('../lib/paths.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
const { readManifestLabelRows, resolvedLabelKey } = require('../lib/menu/manifest-label-keys.cjs');

const { REPO_ROOT } = repoPaths;
/** The path, in this checkout or another, of a file named here. */
const at = (root, file) => path.join(root, path.relative(REPO_ROOT, file));
const LOCALE_PATH = shared('core/i18n/data/locales/en.json');
const MANIFEST_PATH = shared('menu/data/menu_manifest.json');
const BASELINE_PATH = repoPaths.abs(
	'tools.lint',
	'baselines/audit-translations-unused-baseline.json'
);
// These name keys without using them. The antivirus surface inventory lists
// each locale row that spells a flagged word as a bundle site.
const NOT_READERS = [
	BASELINE_PATH,
	repoPaths.abs('tools.lint', 'baselines/locale-identical-to-english-allowlist.json'),
	repoPaths.abs('tools.ci', 'security/windows-exe-av-sites.json')
];
// A file this large is data, not a source that names keys.
const LARGEST_SOURCE_BYTES = 3e6;

// Directories that never carry user-facing source.
const SKIPPED_DIRECTORIES = new Set(['node_modules', '.git', '_generated', 'tests', 'vendor']);

// The Windows and macOS call shapes, unchanged: an accessor with one literal.
const CORE_CALL = /\b(t|i18n\.get|locale_mod\.get)\(\s*["']([^"']+)["']\s*\)/g;

// The Linux driver, the shared Lua and the shared webviews add their own
// accessors (`tr`, `i18n_safe`, `I18n.get`, `_t`) and the HTML attributes. The
// literal must be followed by `)` or `,` so a dynamic `t("prefix." .. name)` is
// not read as the key "prefix.".
const EXTENDED_CALL =
	/(?<![A-Za-z0-9_])(?:t|tr|_t|i18n_safe|i18n\.get|I18n\.get|locale_mod\.get)\(\s*["']([A-Za-z0-9_.]+)["']\s*[,)]/g;
const HTML_ATTRIBUTE = /data-i18n(?:-title|-placeholder)?="([A-Za-z0-9_.]+)"/g;

// Every extension a key can be named in. Usage, unlike a call, is never traced
// through a particular accessor.
const USAGE_EXTENSIONS = new Set([
	'.ahk',
	'.lua',
	'.js',
	'.cjs',
	'.mjs',
	'.html',
	'.toml',
	'.json',
	'.py',
	'.applescript',
	'.sh',
	'.swift',
	'.plist',
	'.ps1',
	'.svelte'
]);

// The usage walk skips the catalogues themselves, build output, recorded
// history and the tests (a key that only a test names is not user-facing).
// Names are matched at any depth, so none may name a source folder: the
// field reports live in the repository's /reports/, outside the walked
// roots, while diagnostics/engine/reports/ holds the crash reporters.
const USAGE_SKIPPED = new Set([
	'node_modules',
	'.git',
	'locales',
	'video',
	'build',
	'.claude',
	'.tmp',
	'docs',
	'tests'
]);

/**
 * Lists the files of a tree with one of the given extensions.
 * @param {string} dir Directory to walk; it must exist.
 * @param {string[]} extensions Extensions with their dot.
 * @param {Set<string>} skipped Directory names never entered.
 * @param {string[]} out Accumulator.
 * @returns {string[]} The matching absolute paths.
 */
function walkFiles(dir, extensions, skipped = SKIPPED_DIRECTORIES, out = []) {
	for (const entry of fs.readdirSync(dir)) {
		if (skipped.has(entry)) continue;
		const full = path.join(dir, entry);
		// A link to nothing has no content to read.
		const stat = fs.statSync(full, { throwIfNoEntry: false });
		if (stat?.isDirectory()) walkFiles(full, extensions, skipped, out);
		else if (stat && extensions.includes(path.extname(entry))) out.push(full);
	}
	return out;
}

/**
 * Removes the comments that would be read as calls.
 * @param {string} content File content.
 * @param {string} extension File extension with its dot.
 * @returns {string} The content without comments.
 */
function stripComments(content, extension) {
	if (extension === '.ahk') return content.replace(/;.*$/gm, '').replace(/\/\*[\s\S]*?\*\//g, '');
	if (extension === '.lua')
		return content.replace(/--\[\[[\s\S]*?\]\]/g, '').replace(/--.*$/gm, '');
	if (extension === '.js')
		return content.replace(/\/\*[\s\S]*?\*\//g, '').replace(/(?<!\S)\/\/.*$/gm, '');
	return content;
}

/**
 * Extracts the static keys one source file passes to a translation accessor.
 * @param {string} content File content, BOM removed.
 * @param {string} extension File extension with its dot.
 * @param {boolean} extended Whether the Linux/shared accessor set applies.
 * @returns {string[]} The keys, in order of appearance.
 */
function extractKeys(content, extension, extended) {
	const clean = stripComments(content, extension);
	const patterns = extended ? [EXTENDED_CALL, HTML_ATTRIBUTE] : [CORE_CALL];
	const keys = [];
	for (const pattern of patterns) {
		for (const match of clean.matchAll(pattern)) {
			const key = match.at(-1);
			// Dynamic keys (a format placeholder or a computed family) cannot be audited statically.
			if (key.includes('%') || key.startsWith('category.')) continue;
			keys.push(key);
		}
	}
	return keys;
}

/** Each tree the missing-key direction reads, with its call shapes. */
const SCANNED = [
	{ app: 'windows', extensions: ['.ahk'], extended: false },
	{ app: 'macos', extensions: ['.lua'], extended: false },
	{ app: 'linux', extensions: ['.lua'], extended: true },
	{ app: 'common', extensions: ['.lua', '.js', '.html'], extended: true }
];

/**
 * The files the missing-key direction scans, with the call shapes that apply.
 * @param {string} [root] The checkout.
 * @returns {{file: string, extended: boolean}[]} The scan plan.
 */
function scanPlan(root = REPO_ROOT) {
	return SCANNED.flatMap(({ app, extensions, extended }) => {
		const tree = at(root, appPath(app));
		const files = walkFiles(tree, extensions);
		if (files.length === 0) {
			throw new Error(`audit-translations: no source file under ${path.relative(root, tree)}.`);
		}
		return files.map((file) => ({ file, extended }));
	});
}

/** A JSON file of the checkout, with or without a byte order mark. */
const readJson = (root, file) =>
	JSON.parse(fs.readFileSync(at(root, file), 'utf8').replace(/^\uFEFF/, ''));

/**
 * Loads the English catalogue.
 * @param {string} [root] The checkout.
 * @returns {Set<string>} Its keys.
 */
function loadAvailableKeys(root = REPO_ROOT) {
	return new Set(Object.keys(readJson(root, LOCALE_PATH)));
}

/**
 * Finds the keys the code and the menu manifest use but en.json lacks.
 * @param {Set<string>} available The English keys.
 * @param {string} [root] The checkout.
 * @returns {Map<string, string[]>} Missing key to the files naming it.
 */
function findMissingKeys(available, root = REPO_ROOT) {
	const missing = new Map();
	const note = (key, where) => {
		if (!missing.has(key)) missing.set(key, []);
		missing.get(key).push(where);
	};
	for (const { file, extended } of scanPlan(root)) {
		const content = fs.readFileSync(file, 'utf8');
		for (const key of extractKeys(content, path.extname(file), extended)) {
			if (!available.has(key)) note(key, path.relative(root, file));
		}
	}
	const manifest = readJson(root, MANIFEST_PATH);
	const visit = (node) => {
		if (typeof node === 'object' && node !== null) {
			if (node.i18n && !available.has(node.i18n)) {
				note(node.i18n, sharedRel('menu/data/menu_manifest.json'));
			}
			Object.values(node).forEach(visit);
		}
	};
	visit(manifest);
	return missing;
}

/**
 * The locale keys the drivers read the manifest rows' labels from. The
 * resolver derives them from each row's description_key and path (folding
 * underscores, dropping the `menu.` and `hotstrings.` prefixes), so no source
 * names them literally: `menu.hotstrings.autocorrection.minus_apostrophe`
 * reads `autocorrection.minusapostrophe`.
 * @param {string} root The checkout.
 * @returns {(string|null)[]} One resolved key per labelled row, null for a row shown raw.
 */
function manifestLabelKeys(root) {
	const catalogue = readJson(root, LOCALE_PATH);
	return readManifestLabelRows(root).map((row) => resolvedLabelKey(row, catalogue));
}

/**
 * Lists the key families a source builds at run time.
 * @param {string} content The source.
 * @returns {string[]} Their prefixes, each ending in a dot or, below one, an underscore.
 */
function builtPrefixes(content) {
	// A template literal that builds a key (`keyviz.${key}`, `ui.day_${name}`)
	// names its family.
	const template = /`([A-Za-z0-9_-]+(?:\.[A-Za-z0-9_-]+)*\.(?:[A-Za-z0-9_-]*_)?)\$\{/g;
	// i18n.js names each option of such a select `<prefix>.<value>`.
	const options = /data-i18n-option-prefix="([A-Za-z0-9_.-]+)"/g;
	return [
		...[...content.matchAll(template)].map(([, prefix]) => prefix),
		...[...content.matchAll(options)].map(([, prefix]) => `${prefix}.`)
	];
}

/**
 * Finds the keys of en.json that no source names.
 * @param {Set<string>} available The English keys.
 * @param {string} [root] The checkout.
 * @returns {string[]} The unused keys, sorted.
 */
function findUnusedKeys(available, root = REPO_ROOT) {
	const literals = new Set();
	const prefixes = new Set();
	const notReaders = new Set(NOT_READERS.map((file) => at(root, file)));
	const literal = /["'`]([A-Za-z0-9_.-]+)["'`]/g;
	// The drivers and tools, the site and the packages it renders with, the Lab's
	// page in the phone applications: each reads the shared catalogue.
	const roots = [
		repoPaths.abs('ergoptia', 'src'),
		repoPaths.abs('lab', 'src'),
		...['tools', 'site', 'packages'].map((id) => repoPaths.abs(id))
	];
	for (const tree of roots) {
		for (const file of walkFiles(at(root, tree), [...USAGE_EXTENSIONS], USAGE_SKIPPED)) {
			if (notReaders.has(file) || fs.statSync(file).size > LARGEST_SOURCE_BYTES) continue;
			const content = fs.readFileSync(file, 'utf8');
			for (const [, named] of content.matchAll(literal)) {
				literals.add(named);
				if (named.endsWith('.')) prefixes.add(named);
			}
			for (const prefix of builtPrefixes(content)) prefixes.add(prefix);
			// The other HTML attributes are quoted, so the literal scan already saw them.
		}
	}
	for (const key of manifestLabelKeys(root)) literals.add(key);
	const unused = [];
	for (const key of available) {
		if (literals.has(key)) continue;
		if ([...prefixes].some((prefix) => key.startsWith(prefix))) continue;
		unused.push(key);
	}
	return unused.sort();
}

/**
 * The required dynamic keys: families no static call names.
 * @param {string} root The checkout.
 * @returns {string[]} The keys.
 */
function requiredDynamicKeys(root) {
	// The frequency rows build their key from the shared presets, so the keys come
	// from the same list the drivers read instead of a copy of it.
	const defaults = readJson(root, shared('updater/data/defaults.json'));
	const frequencyKeys = defaults.timing.check_interval_presets.map(
		(preset) => `menu.about.frequency.${preset.code}`
	);
	if (frequencyKeys.length === 0) {
		throw new Error('defaults.json declares no check_interval_presets.');
	}
	return frequencyKeys;
}

/**
 * Runs the audit as a command.
 * @param {string[]} [argv] The command line; only `--write-baseline` is read.
 * @param {string} [root] The checkout.
 * @returns {number} The exit status.
 */
function main(argv = process.argv, root = REPO_ROOT) {
	const available = loadAvailableKeys(root);
	const missing = findMissingKeys(available, root);
	for (const key of requiredDynamicKeys(root)) {
		if (!available.has(key)) {
			if (!missing.has(key)) missing.set(key, []);
			missing.get(key).push('Dynamic key check');
		}
	}
	let failed = false;
	if (missing.size > 0) {
		failed = true;
		console.error('\x1b[31m[ERROR] Missing translation keys detected:\x1b[0m');
		for (const [key, locations] of missing) {
			console.error(`  - \x1b[33m${key}\x1b[0m referenced in:`);
			[...new Set(locations)].forEach((loc) => console.error(`      ${loc}`));
		}
	}

	const unused = findUnusedKeys(available, root);
	const baselinePath = at(root, BASELINE_PATH);
	if (argv.includes('--write-baseline')) {
		fs.writeFileSync(baselinePath, JSON.stringify(unused, null, '\t') + '\n');
		console.log(`wrote ${path.relative(root, baselinePath)} (${unused.length} key(s))`);
		return failed ? 1 : 0;
	}
	const baseline = new Set(readJson(root, BASELINE_PATH));
	const fresh = unused.filter((key) => !baseline.has(key));
	const stale = [...baseline].filter((key) => !unused.includes(key));
	if (fresh.length > 0) {
		failed = true;
		console.error(
			'\x1b[31m[ERROR] Translation keys no source uses (delete them from all 21 locales):\x1b[0m'
		);
		fresh.forEach((key) => console.error(`  - ${key}`));
	}
	if (stale.length > 0) {
		failed = true;
		console.error(
			'\x1b[31m[ERROR] Baseline keys that are used again or no longer exist (remove them from the baseline):\x1b[0m'
		);
		stale.forEach((key) => console.error(`  - ${key}`));
	}
	if (failed) return 1;
	console.log('\x1b[32m[OK] All static translation keys are present in en.json.\x1b[0m');
	console.log(`\x1b[32m[OK] ${baseline.size} unused key(s) are baselined; none is new.\x1b[0m`);
	return 0;
}

if (require.main === module) process.exitCode = main();

module.exports = {
	extractKeys,
	findMissingKeys,
	findUnusedKeys,
	scanPlan,
	loadAvailableKeys,
	main
};
