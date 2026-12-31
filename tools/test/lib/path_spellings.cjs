// tools/test/lib/path_spellings.cjs

/**
 * ==============================================================================
 * MODULE: Path Spellings
 * DESCRIPTION:
 * Builds the ways a source can spell a path (a climb, a chain of parents, a
 * list of quoted parts), for the tests whose examples must show one.
 *
 * WHY THIS EXISTS:
 * No path of this repository is written in its code. A test of a tool that
 * rewrites such paths still has to feed it some, so the examples are built
 * here from the paths manifest and from counts.
 * ==============================================================================
 */

'use strict';

const repoPaths = require('../../lib/repo-paths.cjs');

/**
 * A climb of some folders: up(2) is two parent steps, with the last separator.
 * @param {number} count Folders to climb.
 * @param {string} [separator] What stands between two folders.
 * @returns {string}
 */
const up = (count, separator = '/') => `..${separator}`.repeat(count);

/**
 * The same climb as pathlib spells it.
 * @param {number} count The index given to `parents`.
 * @returns {string}
 */
const parents = (count) => `.parents[${count}]`;

/**
 * A folder as a list of quoted parts, the way path.join or pathlib takes it.
 * @param {string} folder A path, whose leading {id} is read from the manifest.
 * @param {object} [style]
 * @param {string} [style.quote] The quote around each part.
 * @param {string} [style.between] What stands between two parts.
 * @returns {string}
 */
const parts = (folder, { quote = "'", between = ', ' } = {}) =>
	repoPaths
		.expand(folder)
		.split('/')
		.filter(Boolean)
		.map((part) => `${quote}${part}${quote}`)
		.join(between);

module.exports = { parents, parts, up };
