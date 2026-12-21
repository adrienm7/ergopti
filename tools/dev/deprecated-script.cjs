// tools/dev/deprecated-script.cjs

/**
 * ==============================================================================
 * MODULE: Deprecated npm Script Warning
 * DESCRIPTION:
 * A deprecated root npm script runs `node <this file>
 * <id> && <its command>`: this prints the entry of manifest/deprecations.json
 * (what replaces the script, from which version it goes) on stderr, then
 * lets the command run, so a caller sees the warning for a whole major
 * version before the script is removed.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');

const ROOT = repoPaths.REPO_ROOT;
const id = process.argv[2];
const register = JSON.parse(
	fs.readFileSync(path.join(ROOT, 'manifest', 'deprecations.json'), 'utf8')
);
const entry = register.deprecations.find((d) => d.id === id && d.kind === 'npm-script');
if (!entry) {
	console.error(
		`deprecated-script: no npm-script deprecation « ${id} » in manifest/deprecations.json`
	);
	process.exit(1);
}
console.error(
	`warning: npm run ${entry.name} is deprecated since ${entry.since} and goes in ${entry.removal}; use ${entry.replacement}.`
);
