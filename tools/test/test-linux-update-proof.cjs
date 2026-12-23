// tools/test/test-linux-update-proof.cjs

/**
 * ==============================================================================
 * MODULE: Linux Update Proof Wiring
 * DESCRIPTION:
 * The update of the published Linux releases runs once per pipeline, on the
 * package of that run. This runs the proof's own decisions on any host and
 * checks what makes its verdict count.
 *
 * FEATURES & RATIONALE:
 * 1. The Python tests run for real: the choice of releases, what the local
 *    GitHub serves and each way the verdict turns red.
 * 2. The log lines the proof waits for are checked in the daemon's sources: a
 *    reworded line would leave it refusing a good update.
 * 3. The job hands it the package the build job uploaded and no secret.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const { appPath } = require('../lib/paths.cjs');
const { proofStep, readProof, runDecisions } = require('./lib/update-proof.cjs');

const read = (file) => fs.readFileSync(file, 'utf8');

const proof = readProof('linux_update_proof.py');
const daemon = read(appPath('linux', 'ergopti_hotstrings.lua'));
const bytecode = read(appPath('linux', 'core/lifecycle/engine/bytecode_package.lua'));
assert.match(proof, /daemon starting \(version \{NEW_VERSION\},/);
assert.match(
	daemon,
	/daemon starting \(version %s,/,
	'the daemon names its version when it starts'
);
const fastStart = /"fast_start": "([^"]+)" in logs/.exec(proof)[1];
assert.ok(bytecode.includes(fastStart), 'the daemon says when it loads the prepared modules');

const step = proofStep('ci-linux.yml', 'linux_update_proof.py');
assert.match(step, /"pkg\/\$LINUX_BUNDLE_ASSET"/, 'on the package of this run');

runDecisions('Linux update proof decisions', [
	'published_releases_test.py',
	'linux_update_proof_test.py'
]);
console.log('test-linux-update-proof: the published releases update to the package of the run.');
