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
 * @returns {Map<string, string>} File name to its path below the diagnostics folder.
 */
function diagnosticPlaces(root) {
	const files = fs.readdirSync(path.join(root, repoPaths.rel('tools'), 'diagnostics'), {
		recursive: true
	});
	return new Map(
		files.map((file) => [path.basename(file), file.split(path.sep).join(path.posix.sep)])
	);
}

module.exports = diagnosticPlaces;
