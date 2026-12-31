// tools/test/test-remap-runtime-sdk-roster.cjs

/**
 * ==============================================================================
 * MODULE: Owned Runtime SDK Roster Gate
 * DESCRIPTION:
 * Runs {tools}/build/remap-runtime/tests/remap_runtime_sdk_test.py, which reads every pinned source of
 * the owned remap runtime through the build's own source factory, then
 * {tools}/diagnostics/macos/number-row/tests/repin_reviewed_sources_cases_test.py, which finds the stale
 * pins of the diagnostic receivers.
 *
 * WHY THIS EXISTS: {tools}/build/core_sdk/sdk_source.py pins the size and the
 * SHA-256 of each source. The move of the application folder refreshed the
 * digests and left ten sizes stale, and only the signed dispatch of the runtime
 * build reads them: every lane stayed green while no runtime could be built.
 * The installed-SDK controls pin one of these sources too, and nothing ran the
 * suite that says so: each edit of the build left that pin stale.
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

const TOOLS = path.dirname(__dirname);
const ROSTER = path.join(TOOLS, 'build', 'remap-runtime/tests/remap_runtime_sdk_test.py');
const RECEIVERS = path.join(
	TOOLS,
	'diagnostics',
	'macos/number-row/tests/repin_reviewed_sources_cases_test.py'
);

const roster = spawnSync('python3', ['-I', ROSTER], { encoding: 'utf8' });
assert.equal(
	roster.status,
	0,
	`the owned runtime's SDK source roster is refused:\n${roster.stderr || roster.error}`
);
// An interrupted import would also print nothing; the suite names what it ran.
assert.match(roster.stdout, /SDK portable route controls [1-9]\d*/);

const receivers = spawnSync('python3', [RECEIVERS], { encoding: 'utf8' });
assert.equal(
	receivers.status,
	0,
	`a diagnostic receiver pins a source that changed:\n${receivers.stderr || receivers.error}`
);
assert.match(receivers.stderr, /^Ran [1-9]\d* tests? in /m);
console.log('[remap-runtime-sdk-roster] Every pinned source of the owned runtime is admitted.');
