// tools/test/mutation/tools/diagnostics/owned-program-notice-files.test.js

/**
 * ==============================================================================
 * MODULE: Owned Program Notice File Tests
 * DESCRIPTION: owned_program_xctest_notice.cjs qualifies a complete run read
 * from its verdict and transcript files.
 * ==============================================================================
 */

import test from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const h = require('./lib/harness.cjs');
const swift = h.fresh('swift_xctest_evidence.cjs');
const notice = require(h.diagnostics('owned_program_xctest_notice.cjs'));

const METHODS = [
	'testLiteralRawUnicodeArgumentsRemainHeldUntilActivation',
	'testSourceChangeBeforeActivationCannotProduceSideEffect',
	'testIndependentPOSIXScriptWithUnicodePathPreservesLiteralArgumentsAndPrivateStreams',
	'testCancelledHeldPayloadNeverActivates',
	'testSymlinkTargetChangedToFIFOCannotBlockCancellationOrExecutePayload',
	'testLeaderExitCannotSettleTermResistantOutputtingDescendant',
	'testLargePrivateStreamsNeverReachControlPipesAndNonzeroStatusIsExact',
	'testEOFWhileExitedLeaderHasLiveDescendantStillProvesGroupRetirement',
	'testEOFBeforeActivationCancelsPhysicalHeldChild',
	'testEOFBeforeAnyRequestReturnsProvenConstructorRefusal',
	'testIncompleteRequestThenEOFReturnsProvenConstructorRefusal',
	'testMissingExecutableReturnsClosedConstructorRefusal',
	'testExistingSymlinkedCanonicalSourceStillAdmitsRawPreimage',
	'testMalformedRequestsAndReceiptsFailClosedWithoutQuotingSecrets'
];

test('a complete run read from its two files is qualified', (t) => {
	const out = h.tmp(t);
	const transcript = h.text(h.run({ OwnedProgramWorkerTests: METHODS }, { root: 'All tests' }));
	const verdict = JSON.stringify(swift.evaluate(transcript, 0, 0));
	const logged = [];
	const args = [h.write(out, 'v.json', verdict), h.write(out, 'log', transcript), h.SOURCE];
	assert.equal(
		notice.main(args, (line) => logged.push(line)),
		0
	);
	assert.equal(logged.length, 1);
	assert.match(logged[0], /^::notice /);
	assert.match(logged[0], /own_qualified=true; root_xctest_qualified=true;/);
});
