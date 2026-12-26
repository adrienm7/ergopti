// tools/test/test-remap-runtime-sdk-roster.cjs

/**
 * ==============================================================================
 * MODULE: Owned Runtime SDK Roster Gate
 * DESCRIPTION:
 * Runs {tools}/build/remap-runtime/tests/remap_runtime_sdk_test.py, which reads every pinned source of
 * the owned remap runtime through the build's own source factory.
 *
 * WHY THIS EXISTS: {tools}/build/core_sdk/sdk_source.py pins the size and the
 * SHA-256 of each source. The move of the application folder refreshed the
 * digests and left ten sizes stale, and only the signed dispatch of the runtime
 * build reads them: every lane stayed green while no runtime could be built.
 *
 * FEATURES & RATIONALE:
 * 1. The build's own reader: the suite refuses exactly what the hosted build
 *    refuses, so no second reading of the roster exists here.
 * 2. Linux only: the factory opens its inputs with POSIX descriptors, and the
 *    roster it reads is the same bytes on every OS.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const path = require('node:path');
const { spawnSync } = require('node:child_process');

const SUITE = path.join(
	path.dirname(__dirname),
	'build',
	'remap-runtime/tests/remap_runtime_sdk_test.py'
);

const suite = spawnSync('python3', ['-I', SUITE], { encoding: 'utf8' });
assert.equal(
	suite.status,
	0,
	`the owned runtime's SDK source roster is refused:\n${suite.stderr || suite.error}`
);
// An interrupted import would also print nothing; the suite names what it ran.
assert.match(suite.stdout, /SDK portable route controls [1-9]\d*/);
console.log('[remap-runtime-sdk-roster] Every pinned source of the owned runtime is admitted.');
