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
const { withoutPathsStep } = require('../../ci/runner/paths-env.cjs');
const { camelName, upperName } = require('../../lib/path-literals/names.cjs');

const VARIABLES = new Map(
	Object.entries(repoPaths.ids).map(([id, folder]) => [`P_${upperName(id)}`, folder])
);
const CONSTANTS = new Map(
	Object.entries(repoPaths.ids).map(([id, folder]) => [camelName(id), folder])
);
const ID = /(?<!\$)\{([\w.]+)\}/g;
const expandKnown = (text) =>
	text.replace(ID, (whole, id) => (Object.hasOwn(repoPaths.ids, id) ? repoPaths.ids[id] : whole));
/** The folder of an id, or null for a name no id has: a fixture may plant its own. */
const under = (id, below) => {
	if (!Object.hasOwn(repoPaths.ids, id)) return null;
	return below ? `${repoPaths.ids[id]}/${below}` : repoPaths.ids[id];
};
/** The text a reader stands for, in the quotes of its language; an unknown id stays. */
const quoted = (quote) => (whole, id, below) => {
	const folder = under(id, below);
	return folder === null ? whole : `${quote}${folder}${quote}`;
};

/** How each language reads one id, and the text it stands for. */
const SPELLINGS = [
	// A template of JavaScript holds the reader as an expression.
	[
		/\$\{(?:\w+\.)?(?:expand|repoPath(?:Of)*)\('\{([\w.]+)\}'\)\}/g,
		(whole, id) => under(id) ?? whole
	],
	[
		/(?:\w+\.)?(?:expand|repoPath(?:Of)*)\((['"`])((?:\\.|(?!\1).)*)\1\)/g,
		(_, quote, text) => `${quote}${expandKnown(text)}${quote}`
	],
	[/\(Get-RepoRel -Id '([\w.]+)'(?: -Child '([^']*)')?\)/g, quoted("'")],
	[/\brel\("([\w.]+)"(?:, "([^"]*)")?\)/g, quoted('"')],
	[/(?:\w+\.)?(?:abs|repoAbs(?:Of)*)\('([\w.]+)'(?:, '([^']*)')?\)/g, quoted("'")],
	// What follows the folder may be a name: the call is then a join of that folder.
	[
		/(?:\w+\.)?(?:abs|repoAbs(?:Of)*)\('([\w.]+)', /g,
		(whole, id) => (Object.hasOwn(repoPaths.ids, id) ? `path.join('${repoPaths.rel(id)}', ` : whole)
	],
	[/\\\(RepoPaths\.(\w+)\)/g, (whole, name) => CONSTANTS.get(name) ?? whole],
	[
		/format\('\{0\}([^'{}]*)', env\.(P_[A-Z0-9_]+)\)/g,
		(whole, rest, name) => (VARIABLES.has(name) ? `'${VARIABLES.get(name)}${rest}'` : whole)
	],
	[/\$\{(?:\{ env\.)?(P_[A-Z0-9_]+)(?: \})?\}/g, (whole, name) => VARIABLES.get(name) ?? whole]
];

/**
 * A source with every id replaced by its folder.
 * @param {string} text The text of a script, a workflow or an action.
 * @returns {string}
 */
const spelled = (text) =>
	expandKnown(
		SPELLINGS.reduce((out, [form, read]) => out.replace(form, read), withoutPathsStep(text))
	);

/** Reads a source file with its paths spelled out. */
const readSpelled = (file) => spelled(fs.readFileSync(file, 'utf8'));

/** The line by which a script loads the generated table: assignments only, no other library. */
const SHELL_LOADER =
	/^\. "\$\(dirname "\$\{BASH_SOURCE\[0\]\}"\)\/[^"]*\/_generated\/paths\.env"$/m;

module.exports = { SHELL_LOADER, readSpelled, spelled };
