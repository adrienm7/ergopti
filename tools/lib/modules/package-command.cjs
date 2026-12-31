// tools/lib/modules/package-command.cjs

/**
 * ==============================================================================
 * MODULE: Package Move Command
 * DESCRIPTION:
 * What the command line of move-to-package.cjs asks for. Alone, a move leaves the
 * whole tree regenerated; as one of several, it regenerates only what the next one
 * reads, because replay-moves.cjs settles the rest once.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');
const { cliOption } = require('../host/cli-option.cjs');
const repoPaths = require('../repo-paths.cjs');

/**
 * Reads the command line.
 * @param {string[]} argv Command-line arguments.
 * @returns {{prepared: string, isApplied: boolean, movesFile: string|undefined}}
 */
function readOptions(argv) {
	const folders = argv.filter((arg) => !arg.startsWith('--'));
	const unknown = argv.filter((arg) => arg.startsWith('--') && !/^--(apply$|moves=.)/.test(arg));
	if (folders.length !== 1 || unknown.length)
		throw new Error('usage: move-to-package.cjs <prepared folder> [--apply [--moves=<file>]]');
	const isApplied = argv.includes('--apply');
	return { prepared: path.resolve(folders[0]), isApplied, movesFile: cliOption('moves') };
}

/**
 * The generators a move runs: all of them, or those of the mounts alone, which a
 * later move reads; the other projections then wait for the last move.
 * @param {boolean} isPartOfSeveral
 * @returns {string[]} Their absolute paths.
 */
const generatorsOf = (isPartOfSeveral) =>
	isPartOfSeveral
		? [
				repoPaths.abs('tools.build', 'mounts/build-module-mounts.cjs'),
				repoPaths.abs('tools.build', 'mounts/build-generated-mounts.cjs')
			]
		: [repoPaths.abs('tools.build', 'generators/gen-all.cjs')];

module.exports = { generatorsOf, readOptions };
