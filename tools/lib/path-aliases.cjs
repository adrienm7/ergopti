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

/** @type {{find: RegExp, replacement: string}[]} One entry of `resolve.alias` per id. */
const PATH_ALIASES = Object.entries(repoPaths.ids).map(([id, folder]) => ({
	find: new RegExp(`^\\{${id.replaceAll('.', '\\.')}\\}(?=/)`),
	replacement: `${repoPaths.REPO_ROOT.replaceAll('\\', '/')}/${folder}`
}));

module.exports = { PATH_ALIASES };
