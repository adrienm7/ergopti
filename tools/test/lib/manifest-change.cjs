// tools/test/lib/manifest-change.cjs

/**
 * ==============================================================================
 * MODULE: What A Change Of The Root Manifest Reaches
 * DESCRIPTION:
 * Says whether package.json only gained npm scripts, as it does for every new test.
 *
 * ROOT CAUSE ENCODED:
 * Each new check adds one line to package.json, and that line ran 499 checks on
 * every push of its branch: a comment of the paths module names the file, and 421
 * checks load that module (2026-12-29).
 *
 * FEATURES & RATIONALE:
 * 1. A script nobody ran before changes only what reads the scripts, and those
 *    checks name package.json themselves.
 * 2. Anything else, an edited or removed script included, counts as a change of the
 *    paths module, which every one of them loads through this manifest.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { REPO_ROOT, rel } = require('#paths');

const MANIFEST = 'package.json';
const PATHS_MODULE = rel('tools.lib', 'repo-paths.cjs');
const ENTRY = /^([+-])\s*("(?:[^"\\]|\\.)+"): ("(?:[^"\\]|\\.)*"),?$/;

/**
 * Whether changed lines only add scripts to a manifest.
 * @param {string} changedLines Its added and removed lines, each with its sign.
 * @param {{scripts?: Record<string, string>}} manifest The manifest after the change.
 * @returns {boolean} False when unsure.
 */
function addsScriptsAlone(changedLines, manifest) {
	const entries = changedLines
		.split('\n')
		.filter(Boolean)
		.map((line) => ENTRY.exec(line));
	if (entries.length === 0 || entries.includes(null)) return false;
	const parsed = entries.map(([, sign, name, command]) => [
		sign,
		JSON.parse(name),
		JSON.parse(command)
	]);
	const added = parsed.filter(([sign]) => sign === '+');
	// The line before the last script gains a comma: removed and added the same.
	const isKept = ([, name, command]) => added.some((one) => one[1] === name && one[2] === command);
	return (
		added.every(([, name, command]) => manifest.scripts?.[name] === command) &&
		parsed.filter(([sign]) => sign === '-').every(isKept)
	);
}

/**
 * The changed files a check may read, the paths module with a manifest that moved.
 * @param {string[]} files Changed repo-relative paths.
 * @param {(file: string) => string|null} [changedText] Changed lines of a file.
 * @returns {string[]}
 */
function withManifestReach(files, changedText) {
	if (!files.includes(MANIFEST)) return files;
	const absolute = path.join(REPO_ROOT, MANIFEST);
	const isNarrow =
		fs.existsSync(absolute) &&
		addsScriptsAlone(changedText?.(MANIFEST) ?? '', JSON.parse(fs.readFileSync(absolute, 'utf8')));
	return isNarrow ? files : [...files, PATHS_MODULE];
}

module.exports = { withManifestReach };
