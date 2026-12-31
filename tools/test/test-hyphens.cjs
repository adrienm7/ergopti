#!/usr/bin/env node
// tools/test/test-hyphens.cjs

/**
 * ==============================================================================
 * MODULE: Underscores In The Names We Choose
 * DESCRIPTION:
 * Refuses a hyphen in the name of a file, a folder, a check or an npm script (maintainer
 * decision, 30 December 2026), outside the exceptions of hyphens.rules.json, each of
 * which has its reason, and a folder with a name that list replaces, such as `shared`.
 * It judges a kind of name once its renaming is made.
 *
 * FEATURES & RATIONALE:
 * 1. The renamer and this gate read one list, so a name it leaves cannot be refused.
 * 2. An exception that no longer excuses a name is refused as well: it would hide the
 *    next one.
 *
 * USAGE: npm run test:hyphens
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('#paths');
const { gitPaths } = require('../lib/host/git-paths.cjs');
const { globToRegExp } = require('../lib/quality/literal-ratchet.cjs');
const Checks = require('../maintainer/underscores/underscore-checks.cjs');
const { folderMoves } = require('../maintainer/underscores/folder-names.cjs');
const Rules = require('../maintainer/underscores/hyphen-rules.cjs');
const Scripts = require('../maintainer/underscores/underscore-scripts.cjs');

const STEPS = ['checks', 'folders', 'paths', 'scripts'];

const read = (file) => fs.readFileSync(path.join(repoPaths.REPO_ROOT, file), 'utf8');
const readAll = (files) => new Map(files.map((file) => [file, read(file)]));

/** The exceptions that excuse no path of the tree. */
function idleExceptions(keep, tracked) {
	const parts = new Set();
	for (const file of tracked)
		for (let at = file; at !== '.'; at = path.posix.dirname(at))
			if (path.posix.basename(at).includes('-')) parts.add(at);
	return keep.filter((rule) => {
		const why = Rules.createKeeper([rule], tracked);
		return ![...parts].some((part) => why(part) !== null);
	});
}

/** What still has a name we no longer give, by step. */
function formerNames(rules, tracked) {
	const isSuite = rules.suites.map((glob) => globToRegExp(repoPaths.expand(glob)));
	const suites = tracked.filter((file) => isSuite.some((re) => re.test(file)));
	const manifests = tracked.filter((file) => path.posix.basename(file) === 'package.json');
	return {
		folders: () => [...folderMoves(tracked, rules.folders, Rules.matcher(rules.unread)).folders],
		paths: () => [...Rules.newPaths(tracked, Rules.createKeeper(rules.keep, tracked)).keys()],
		checks: () => [...Checks.hyphenIds(readAll(suites))],
		scripts: () => [...Scripts.hyphenScripts(readAll(manifests))]
	};
}

const rules = Rules.readRules();
const tracked = gitPaths(repoPaths.REPO_ROOT, ['ls-files', '-z']).filter((file) =>
	fs.existsSync(path.join(repoPaths.REPO_ROOT, file))
);
for (const { why } of rules.keep)
	assert.match(why ?? '', /\w+ \w+/, 'Each exception to the underscores has its reason.');
assert.deepEqual(
	idleExceptions(rules.keep, tracked).map(({ why }) => why),
	[],
	'These exceptions excuse no name any more: remove them from hyphens.rules.json.'
);
const found = formerNames(rules, tracked);
for (const step of rules.enforced) {
	assert.ok(STEPS.includes(step), `Unknown step in hyphens.rules.json: ${step}`);
	assert.deepEqual(
		found[step](),
		[],
		step === 'folders'
			? `Name these folders otherwise: ${rules.folders.map(({ from, to }) => `${from} is ${to}`).join(', ')}.`
			: `Write an underscore for each hyphen (${step}), or add an exception with its reason.`
	);
}
console.log(
	`✅ ${rules.keep.length} exceptions have a reason and a use; no other hyphen in: ${rules.enforced.join(', ') || 'nothing yet'}.`
);
