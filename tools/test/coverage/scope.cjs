// tools/test/coverage/scope.cjs

/**
 * ==============================================================================
 * MODULE: Coverage Scope
 * DESCRIPTION:
 * Says which sources the coverage is measured on, by what area they are shown,
 * and why each file left out is.
 *
 * FEATURES & RATIONALE:
 * 1. Every tracked JavaScript, TypeScript, Svelte and Python source is measured unless a
 *    rule below names it with its reason, so a new file enters at once.
 * 2. A copy a mount makes counts at its package, where it is written: a check
 *    that runs either one covers it.
 * 3. Some sources are measured but added to no total: they have a line of their
 *    own with the reason, so the figure says neither more nor less than it knows.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');
const { gitPaths } = require('../../lib/host/git-paths.cjs');
const paths = require('../../lib/repo-paths.cjs');
const { globToRegExp } = require('../../lib/quality/literal-ratchet.cjs');

const SCRIPT = /\.(?:cjs|mjs|js|ts|svelte)$/;
const PYTHON = /\.py$/;
/** The XKB files older installations download from a fixed address. */
const [FROZEN_COPY] = Object.entries(paths.manifest.remote_contracts)
	.filter(([id]) => id.endsWith('.linux.xkb_installation'))
	.flatMap(([, { frozen }]) => frozen);
/** Files never measured, with the reason. */
const LEFT_OUT = [
	['**/tests/**', 'a test, not what is tested'],
	['{tools.test}/**', 'a test, its runner or its fixtures'],
	['**/test_*', 'a test'],
	['**/*_test.py', 'a test'],
	['**/*mutation_support.py', 'what several tests share'],
	['**/*mutation_fixtures.py', 'what several tests share'],
	['**/*fake_git_support.py', 'what several tests share'],
	['**/*.test.*', 'a test'],
	['**/_generated/**', 'written by a generator, which is measured, and compared by gen:check'],
	[`${FROZEN_COPY}/**`, 'the copy older installations download, measured where it is written'],
	['{hotstrings_web}/**', 'measured by hotstrings-web-package, which refuses anything under 100 %'],
	['**/vendor/**', 'written elsewhere and kept word for word'],
	['**/demo-files/**', 'the demo page an icon font was exported with, part of no build'],
	['**/*.d.ts', 'types only: nothing runs'],
	['**/*.min.js', 'written elsewhere and kept word for word']
];

/** Files measured and shown apart, with the reason. */
const KEPT_APART = [
	['{tools}/prototypes/**', 'kept for after 2.0 (TODO.md)'],
	['{tools}/audit/structure/**', 'retired after the last move of the restructuring']
];

/** The copies the mounts make. */
function mountRules() {
	return paths.manifest.mounts.flatMap(({ to, from }) => {
		const target = paths.expand(to);
		return from.map((source) => ({ target, source: paths.expand(source) }));
	});
}

/** Whether a file is the copy of a package's file, given every tracked file. */
function isMounted(file, rules, tracked) {
	return rules.some(({ target, source }) => {
		if (file === target) return source !== file;
		return file.startsWith(`${target}/`) && tracked.has(source + file.slice(target.length));
	});
}

/** The area a file is counted in: its application or package, or its tools folder. */
function areaOf(file) {
	const parts = file.split('/');
	if (parts[0] === 'packages') return parts.slice(0, 3).join('/');
	if (parts[0] === 'tools') return parts.length > 2 ? parts.slice(0, 2).join('/') : 'tools';
	if (file.startsWith(`${path.posix.dirname(paths.rel('ergoptia.docs'))}/`))
		return parts.slice(0, 5).join('/');
	return parts.slice(0, 2).join('/');
}

/**
 * Says why a file is added to no total.
 * @param {string} file The repository-relative path.
 * @returns {string|undefined} The written reason, or nothing for a file that counts.
 */
function apartReason(file) {
	const rule = KEPT_APART.find(([glob]) => globToRegExp(paths.expand(glob)).test(file));
	return rule?.[1];
}

/**
 * Lists the measured sources.
 * @param {string} root The checkout.
 * @returns {{scripts: string[], python: string[]}} Repository-relative paths.
 */
function measuredFiles(root) {
	const tracked = new Set(gitPaths(root, ['ls-files', '-z']));
	const rules = mountRules();
	const left = LEFT_OUT.map(([glob]) => globToRegExp(paths.expand(glob)));
	const kept = [...tracked]
		.filter((file) => SCRIPT.test(file) || PYTHON.test(file))
		.filter((file) => !left.some((pattern) => pattern.test(file)))
		.filter((file) => !isMounted(file, rules, tracked))
		.sort();
	const ofKind = (pattern) => kept.filter((file) => pattern.test(path.posix.basename(file)));
	return { scripts: ofKind(SCRIPT), python: ofKind(PYTHON) };
}

module.exports = { apartReason, areaOf, LEFT_OUT, measuredFiles };
