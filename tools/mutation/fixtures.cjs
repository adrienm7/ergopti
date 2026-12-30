// tools/mutation/fixtures.cjs

/**
 * ==============================================================================
 * MODULE: Fixtures A Test Names
 * DESCRIPTION:
 * Tells the state of the fixtures a test loads or reads, so that no verdict outlives
 * a change of one: a test whose fixture asks less may kill nothing any more.
 *
 * FEATURES & RATIONALE:
 * 1. A test starts a child script or opens a file by its name, which stands in its
 *    text. So a text depends on every fixture whose file name it holds, whatever the
 *    folder, and on those that fixture names in turn when it is code.
 * 2. A text that names none has no state here: the verdicts of its test stay as they
 *    were before fixtures counted.
 * ==============================================================================
 */

'use strict';

const { createHash } = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { memo } = require('./memo.cjs');

const digest = (value) => createHash('sha256').update(value).digest('hex');
const STATE_LENGTH = 16;

const FOLDER = /(?:^|\/)fixtures\//;
// It never starts inside a word: a page on one line would take minutes.
const NAME = /(?<![\w.-])[\w-]+(?:\.[\w-]+)+/g;
// Only code opens another file. One line of data can hold a whole page, slow to search.
const CODE = /\.(?:ahk|[cm]?js|lua|ps1|py|sh)$/;

/**
 * The texts of the fixtures of a tree.
 * @param {string} root Its folder.
 * @param {string[]} files Its files, by their path below it.
 * @returns {Map<string, string[]>} By file name, in lower case: two folders may hold the same.
 */
function treeFixtures(root, files) {
	const found = new Map();
	for (const file of files.filter((one) => FOLDER.test(one))) {
		const name = path.posix.basename(file).toLowerCase();
		const text = fs.readFileSync(path.join(root, file), 'latin1');
		found.set(name, [...(found.get(name) || []), text]);
	}
	return found;
}

/**
 * Reads the state of the fixtures a text names, and of those they name in turn.
 * @param {Map<string, string[]>} fixtures The texts of the fixtures of each file name, in lower case.
 * @param {(text: string) => string[]} [namesIn] The file names a text holds.
 * @returns {(text: string) => string} The state, empty for a text that names none.
 */
function fixtureStates(fixtures, namesIn = (text) => text.match(NAME) || []) {
	const known = (text) =>
		namesIn(text)
			.map((name) => name.toLowerCase())
			.filter((name) => fixtures.has(name));
	const inside = memo((name) => (CODE.test(name) ? fixtures.get(name).flatMap(known) : []));
	const stateOf = memo((name) => digest(fixtures.get(name).join('\0')));
	return (text) => {
		const wanted = new Set(known(text));
		for (const name of wanted) for (const other of inside(name)) wanted.add(other);
		return [...wanted].sort().map(stateOf).join();
	};
}

/**
 * Tells the state of the fixtures some files of a tree name.
 * @param {string} root Its folder.
 * @param {string[]} files Its files, by their path below it.
 * @returns {(named: string[]) => string} The state for those files, empty when they name none.
 */
function fixturesNamedBy(root, files) {
	const statesOf = fixtureStates(treeFixtures(root, files));
	const one = memo((file) => {
		const full = path.join(root, file);
		return fs.existsSync(full) ? statesOf(fs.readFileSync(full, 'utf8')) : '';
	});
	return (named) => [...new Set(named.map(one).filter(Boolean))].sort().join();
}

/** The state of a test with that of the fixtures it names, its own alone without any. */
const withFixtures = (state, named) =>
	named === '' ? state : digest(`${state}:${named}`).slice(0, STATE_LENGTH);

module.exports = { fixturesNamedBy, fixtureStates, withFixtures };
