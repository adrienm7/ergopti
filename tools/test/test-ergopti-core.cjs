// tools/test/test-ergopti-core.cjs

/**
 * ==============================================================================
 * MODULE: Shared Rust Core Tests
 * DESCRIPTION:
 * Runs the tests of the shared Rust core (`cargo test`), which replay its
 * shared case files, so every system's adapter and the core answer the same.
 * The check declares cargo as its host prerequisite; a host without it defers
 * the check, and hosted CI must have it.
 *
 * ROOT CAUSE GUARDED:
 * The phones' sums had drifted apart in two languages while each kept its own
 * tests; the core is the one implementation, so its cases must run on every
 * push.
 *
 * USAGE: npm run test:ergopti-core
 * ==============================================================================
 */

'use strict';

const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const repoPaths = require('../lib/repo-paths.cjs');

const MANIFEST = path.join(
	repoPaths.REPO_ROOT,
	repoPaths.rel('packages'),
	'core',
	'ergopti-core',
	'Cargo.toml'
);

const run = spawnSync('cargo', ['test', '--release', '--manifest-path', MANIFEST], {
	stdio: 'inherit'
});
if (run.error) throw run.error;
process.exit(run.status ?? 1);
