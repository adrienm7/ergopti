// tools/lib/path-literals/loader.cjs

/**
 * ==============================================================================
 * MODULE: Path Reader Loaders
 * DESCRIPTION:
 * Adds the line that loads the generated paths to a shell or PowerShell tool
 * that spells a path before it loads them. Only the tools get it: they always
 * run from a checkout, beside the reader, whereas a driver script may be
 * installed or piped alone.
 *
 * FEATURES & RATIONALE:
 * 1. The line finds the reader from the script's own folder, so it needs no
 *    variable of the script and can stand above every use.
 * 2. A shell needs BASH_SOURCE for that, so a script for another shell is left.
 * 3. A later load of the same file at the top level goes: the new one covers it.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');

/** A line of a script, as a pattern of the start of the script's own work. */
const LOADERS = Object.freeze({
	shell: {
		applies: (text) => /^#!.*\bbash\b/.test(text) || text.includes('BASH_SOURCE'),
		start: /^set [-+][a-z].*\n/m,
		later: /^(?:# shellcheck source=.*\n)?\. "[^"\n]*\/_generated\/paths\.env"\n/m,
		line: (folder) =>
			`# shellcheck source=/dev/null\n. "$(dirname "\${BASH_SOURCE[0]}")/${folder}/_generated/paths.env"\n`
	},
	powershell: {
		applies: () => true,
		start: /^\$ErrorActionPreference = .*\n/m,
		later: /^Import-Module .*RepoPaths\.psm1.*\n/m,
		line: (folder) => `Import-Module (Join-Path $PSScriptRoot '${folder}/RepoPaths.psm1')\n`
	}
});

/**
 * Loads the paths at the start of a tool's work.
 * @param {{rel: string, text: string, language: string}} file The script.
 * @param {Record<string, string>} ids Each path id and its folder.
 * @returns {string} The same text when it cannot or need not be done.
 */
function withLoader({ rel, text, language }, ids) {
	const loader = LOADERS[language];
	if (!loader || !rel.startsWith(`${ids.tools}/`) || !loader.applies(text)) return text;
	const folder = path.posix.relative(path.posix.dirname(rel), ids['tools.lib']);
	const line = loader.line(folder);
	const start = loader.start.exec(text);
	if (!start || text.includes(line)) return text;
	const at = start.index + start[0].length;
	const after = text.slice(at);
	const later = loader.later.exec(after);
	return text.slice(0, at) + line + (later ? after.replace(later[0], () => '') : after);
}

module.exports = { withLoader };
