// tools/lib/path-literals/spelled.cjs

/**
 * ==============================================================================
 * MODULE: Path Ids Spelled Out
 * DESCRIPTION:
 * Replaces, in the text of any source, each reader of a path id by the path it
 * stands for. What searches sources for a path (the change planner, a contract on
 * a command) then finds one that names its folder by its id.
 *
 * FEATURES & RATIONALE:
 * 1. Every spelling the codemod writes is read back, and nothing else: a source
 *    that names a folder in another way is left as it is.
 * ==============================================================================
 */

'use strict';

const repoPaths = require('../repo-paths.cjs');
const { camelName, upperName } = require('./names.cjs');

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

/** What every form below holds: a text without it has nothing to spell out, and most have not. */
const READER =
	/\{[a-z][\w.]*\}|\bP_[A-Z]|[a-z]Paths?\b|\b(?:rel|abs|expand)\(|repo(?:Rel|Abs|Path)|Get-RepoRel|\.[iI]ds\[/;

/** How each language reads one id, and the text it stands for. */
const SPELLINGS = [
	// A template of JavaScript holds the reader as an expression.
	[
		/\$\{(?:\w+\.)?(?:expand|repoPath(?:Of)*)\('\{([\w.]+)\}'\)\}/g,
		(whole, id) => under(id) ?? whole
	],
	[
		/(?:\w+\.)?(?:expand|repoPath(?:Of)*)\(\s*(['"`])((?:\\.|(?!\1).)*)\1\s*\)/g,
		(_, quote, text) => `${quote}${expandKnown(text)}${quote}`
	],
	[/\(Get-RepoRel -Id '([\w.]+)'(?: -Child '([^']*)')?\)/g, quoted("'")],
	[/\brel\(\s*"([\w.]+)"(?:,\s*"([^"]*)")?,?\s*\)/g, quoted('"')],
	[/(?:\w+\.)?(?:rel|repoRel(?:Of)*)\('([\w.]+)'(?:, '([^']*)')?\)/g, quoted("'")],
	[/(?:\w+\.)?(?:abs|repoAbs(?:Of)*)\('([\w.]+)'(?:, '([^']*)')?\)/g, quoted("'")],
	// What follows the folder may be a name: the call is then a join of that folder.
	[
		/(?:\w+\.)?(?:abs|repoAbs(?:Of)*)\('([\w.]+)', /g,
		(whole, id) => (Object.hasOwn(repoPaths.ids, id) ? `path.join('${repoPaths.rel(id)}', ` : whole)
	],
	// Lua and AutoHotkey index the table by the id, and join what follows to it.
	[
		/(?:require\("core\.text\._generated\.repo_paths"\)|\b\w+)\.[iI]ds\[(["'])([\w.]+)\1\](?:\s*\.{1,2}\s*(?:"([^"\n]*)"|'([^'\n]*)'|\[=*\[([^\]\n]*)))?/g,
		(whole, _quote, id, double, single, long) => {
			const folder = under(id);
			return folder === null ? whole : `"${folder}${double ?? single ?? long ?? ''}"`;
		}
	],
	[/\\\(RepoPaths\.(\w+)\)/g, (whole, name) => CONSTANTS.get(name) ?? whole],
	[
		/format\('\{0\}([^'{}]*)', env\.(P_[A-Z0-9_]+)\)/g,
		(whole, rest, name) => (VARIABLES.has(name) ? `'${VARIABLES.get(name)}${rest}'` : whole)
	],
	// PowerShell writes the folder with the separator of Windows.
	[
		/\$\(\$env:(P_[A-Z0-9_]+)\.Replace\('\/', '\\'\)\)/g,
		(whole, name) => VARIABLES.get(name)?.replaceAll('/', '\\') ?? whole
	],
	[/\$\{(?:\{ env\.)?(P_[A-Z0-9_]+)(?: \})?\}/g, (whole, name) => VARIABLES.get(name) ?? whole]
];

/**
 * A text with every reader of an id replaced by the path it stands for.
 * @param {string} text The text of a source.
 * @returns {string}
 */
const spelledIds = (text) =>
	READER.test(text)
		? expandKnown(SPELLINGS.reduce((out, [form, read]) => out.replace(form, read), text))
		: text;

module.exports = { spelledIds };
