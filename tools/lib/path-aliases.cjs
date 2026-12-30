// tools/lib/path-aliases.cjs

/**
 * ==============================================================================
 * MODULE: Path Aliases Of The Site Build
 * DESCRIPTION:
 * `{id}/rest` names a folder of the paths manifest in a page script, which Vite
 * resolves while it builds: `import.meta.glob` takes literal patterns only, so
 * it could not call the reader, and the page ships with no manifest.
 * ==============================================================================
 */

'use strict';

const repoPaths = require('./repo-paths.cjs');

/**
 * One entry of `resolve.alias` per path id.
 * @param {string} [root] The checkout the ids are read in.
 * @returns {{find: RegExp, replacement: string}[]}
 */
function pathAliases(root = repoPaths.REPO_ROOT) {
	return Object.entries(repoPaths.ids).map(([id, folder]) => ({
		find: new RegExp(`^\\{${id.replaceAll('.', '\\.')}\\}(?=/)`),
		replacement: `${root.replaceAll('\\', '/')}/${folder}`
	}));
}

module.exports = { pathAliases };
