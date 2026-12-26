// tools/lint/check-commit-scopes.cjs

/**
 * ==============================================================================
 * MODULE: Commit Scope Gate
 * DESCRIPTION:
 * Refuses a commit subject whose scope is not in the closed list (the
 * commit-scopes library): the root scopes, the module names and the
 * transition scopes. A subject names at most three scopes, comma-separated,
 * in alphabetical order (`feat(ci,docs,hotstrings): …`).
 *
 * WHY:
 * The scope becomes the module of the per-package changelogs and versions;
 * a free scope (`fix(stuff)`) lands in no changelog. The commit identity gate
 * runs the same check in the commit-msg hook and in CI, and verify-change
 * runs it over the pushed range in the pre-push hook; this entry point lists
 * the scopes and checks a message or a range by hand.
 *
 * USAGE:
 *   npm run lint:commit-scopes -- --list
 *   npm run lint:commit-scopes -- --pending <message-file>
 *   npm run lint:commit-scopes -- --range <base>..<head>
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const commitScopes = require('../lib/modules/commit-scopes.cjs');

/**
 * Reads the subject of a pending commit message, skipping comment lines.
 * @param {string} file The message file Git passes to commit-msg.
 * @returns {string} The first non-comment, non-empty line.
 */
function pendingSubject(file) {
	const lines = fs.readFileSync(file, 'utf8').split(/\r?\n/);
	return lines.find((l) => l.trim() !== '' && !l.startsWith('#')) || '';
}

/**
 * Runs the gate from the command line.
 * @returns {void}
 */
function main() {
	const [mode, argument] = process.argv.slice(2);
	const list = commitScopes.deriveScopes();
	if (mode === '--list') {
		console.log(list.scopes.join('\n'));
		return;
	}
	let commits;
	if (mode === '--pending' && argument)
		commits = [{ sha: 'pending', subject: pendingSubject(argument) }];
	else if (mode === '--range' && argument) commits = commitScopes.rangeSubjects(argument);
	else throw new Error('usage: --list | --pending <message-file> | --range <base>..<head>');
	const refusals = commitScopes.refuseSubjects(commits, list);
	if (refusals.length) {
		console.error('check-commit-scopes: refused.');
		for (const r of refusals) console.error(`  ${r}`);
		console.error(`Allowed scopes (${list.scopes.length}): ${list.scopes.join(', ')}`);
		process.exit(1);
	}
	console.log(`check-commit-scopes: OK (${mode}, ${commits.length} commit(s)).`);
}

if (require.main === module) main();

module.exports = { pendingSubject };
