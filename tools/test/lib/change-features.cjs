// tools/test/lib/change-features.cjs

/**
 * ==============================================================================
 * MODULE: Change Feature Map
 * DESCRIPTION:
 * Derives, from the repository's own structure, which product feature a changed
 * file belongs to and which tests cover that feature on every OS. verify-change
 * uses it so that a tap-hold edit on one driver re-runs the tap-hold tests of
 * all three drivers and of the JS gate, and so that a fixed set of fast
 * cross-cutting checks runs for every change.
 *
 * FEATURES & RATIONALE:
 * 1. No hand-kept list: a feature is a domain folder that exists under at least
 *    two of the shared tree and the three driver trees. A new domain folder is
 *    picked up without editing this file, and the self-test refuses a domain
 *    whose folder has no test anywhere. A module that keeps driver tests is a
 *    feature too when its mount sits inside another domain (backup in settings).
 * 2. JS checks join a feature by the tokens of their test file name, read from
 *    the literal suite.json inventory of the JS gate.
 * 3. The always-run set is the inventory's "always": true checks, so a check
 *    moves in or out of it in its own manifest entry.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { rel: repoRel, REPO_ROOT } = require('#paths');
const { runnerPath } = require('../../lib/drivers/driver-tests.cjs');
const { mountList } = require('../../build/mounts/build-module-mounts.cjs');
const { loadInventory } = require('./js-feature-inventory.cjs');

// The folder that holds the application's trees.
const APP_ROOT = path.posix.dirname(repoRel('ergoptia.shared'));
// The shared tree first, then each driver tree: a domain is a feature when it
// exists in at least two of them.
const FEATURE_ROOTS = ['common', 'windows', 'macos', 'linux'];
// The menu and the settings the generators read: their folders are shared features too.
const CATALOG_ROOT = repoRel('ergoptia.catalog');
// Every folder of a feature, with the tree that holds it.
const FEATURE_FOLDERS = [
	...FEATURE_ROOTS.map((root) => [root, `${APP_ROOT}/${root}/`]),
	['common', `${CATALOG_ROOT}/`]
];
// Infrastructure folders present in every tree that are not product features.
const NON_FEATURE_FOLDERS = new Set(['_generated', 'tests', 'vendor']);
// Parts of "/<tree>/<domain>/<folder>": the shallowest mount inside a domain.
const NESTED_DEPTH = 4;
// Shared data files listing rows of many features; their changed lines name the
// features they touch (a tap-hold row in menu.toml selects the tap-hold tests).
const MULTI_FEATURE_DATA = [`${APP_ROOT}/common/menu/data/`, `${CATALOG_ROOT}/menu/`];

// ==================================================
// ==================================================
// ======= 1/ Feature domains =======================
// ==================================================
// ==================================================

/**
 * Splits a path or name into lowercase alphanumeric tokens.
 * @param {string} value Path, file name or domain name.
 * @returns {string[]} Tokens in order.
 */
function tokens(value) {
	return value
		.toLowerCase()
		.split(/[^a-z0-9]+/)
		.filter(Boolean);
}

/**
 * Whether the tokens of a domain appear consecutively in a text's tokens.
 * @param {string[]} haystack Tokens of the text.
 * @param {string} domain Domain folder name.
 * @returns {boolean} Whether the text names the domain.
 */
function namesDomain(haystack, domain) {
	const wanted = tokens(domain);
	return haystack.some((_, start) =>
		wanted.every((token, offset) => haystack[start + offset] === token)
	);
}

/**
 * The modules with driver tests whose mount folder sits inside another domain:
 * the folder of the domain does not name them, so their mount does.
 * @param {string} repoRoot Checkout root.
 * @returns {Map<string, string[]>} Mount folders by module, in tree spelling.
 */
function nestedModules(repoRoot) {
	const nested = new Map();
	for (const { to, from } of mountList())
		for (const source of from) {
			const [area, family, module] = source.split('/');
			const name = path.posix.basename(to);
			if (name !== (module ?? '').replaceAll('-', '_')) continue;
			const root = FEATURE_ROOTS.find((one) => to.startsWith(`${APP_ROOT}/${one}/`));
			const depth = root === undefined ? 0 : to.slice(APP_ROOT.length).split('/').length;
			if (depth < NESTED_DEPTH || to.startsWith(`${APP_ROOT}/common/tests/`)) continue;
			const tests = path.join(repoRoot, area, family, module, 'tests');
			if (!FEATURE_ROOTS.some((one) => fs.existsSync(path.join(tests, one, 'unit')))) continue;
			nested.set(name, [...(nested.get(name) ?? []), to]);
		}
	return nested;
}

