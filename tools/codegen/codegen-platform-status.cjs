// tools/codegen/codegen-platform-status.cjs

/**
 * ==============================================================================
 * MODULE: Platform Status Codegen
 * DESCRIPTION:
 * Writes the maturity of the app on a platform between the
 * `<!-- platform-status:<os> -->` markers of the documents that mention it. The
 * value comes from platform_parity.toml through {tools.lib}/platform-status.cjs.
 *
 * WHY THIS EXISTS:
 * The README and the release notes kept the former maturity of Linux long after
 * the site's badge had moved on: each had typed the word. These documents are
 * written by hand and formatted by Prettier, so this is no registered generator:
 * test-platform-status.cjs, which always runs, fails when a marker is stale.
 *
 * USAGE:  node {tools.codegen}/codegen-platform-status.cjs [--check]
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const { fillMarkers } = require('../lib/platform-status.cjs');

/** The documents that mention a maturity. */
const OUTPUTS = Object.freeze([
	'README.md',
	`${repoPaths.expand('{ergoptia}')}/README.md`,
	repoPaths.rel('docs', 'development.md')
]);

if (require.main === module) {
	for (const file of OUTPUTS) {
		const absolute = path.join(repoPaths.REPO_ROOT, file);
		const before = fs.readFileSync(absolute, 'utf8');
		const after = fillMarkers(before);
		if (after === before) continue;
		if (process.argv.includes('--check'))
			throw new Error(`${file} is stale; run npm run gen:platform-status`);
		fs.writeFileSync(absolute, after);
	}
}

module.exports = Object.freeze({ OUTPUTS });
