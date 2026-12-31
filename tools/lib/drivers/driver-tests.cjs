// tools/lib/drivers/driver-tests.cjs

/**
 * ==============================================================================
 * MODULE: Driver Tests Kept Beside Their Module
 * DESCRIPTION:
 * A module of packages/ keeps the unit tests of its drivers in its own folder,
 * packages/<group>/<module>/tests/<driver>/unit/, and the drivers' runners run
 * them in place, without a copy. This maps such a file to the name the runners,
 * the timings, the module groups and the --files lists give it, the one it would
 * have in the driver's tests folder, and back.
 *
 * FEATURES & RATIONALE:
 * 1. One rule for the tools, the twin of tests.lua.core_lifecycle.driver_tests and of
 *    _TestFileKey in the AutoHotkey framework.
 * 2. Every other path passes through unchanged, so a tool maps all its files.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { rel, REPO_ROOT } = require('../repo-paths.cjs');
const { TREES_REL } = require('../paths.cjs');

const PACKAGES = rel('packages');
const DRIVERS = ['windows', 'macos', 'linux'];
// AutoHotkey loads a file only by a literal #Include: this generated file holds them.
const MODULE_TESTS = `${TREES_REL}/windows/tests/support/_generated/module_tests.ahk`;
// The Python tests of a module are its own: no driver's runner reads them.
const KEPT_TEST = new RegExp(
	`^${PACKAGES}/[^/]+/([^/]+)/tests/(windows|macos|linux)/unit/(.+\\.(?:ahk|lua))$`
);
const DRIVER_TEST = new RegExp(`^${TREES_REL}/(windows|macos|linux)/tests/unit/([^/]+)/(.+)$`);

/**
 * The path a driver test has for its runner.
 * @param {string} file Repo-relative POSIX path.
 * @returns {string} The path below the driver's tests folder, or the file itself.
 */
function runnerPath(file) {
	const kept = KEPT_TEST.exec(file);
	if (!kept) return file;
	return `${TREES_REL}/${kept[2]}/tests/unit/${kept[1].replaceAll('-', '_')}/${kept[3]}`;
}

/**
 * The tracked place of a driver test a runner names.
 * @param {string} file Repo-relative path below a driver's tests folder.
 * @param {string} [root] Checkout to look in.
 * @returns {string} Its file beside its module when a module keeps it, or the path itself.
 */
function keptPath(file, root = REPO_ROOT) {
	const named = DRIVER_TEST.exec(file);
	if (!named) return file;
	const [, driver, domain, rest] = named;
	for (const group of fs.readdirSync(path.join(root, PACKAGES))) {
		const kept = `${PACKAGES}/${group}/${domain.replaceAll('_', '-')}/tests/${driver}/unit/${rest}`;
		if (fs.existsSync(path.join(root, kept))) return kept;
	}
	return file;
}

/**
 * The folders of the modules that keep driver tests.
 * @param {string} [root] Checkout to look in.
 * @returns {string[]} Repo-relative folders, sorted; none in a checkout without packages.
 */
function testFolders(root = REPO_ROOT) {
	const packages = path.join(root, PACKAGES);
	if (!fs.existsSync(packages)) return [];
	const below = (folder) =>
		fs
			.readdirSync(path.join(root, folder), { withFileTypes: true })
			.filter((entry) => entry.isDirectory())
			.map((entry) => `${folder}/${entry.name}`)
			.sort();
	return below(PACKAGES)
		.flatMap(below)
		.flatMap((module) => DRIVERS.map((driver) => `${module}/tests/${driver}/unit`))
		.filter((folder) => fs.existsSync(path.join(root, folder)));
}

/**
 * The absolute path of a driver file a check names, wherever its module keeps it.
 * @param {...string} segments Path below the folder of the driver trees.
 * @returns {string} The file beside its module for a kept test, or the driver's own file.
 */
function testPath(...segments) {
	return path.join(REPO_ROOT, keptPath(path.posix.join(TREES_REL, ...segments)));
}

/**
 * The name below windows/tests/ of a file the AutoHotkey runner reports.
 * @param {string} file Its absolute path in any checkout, with either separator.
 * @returns {string} The name, such as unit/apps/test_x.ahk.
 */
function windowsTestName(file) {
	const posix = file.replace(/\\/g, '/');
	const kept = posix.lastIndexOf(`/${PACKAGES}/`);
	return (kept < 0 ? posix : `/${runnerPath(posix.slice(kept + 1))}`).replace(
		/^.*\/windows\/tests\//i,
		''
	);
}

/**
 * The path a driver file has for its runner, from a folder of the driver.
 * @param {string} folder Absolute folder, such as the driver's tests folder.
 * @param {string} file Absolute file, possibly kept beside its module.
 * @returns {string} Its POSIX path from the folder.
 */
function runnerRelative(folder, file) {
	const inRepository = (at) => path.relative(REPO_ROOT, at).split(path.sep).join('/');
	return path.posix.relative(inRepository(folder), runnerPath(inRepository(file)));
}

/**
 * The Windows runner's text with the tests the modules keep.
 * @returns {string} run_all.ahk, then one `#Include unit/…` line per kept test it loads.
 */
function windowsSuite() {
	const support = path.posix.dirname(MODULE_TESTS);
	const tests = path.posix.join(support, '../..');
	const source = (file) => fs.readFileSync(path.join(REPO_ROOT, file), 'utf8');
	const kept = source(MODULE_TESTS).matchAll(/^#Include (\S+)$/gm);
	return [
		source(path.posix.join(tests, 'run_all.ahk')),
		...Array.from(kept, ([, include]) => {
			const named = runnerPath(path.posix.join(support, include));
			return `#Include ${path.posix.relative(tests, named)}`;
		}),
		''
	].join('\n');
}

module.exports = Object.freeze({
	keptPath,
	MODULE_TESTS,
	runnerPath,
	runnerRelative,
	testFolders,
	testPath,
	windowsTestName,
	windowsSuite
});
