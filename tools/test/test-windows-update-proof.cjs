// tools/test/test-windows-update-proof.cjs

/**
 * ==============================================================================
 * MODULE: Windows Update Proof Wiring
 * DESCRIPTION:
 * The update of the published Windows applications runs once per pipeline, on
 * the application of that run. This runs the proof's own decisions on any host
 * and checks what makes its verdict count.
 *
 * FEATURES & RATIONALE:
 * 1. The Python tests run for real: each click and each way the verdict turns
 *    red.
 * 2. The log lines the proof waits for are checked in the sources: a reworded
 *    line would leave it refusing a good update.
 * 3. The job runs it unconditionally, on the application it downloaded, with no
 *    secret.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const { appPath } = require('../lib/paths.cjs');
const { proofStep, readProof, runDecisions } = require('./lib/update-proof.cjs');

const read = (file) => fs.readFileSync(file, 'utf8');

const proof = readProof('windows_update_proof.py');
const updater = read(appPath('windows', 'updater/engine/self_update.ahk'));
assert.match(proof, /OFFER_LINE = f"New release available: \{NEW_TAG\}"/);
assert.match(updater, /"New release available: \{1\}/, 'the updater names the release it found');
const swap = /SWAP_LINE = "([^"]+)"/.exec(proof)[1];
assert.ok(updater.includes(swap), 'the old application says when it gives its place');
const ready = /READY_LINE = "([^"]+)"/.exec(proof)[1];
const entry = fs
	.readdirSync(appPath('windows'))
	.filter((name) => name.endsWith('.ahk'))
	.map((name) => read(appPath('windows', name)))
	.join('\n');
assert.ok(entry.includes(ready), 'the application says when its start is finished');

const step = proofStep('ci-windows.yml', 'windows_update_proof.py');
assert.match(step, /"\$RUNNER_TEMP\/package\//, 'on the application of this run');
assert.doesNotMatch(step, /\n {8}if:/, 'whatever the run');

assert.match(step, / run --disposable /, 'after the steps that started it on this runner');

runDecisions('Windows update proof decisions', ['windows_update_proof_test.py']);
console.log('test-windows-update-proof: the published applications update to the one of the run.');
