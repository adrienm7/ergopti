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
const { withoutPathsStep } = require('../../ci/runner/paths-env.cjs');
const { spelledIds } = require('../../lib/path-literals/spelled.cjs');

/**
 * A source with every id replaced by its folder, without the step that loads them.
 * @param {string} text The text of a script, a workflow or an action.
 * @returns {string}
 */
const spelled = (text) => spelledIds(withoutPathsStep(text));

/** Reads a source file with its paths spelled out. */
const readSpelled = (file) => spelled(fs.readFileSync(file, 'utf8'));

/** The line by which a script loads the generated table: assignments only, no other library. */
const SHELL_LOADER =
	/^\. "\$\(dirname "\$\{BASH_SOURCE\[0\]\}"\)\/[^"]*\/_generated\/paths\.env"$/m;

module.exports = { SHELL_LOADER, readSpelled, spelled };
