// tools/test/lib/diagnostic-places.cjs

/**
 * ==============================================================================
 * MODULE: Diagnostic Places
 * DESCRIPTION:
 * Where each diagnostic tool is, by its file name: the tools are sorted into
 * folders by subject, and a check that reads them all by name asks here.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../../lib/repo-paths.cjs');

/**
 * The place of every diagnostic tool of a checkout.
 * @param {string} root The checkout.
 * @returns {{names: string[], placeOf: (name: string) => string|undefined}} The file names,
 *   and the path of each below the diagnostics folder.
 */
function diagnosticPlaces(root) {
	const files = fs.readdirSync(path.join(root, repoPaths.rel('tools'), 'diagnostics'), {
		recursive: true
	});
	const places = new Map(
		files.map((file) => [path.basename(file), file.split(path.sep).join(path.posix.sep)])
	);
	return { names: [...places.keys()], placeOf: (name) => places.get(name) };
}

module.exports = diagnosticPlaces;
