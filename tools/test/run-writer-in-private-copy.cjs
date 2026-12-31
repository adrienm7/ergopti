// tools/test/run-writer-in-private-copy.cjs

/**
 * ==============================================================================
 * MODULE: Run a Repository Writer in a Private Copy
 * DESCRIPTION:
 * Runs a command that regenerates committed files, such as `npm run gen`, as a
 * check: in a private copy of the working tree, never on the tree itself.
 *
 * ROOT CAUSE ENCODED:
 * `npm run gen` was a check of its own. It left the real tree regenerated, so
 * a drift check that had just failed on a stale file passed when it ran again,
 * and a push with two stale files went through (2026-12-24).
 *
 * USAGE:
 *   npm run test:run-writer-in-private-copy                    every generator
 *   npm run test:run-writer-in-private-copy generators/build-domain.cjs   another build script
 * ==============================================================================
 */

'use strict';

const { abs, rel } = require('#paths');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { runIsolatedCoverage } = require('./test-drift-guard-covers-every-output.cjs');

const [script = 'generators/gen-all.cjs'] = process.argv.slice(2);
// The copy has no history: a build stamps the commit of the tree it was copied from.
const head = spawnSync('git', ['rev-parse', 'HEAD'], {
	cwd: abs('tools'),
	encoding: 'utf8',
	windowsHide: true
});
if (head.status !== 0) {
	console.error(`[ERROR] the current commit cannot be read: ${head.stderr || head.error?.message}`);
	process.exit(1);
}
const result = runIsolatedCoverage({
	probe: ({ root }) =>
		spawnSync(process.execPath, [path.join(root, rel('tools.build'), script)], {
			cwd: root,
			env: { ...process.env, ERGOPTI_BUILD_COMMIT: head.stdout.trim() },
			stdio: 'inherit',
			windowsHide: true
		})
});
if (result.error) console.error(`[ERROR] ${script} did not run: ${result.error.message}`);
else if (result.signal) console.error(`[ERROR] ${script} was stopped by ${result.signal}.`);
process.exitCode = result.status ?? 1;
