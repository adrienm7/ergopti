// tools/lib/modules/tool-roots.cjs

/**
 * ==============================================================================
 * MODULE: Sorted Tool Folders
 * DESCRIPTION:
 * The build, diagnostics and test tools stand in folders by subject, not
 * files: each once held hundreds side by side, and a tool was found only by a
 * search. This module says which files stay at their root and why, and finds the
 * others, as well as the folders their README does not describe.
 *
 * FEATURES & RATIONALE:
 * 1. A file out of place passes only while a move list has a row for it: the list
 *    then says where it goes. A file with no row is refused the day it is added,
 *    and stops the replay of the moves.
 * 2. The kept list is closed and gives a reason per file; an entry whose file is
 *    gone is refused too, so the list cannot rot.
 * 3. Nothing here reads the repository: test-tool-roots.cjs holds each rule on
 *    invented trees.
 * ==============================================================================
 */

'use strict';

const posix = require('node:path').posix;
const repoPaths = require('../repo-paths.cjs');
const { planSplit } = require('./path-moves.cjs');

/** The page that describes the folders of a root, one line each. */
const PAGE = 'README.md';

/** The folders sorted by subject. */
const ROOTS = Object.freeze([
	repoPaths.rel('tools.build'),
	repoPaths.rel('tools', 'diagnostics'),
	repoPaths.rel('tools.test')
]);

const COMMAND = 'a command a person, npm or a hook runs: moving it would break every open branch';

/** The files that stay at a root, each with its reason. */
const KEPT = Object.freeze({
	[repoPaths.rel('tools.test', 'verify-change.cjs')]: COMMAND,
	[repoPaths.rel('tools.test', 'run-js-suite.cjs')]: COMMAND,
	[repoPaths.rel('tools.test', 'run-python-tests.cjs')]: COMMAND,
	[repoPaths.rel('tools.test', 'run-site-gate.cjs')]: COMMAND,
	[repoPaths.rel('tools.test', 'run-rename-drill.cjs')]: COMMAND,
	[repoPaths.rel('tools.build', 'mutation_support.py')]:
		'the tests of several folders import it from here'
});

/**
 * The files at a root that no rule and no move list places.
 * @param {string[]} tracked Repository-relative tracked files.
 * @param {{from: string, to: string}[]} rows The rows of the move lists.
 * @param {readonly string[]} [roots] The folders to look at.
 * @returns {string[]} The files, in the order of the tree.
 */
function homelessFiles(tracked, rows, roots = ROOTS) {
	const going = new Set(planSplit(rows, tracked).moves.map(({ from }) => from));
	return tracked.filter(
		(file) =>
			roots.includes(posix.dirname(file)) &&
			posix.basename(file) !== PAGE &&
			!Object.hasOwn(KEPT, file) &&
			!going.has(file)
	);
}

/**
 * The kept files that are gone.
 * @param {string[]} tracked Repository-relative tracked files.
 * @returns {string[]}
 */
function staleKept(tracked) {
	const present = new Set(tracked);
	return Object.keys(KEPT).filter((file) => !present.has(file));
}

/**
 * The folders of a root that hold a tracked file, or that a move list fills.
 * @param {string} root
 * @param {string[]} files Tracked files and the destinations of the lists.
 * @returns {Set<string>} Their names.
 */
function foldersOf(root, files) {
	const inside = files
		.filter((file) => file.startsWith(`${root}/`))
		.map((file) => file.slice(root.length + 1).split('/'));
	return new Set(inside.filter((parts) => parts.length > 1).map(([folder]) => folder));
}

/**
 * What the page of a root says wrong: a folder without its line, a line without
 * its folder, a folder described twice.
 * @param {{root: string, page: string, tracked: string[],
 *   rows: {from: string, to: string}[]}} tree
 * @returns {string[]} One message per fault.
 */
function pageFaults({ root, page, tracked, rows }) {
	const described = [...page.matchAll(/^- `([^`/]+)\/`: \S.*$/gm)].map(([, folder]) => folder);
	const present = foldersOf(root, tracked);
	const coming = foldersOf(root, [...planSplit(rows, tracked).places.values()]);
	const at = `${root}/${PAGE}`;
	return [
		...[...present]
			.filter((folder) => !described.includes(folder))
			.map((folder) => `${at}: say in one line what ${folder}/ holds`),
		...described
			.filter((folder) => !present.has(folder) && !coming.has(folder))
			.map((folder) => `${at}: ${folder}/ does not exist`),
		...described
			.filter((folder, index) => described.indexOf(folder) !== index)
			.map((folder) => `${at}: ${folder}/ is described twice`)
	];
}

module.exports = Object.freeze({ KEPT, PAGE, ROOTS, homelessFiles, pageFaults, staleKept });
