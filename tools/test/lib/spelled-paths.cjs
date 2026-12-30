// tools/test/lib/spelled-paths.cjs

/**
 * ==============================================================================
 * MODULE: Sources With Their Paths Spelled Out
 * DESCRIPTION:
 * A contract on the text of a script or a workflow states which folder a command
 * uses. The source names that folder by its id, in the way of its language: this
 * shows the source as it runs, so that the contract keeps stating the folder.
 *
 * FEATURES & RATIONALE:
 * 1. Every spelling the codemod writes is read back, and nothing else: a source
 *    that names a folder in another way is compared as it is.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const repoPaths = require('../../lib/repo-paths.cjs');
const { asRun } = require('../../ci/runner/paths-env.cjs');
const { upperName } = require('../../lib/path-literals/names.cjs');

const VARIABLES = new Map(
	Object.entries(repoPaths.ids).map(([id, folder]) => [`P_${upperName(id)}`, folder])
);
const ID = /(?<!\$)\{([\w.]+)\}/g;
const expandKnown = (text) =>
	text.replace(ID, (whole, id) => (Object.hasOwn(repoPaths.ids, id) ? repoPaths.ids[id] : whole));
const under = (id, below) => (below ? `${repoPaths.rel(id)}/${below}` : repoPaths.rel(id));

/** How each language reads one id, and the text it stands for. */
const SPELLINGS = [
	// A template of JavaScript holds the reader as an expression.
	[/\$\{(?:\w+\.)?(?:expand|repoPath(?:Of)*)\('\{([\w.]+)\}'\)\}/g, (_, id) => under(id)],
	[
		/(?:\w+\.)?(?:expand|repoPath(?:Of)*)\((['"`])((?:\\.|(?!\1).)*)\1\)/g,
		(_, quote, text) => `${quote}${expandKnown(text)}${quote}`
	],
	[
		/\(Get-RepoRel -Id '([\w.]+)'(?: -Child '([^']*)')?\)/g,
		(_, id, below) => `'${under(id, below)}'`
	],
	[/\brel\("([\w.]+)"(?:, "([^"]*)")?\)/g, (_, id, below) => `"${under(id, below)}"`],
	[/\$\{(P_[A-Z0-9_]+)\}/g, (whole, name) => VARIABLES.get(name) ?? whole]
];

/**
 * A source with every id replaced by its folder.
 * @param {string} text The text of a script, a workflow or an action.
 * @returns {string}
 */
const spelled = (text) =>
	expandKnown(SPELLINGS.reduce((out, [form, read]) => out.replace(form, read), asRun(text)));

/** Reads a source file with its paths spelled out. */
const readSpelled = (file) => spelled(fs.readFileSync(file, 'utf8'));

module.exports = { readSpelled, spelled };