/**
 * Lists the feature domains of the application tree.
 * @param {string} repoRoot Checkout root.
 * @returns {string[]} Sorted domain folder names.
 */
function featureDomains(repoRoot) {
	const seen = new Map();
	for (const root of FEATURE_ROOTS) {
		const directory = path.join(repoRoot, APP_ROOT, root);
		if (!fs.existsSync(directory)) throw new Error(`feature root ${directory} is missing`);
		for (const entry of fs.readdirSync(directory, { withFileTypes: true })) {
			if (!entry.isDirectory() || NON_FEATURE_FOLDERS.has(entry.name)) continue;
			seen.set(entry.name, (seen.get(entry.name) || 0) + 1);
		}
	}
	const top = [...seen].filter(([, count]) => count >= 2).map(([name]) => name);
	return [...new Set([...top, ...nestedModules(repoRoot).keys()])].sort();
}

// Read once: a plan asks for the domains of thousands of files.
let mountedModules = null;
/**
 * Names the feature domains a changed source file belongs to. Test files and
 * Markdown are not sources: a test edit re-runs its own suite through the
 * driver rules, and prose cannot break a suite.
 * @param {string} file Repo-relative POSIX path.
 * @param {string[]} domains Known feature domains.
 * @returns {string[]} Domains the file belongs to.
 */
function domainsOfFile(file, domains) {
	if (file.endsWith('.md')) return [];
	for (const [root, prefix] of FEATURE_FOLDERS) {
		if (!file.startsWith(prefix)) continue;
		const rest = file.slice(prefix.length).split('/');
		// A shared corpus folder is the cross-driver contract of its feature.
		if (root === 'common' && rest[0] === 'tests' && rest[1] === 'corpus' && rest.length > 3)
			return domains.filter((domain) => namesDomain(tokens(rest[2]), domain));
		if (rest.length < 2 || !domains.includes(rest[0])) return [];
		mountedModules ??= nestedModules(REPO_ROOT);
		const inside = [...mountedModules]
			.filter(([, mounts]) => mounts.some((mount) => file.startsWith(`${mount}/`)))
			.map(([module]) => module);
		return [rest[0], ...inside.filter((module) => domains.includes(module))];
	}
	return [];
}

/**
 * Whether a changed file lists rows of several features, so its changed lines
 * must be read to know which features it touches.
 * @param {string} file Repo-relative POSIX path.
 * @returns {boolean} Whether the file is a multi-feature data file.
 */
function isMultiFeatureData(file) {
	return MULTI_FEATURE_DATA.some((prefix) => file.startsWith(prefix));
}

/**
 * Names the feature domains that changed lines mention.
 * @param {string} text Changed lines of a multi-feature data file.
 * @param {string[]} domains Known feature domains.
 * @returns {string[]} Domains named by the lines.
 */
function domainsInText(text, domains) {
	const found = new Set();
	for (const line of text.split('\n')) {
		const lineTokens = tokens(line);
		for (const domain of domains) if (namesDomain(lineTokens, domain)) found.add(domain);
	}
	return [...found].sort();
}

// ==================================================
// ==================================================
// ======= 2/ Tests of a feature ====================
// ==================================================
// ==================================================

/**
 * Lists the JS checks of one feature: those whose test file name names it.
 * @param {object} inventory Loaded JS inventory.
 * @param {string} domain Feature domain.
 * @returns {object[]} Matching checks.
 */
function featureJsChecks(inventory, domain) {
	return inventory.checks.filter((check) =>
		check.args.some((argument) => namesDomain(tokens(path.posix.basename(argument)), domain))
	);
}

/**
 * Lists the driver test files of one feature: those under a driver's tests
 * folder whose path below it names the feature.
 * @param {string[]} trackedFiles Tracked repo-relative paths.
 * @param {string} domain Feature domain.
 * @returns {Map<string, string[]>} Test files keyed by tree.
 */
function featureDriverTests(trackedFiles, domain) {
	const byRoot = new Map(FEATURE_ROOTS.map((root) => [root, []]));
	for (const root of FEATURE_ROOTS) {
		const prefix = `${APP_ROOT}/${root}/tests/`;
		for (const file of trackedFiles) {
			const named = runnerPath(file);
			if (!named.startsWith(prefix) || !/\.(lua|ahk|py)$/.test(file)) continue;
			if (namesDomain(tokens(named.slice(prefix.length)), domain)) byRoot.get(root).push(file);
		}
	}
	return byRoot;
}

// The test files each driver runner can select with --files: the AHK runner's
// registering folders, and the Lua runners' discovered test_*.lua modules.
const RUNNABLE_TESTS = {
	windows: /^windows\/tests\/(?:unit|meta|startup)\/(?:.+\/)?test_[^/]+\.ahk$/,
	macos: /^macos\/tests\/(?:unit|meta)\/(?:.+\/)?test_[^/]+\.lua$/,
	linux: /^linux\/tests\/(?:unit|meta)\/(?:.+\/)?test_[^/]+\.lua$/
};
/**
 * The test files of a driver its runner does not select: the helpers and
 * fixtures other tests load.
 * @param {string[]} trackedFiles Tracked repo-relative paths.
 * @param {string} driver windows, macos or linux.
 * @returns {string[]} Helper files.
 */
function driverTestHelpers(trackedFiles, driver) {
	const prefix = `${APP_ROOT}/${driver}/tests/`;
	return trackedFiles.filter(
		(file) =>
			runnerPath(file).startsWith(prefix) &&
			/\.(lua|ahk|py)$/.test(file) &&
			!isRunnableTest(file, driver)
	);
}

/**
 * Whether a file is data of the shared tree, which any driver's test may read.
 * @param {string} file Repo-relative POSIX path.
 * @returns {boolean} Whether it sits in a data folder of a shared feature.
 */
function isSharedData(file) {
	return (
		file.startsWith(`${CATALOG_ROOT}/`) ||
		(file.startsWith(`${APP_ROOT}/common/`) && file.includes('/data/'))
	);
}

// Layer folders inside a feature; the folder after them does not narrow it.
const LAYER_FOLDERS = new Set(['engine', 'adapters', 'data', 'ui', 'native', 'ports']);

/**
 * Whether a tracked file is a test its driver runner selects with --files.
 * @param {string} file Repo-relative POSIX path.
 * @param {string} driver windows, macos or linux.
 * @returns {boolean} Whether the runner accepts it in a --files list.
 */
function isRunnableTest(file, driver) {
	const prefix = `${APP_ROOT}/`;
	const named = runnerPath(file);
	return named.startsWith(prefix) && RUNNABLE_TESTS[driver].test(named.slice(prefix.length));
}

/**
 * The sub-area of a feature a source sits in, such as network in
 * core/network/adapters/http_client.ahk; null when the source is directly in a
 * layer folder of the feature.
 * @param {string} file Repo-relative POSIX path.
 * @param {string} domain Feature domain of the file.
 * @returns {string|null} Sub-area folder name.
 */
function subAreaOf(file, domain) {
	for (const [, folder] of FEATURE_FOLDERS) {
		const prefix = `${folder}${domain}/`;
		if (!file.startsWith(prefix)) continue;
		const folders = file.slice(prefix.length).split('/').slice(0, -1);
		const area = folders.find((folder) => !LAYER_FOLDERS.has(folder));
		return area || null;
	}
	return null;
}

/**
 * Lists the runnable tests of one driver that cover a feature, narrowed to the
 * tests naming the source's sub-area when that driver has any.
 * @param {string[]} trackedFiles Tracked repo-relative paths.
 * @param {string} driver windows, macos or linux.
 * @param {string} domain Feature domain.
 * @param {string|null} area Sub-area of the changed source, if any.
 * @returns {string[]} Runnable test files.
 */
function featureRunnableTests(trackedFiles, driver, domain, area) {
	const all = featureDriverTests(trackedFiles, domain)
		.get(driver)
		.filter((file) => isRunnableTest(file, driver));
	if (!area) return all;
	const narrowed = all.filter((file) => namesDomain(tokens(file), area));
	return narrowed.length > 0 ? narrowed : all;
}

/**
 * Loads the always-run cross-cutting check identities.
 * @param {object} inventory Loaded JS inventory.
 * @returns {string[]} Check ids in global order.
 */
function alwaysCheckIds(inventory) {
	return inventory.checks.filter((check) => check.always === true).map((check) => check.id);
}

module.exports = {
	APP_ROOT,
	CATALOG_ROOT,
	FEATURE_ROOTS,
	alwaysCheckIds,
	domainsInText,
	domainsOfFile,
	driverTestHelpers,
	featureDomains,
	featureDriverTests,
	featureJsChecks,
	featureRunnableTests,
	isMultiFeatureData,
	isRunnableTest,
	isSharedData,
	subAreaOf,
	loadInventory,
	namesDomain,
	tokens
};
