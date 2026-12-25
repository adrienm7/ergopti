// tools/test/mutation/tools/diagnostics/owned-program-notice.test.js

/**
 * ==============================================================================
 * MODULE: Owned Program Notice Tests
 * DESCRIPTION: The fourteen-method receipts, verdict cross-check and closed
 * notice of owned_program_xctest_notice.cjs.
 * ==============================================================================
 */

import test from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const { MODULE } = require('./lib/harness.cjs');
const h = require('./lib/harness.cjs');
const { EXPIRY, SOURCE, STABLE_ID, fakeQualification } = require('./lib/fake-qualification.cjs');
const state = fakeQualification({ owned: null });
const swift = h.fresh('swift_xctest_evidence.cjs');
const notice = require(h.diagnostics('owned_program_xctest_notice.cjs'));

const SUITE = 'OwnedProgramWorkerTests';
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
const [FIRST, SECOND] = METHODS;
const darwin = (method) => `-[${MODULE}Tests.${SUITE} ${method}]`;
const full = (methods = METHODS, extra = {}) =>
	h.text(h.run({ [SUITE]: methods, ...extra }, { root: 'All tests' }));
const verdictOf = (transcript, a = 0, b = 0, ...rest) =>
	swift.evaluate(transcript, a, b, undefined, ...rest);
const judge = (transcript, a = 0, b = 0) => notice.judge(verdictOf(transcript, a, b), transcript);
const COMPLETE = {
	own_qualified: true,
	root_qualified: true,
	expected: 14,
	started: 14,
	completed: 14,
	passed: 14,
	unexecuted: 0,
	skipped: 0,
	failed: 0,
	duplicate: 0,
	unexpected: 0,
	ordering: 0,
	reason: 'own-receipts-complete',
	script: 0,
	capture: 0,
	collector: 0
};
const INVALID = {
	own_qualified: false,
	root_qualified: false,
	expected: 14,
	started: 'unknown',
	completed: 'unknown',
	passed: 'unknown',
	unexecuted: 'unknown',
	skipped: 0,
	failed: 0,
	duplicate: 0,
	unexpected: 0,
	ordering: 0,
	reason: 'invalid-evidence',
	script: 'unknown',
	capture: 'unknown',
	collector: 'unknown'
};

test('the fourteen methods qualify both the class and the root', () => {
	assert.deepEqual(judge(full()), COMPLETE);
	const dotted = full().replace(
		new RegExp(`-\\[${MODULE}Tests\\.(\\w+) (\\w+)\\]`, 'g'),
		`${MODULE}Tests.$1.$2`
	);
	assert.deepEqual(judge(dotted), COMPLETE);
});

test('other suites do not count but keep the root honest', () => {
	assert.deepEqual(judge(full(METHODS, { Other: ['testX'] })), COMPLETE);
});

test('a missing method is unexecuted', () => {
	assert.deepEqual(judge(full(METHODS.slice(1))), {
		...COMPLETE,
		own_qualified: false,
		started: 13,
		completed: 13,
		passed: 13,
		unexecuted: 1,
		reason: 'own-receipts-incomplete'
	});
});

test('a failing own qualification is independent of the root', () => {
	const failing = full(METHODS, { Other: ['testX'] }).replace("testX]' passed", "testX]' failed");
	const result = judge(failing, 1, 0);
	assert.equal(result.own_qualified, true);
	assert.equal(result.root_qualified, false);
	assert.deepEqual([result.script, result.capture, result.collector], [1, 0, 1]);
	for (const [a, b] of [
		[0, 1],
		[2, 0]
	]) {
		assert.equal(judge(full(), a, b).root_qualified, false);
		assert.equal(judge(full(), a, b).own_qualified, true);
	}
	const extra = judge(full() + 'error: late\n');
	assert.deepEqual([extra.own_qualified, extra.root_qualified, extra.collector], [true, false, 1]);
});

test('failed, skipped, duplicate, unexpected and misordered receipts are counted', () => {
	const base = (lines) => judge(h.text(lines));
	const good = () => h.run({ [SUITE]: METHODS }, { root: 'All tests' });
	const passLine = good().findIndex((line) => line.includes(`${FIRST}]' passed`));
	for (const [verdict, key] of [
		['failed', 'failed'],
		['skipped', 'skipped']
	]) {
		const lines = good();
		lines[passLine] = lines[passLine].replace(' passed ', ` ${verdict} `);
		const result = base(lines);
		assert.equal(result[key], 1);
		assert.equal(result[key === 'failed' ? 'skipped' : 'failed'], 0);
		assert.deepEqual([result.passed, result.completed, result.own_qualified], [13, 14, false]);
	}
	const restarted = good();
	restarted.splice(passLine, 0, restarted[passLine - 1]);
	const twiceStarted = base(restarted);
	assert.deepEqual(
		[twiceStarted.duplicate, twiceStarted.ordering, twiceStarted.own_qualified],
		[1, 1, false]
	);
	const reended = good();
	reended.splice(passLine, 0, reended[passLine]);
	const twiceEnded = base(reended);
	assert.deepEqual([twiceEnded.duplicate, twiceEnded.ordering, twiceEnded.passed], [1, 1, 13]);
	const early = good();
	[early[passLine - 1], early[passLine]] = [early[passLine], early[passLine - 1]];
	assert.equal(base(early).ordering, 1);
	assert.equal(base(early).own_qualified, false);
	const stray = base([...good(), `Test Case '${darwin('testNew')}' started.`]);
	assert.deepEqual([stray.unexpected, stray.own_qualified], [1, false]);
	// Another spelling of the owned class is never ignored.
	const odd = base([...good(), `Test Case 'x ${SUITE} y' started.`]);
	assert.equal(odd.unexpected, 1);
	for (const name of [`x${darwin(FIRST)}`, `${darwin(FIRST)}x`, `x${MODULE}Tests.${SUITE}.testA`])
		assert.equal(base([...good(), `Test Case '${name}' started.`]).unexpected, 1, name);
	assert.equal(
		base([...good(), `Test Case '${MODULE}Tests.${SUITE}.testA x' started.`]).unexpected,
		1
	);
	// Only whole frames are receipts.
	for (const line of [
		`x Test Case '${darwin('testNew')}' started.`,
		`Test Case '${darwin('testNew')}' started. x`,
		`x Test Case '${darwin('testNew')}' passed (1 seconds).`
	])
		assert.equal(base([...good(), line]).unexpected, 0, line);
	const never = base(good().filter((line) => !line.includes(SECOND)));
	assert.equal(never.unexecuted, 1);
	const startedOnly = base([...good().filter((line) => !line.includes(`${SECOND}]' passed`))]);
	assert.deepEqual(
		[startedOnly.started, startedOnly.completed, startedOnly.passed, startedOnly.unexecuted],
		[14, 13, 13, 0]
	);
});

test('a tampered or malformed verdict is invalid evidence', () => {
	const transcript = full() + "error: one\n/r/a.swift:2: error: two\nTest Case 'n' failed (1 s)\n";
	const good = () => verdictOf(transcript);
	assert.equal(notice.judge(good(), transcript).reason, 'own-receipts-complete');
	const tamper = (change) => {
		const verdict = structuredClone(good());
		change(verdict);
		return notice.judge(verdict, transcript);
	};
	const changes = {
		schema: (v) => (v.schema_version = 2),
		complete_type: (v) => (v.complete = 'false'),
		complete: (v) => (v.complete = !v.complete),
		script_type: (v) => (v.script_status = '0'),
		script_fraction: (v) => (v.script_status = 0.5),
		script_range: (v) => (v.script_status = 256),
		tee_negative: (v) => (v.tee_status = -1),
		exit: (v) => (v.exit_status = 0),
		exit_type: (v) => (v.exit_status = '1'),
		failures_type: (v) => (v.failures = {}),
		failures_short: (v) => v.failures.pop(),
		failure_null: (v) => (v.failures[0] = null),
		failure_array: (v) => (v.failures[0] = Object.assign([], v.failures[0])),
		failure_key: (v) => (v.failures[0].extra = 1),
		failure_message: (v) => (v.failures[0].message += 'x'),
		failure_file: (v) => (v.failures[1].file = 'other'),
		failure_empty_file: (v) => (v.failures[1].file = ''),
		failure_line: (v) => (v.failures[1].line = 3),
		failure_extra_file: (v) => (v.failures[0].file = 'a'),
		tests_type: (v) => (v.completed_tests = {}),
		tests_short: (v) => v.completed_tests.pop(),
		test_null: (v) => (v.completed_tests[0] = null),
		test_name: (v) => (v.completed_tests[0].name = 'x'),
		test_name_type: (v) => (v.completed_tests[0].name = 1),
		test_result: (v) => (v.completed_tests[0].result = 'skipped'),
		test_result_word: (v) => (v.completed_tests[0].result = 'ok'),
		summary_null: (v) => (v.summary = null),
		summary_tests: (v) => v.summary.tests++,
		summary_failures: (v) => v.summary.failures++,
		summary_unexpected: (v) => v.summary.unexpected++,
		qualification: (v) => (v.qualification = {}),
		brew: (v) => (v.brew_qualification = {}),
		owned: (v) => (v.owned_runtime_qualification = {})
	};
	// A verdict refused for its shape echoes nothing; a mismatch echoes its statuses.
	const shape = [
		'schema',
		'complete_type',
		'script_type',
		'script_fraction',
		'script_range',
		'tee_negative',
		'exit_type',
		'failures_type',
		'tests_type',
		'test_null',
		'test_name_type',
		'test_result_word'
	];
	for (const [label, change] of Object.entries(changes)) {
		const exit = label === 'exit' ? 0 : 1;
		const echoed = shape.includes(label)
			? INVALID
			: { ...INVALID, script: 0, capture: 0, collector: exit };
		assert.deepEqual(tamper(change), echoed, label);
	}
	assert.deepEqual(notice.judge(null, transcript), INVALID);
	assert.deepEqual(notice.judge(good(), undefined), INVALID);
	assert.deepEqual(notice.judge(good(), Buffer.from(transcript)), INVALID);
});

test('a verdict without summary matches only a transcript without one', () => {
	const transcript = `Test Case '${darwin(FIRST)}' started.\n`;
	const verdict = verdictOf(transcript);
	assert.equal(verdict.summary, null);
	assert.equal(notice.judge(verdict, transcript).reason, 'own-receipts-incomplete');
	const invented = { ...verdict, summary: { tests: 0, failures: 0, unexpected: 0 } };
	assert.deepEqual(notice.judge(invented, transcript), {
		...INVALID,
		script: 0,
		capture: 0,
		collector: 1
	});
});

test('a deferred run never qualifies the root', () => {
	const receipt = {
		mode: 'deferred',
		profile_id: STABLE_ID,
		expires_at: EXPIRY,
		artifact: { methods: { P: ['testP'] }, path: 'x/B.swift', name: 'testB' }
	};
	const env = { GITHUB_SHA: SOURCE };
	const selected = h.text(h.run({ [SUITE]: METHODS }));
	const scenarios = [
		[swift.pacQualification({ ...receipt, profile_id: 'auto' }, env, new Date(0)), null],
		[
			swift.pacQualification({ ...receipt, mode: 'full' }, env, new Date(0)),
			swift.brewQualification(receipt, env, new Date(0))
		]
	];
	state.owned = {
		id: STABLE_ID,
		expires_at: EXPIRY,
		scopes: { 'macos-owned-runtime': { methods: { O: ['testO'] } } }
	};
	scenarios.push([
		swift.pacQualification({ ...receipt, mode: 'full' }, env, new Date(0)),
		swift.brewQualification({ ...receipt, mode: 'full' }, env, new Date(0))
	]);
	for (const [admission, brewAdmission] of scenarios) {
		const verdict = verdictOf(selected, 0, 0, admission, brewAdmission);
		assert.equal(verdict.complete, true);
		const result = notice.judge(verdict, selected, admission, brewAdmission);
		assert.equal(result.own_qualified, true);
		assert.equal(result.root_qualified, false);
	}
});

const line = (level, sha, r) =>
	`::${level} title=Owned program native XCTest::sha=${sha}; own_qualified=${r.own_qualified}; root_xctest_qualified=${r.root_qualified}; expected=14; started=${r.started}; completed=${r.completed}; passed=${r.passed}; unexecuted=${r.unexecuted}; skipped=${r.skipped}; failed=${r.failed}; duplicate=${r.duplicate}; unexpected=${r.unexpected}; ordering=${r.ordering}; script=${r.script}; capture=${r.capture}; collector=${r.collector}; reason=${r.reason}.`;
const UNAVAILABLE = { ...INVALID, reason: 'input-unavailable' };

/** Writes the verdict and transcript files of one run. */
function files(t, transcript) {
	const directory = h.tmp(t);
	const log = h.write(directory, 'log', transcript);
	const verdict = h.write(directory, 'verdict', JSON.stringify(verdictOf(transcript)));
	return { directory, log, verdict };
}

test('main prints one closed notice and returns the own verdict', (t) => {
	const { log, verdict, directory } = files(t, full());
	const logs = [];
	const call = (args) => notice.main(args, (text) => logs.push(text));
	assert.equal(call([verdict, log, SOURCE]), 0);
	assert.equal(logs.pop(), line('notice', SOURCE, COMPLETE));
	const partial = files(t, full(METHODS.slice(1)));
	assert.equal(call([partial.verdict, partial.log, SOURCE]), 1);
	assert.match(logs.pop(), /^::warning title=.*own_qualified=false;/);
	assert.equal(call([directory + '/none', log, SOURCE]), 1);
	assert.equal(logs.pop(), line('warning', SOURCE, INVALID));
	assert.equal(call([log, log, SOURCE]), 1);
	assert.equal(logs.pop(), line('warning', SOURCE, INVALID));
});

test('main needs a validated commit and a closed argument shape', (t) => {
	const { log, verdict } = files(t, full());
	const logs = [];
	const call = (args) => notice.main(args, (text) => logs.push(text));
	const three = [verdict, log, SOURCE];
	const P = '--pac-qualification-receipt';
	const B = '--brew-qualification-receipt';
	for (const args of [
		[verdict, log, 'x' + SOURCE],
		[verdict, log, SOURCE + 'x'],
		[verdict, log, SOURCE.slice(1)],
		[verdict, log],
		[...three, P],
		[...three, B, log],
		[...three, P, log, B],
		[...three, P, log, P, log],
		[...three, B, log, B, log],
		[...three, P, log, B, log, B, log]
	]) {
		assert.equal(call(args), 1, args.join(' '));
		assert.equal(logs.pop(), line('warning', 'unknown', UNAVAILABLE), args.join(' '));
	}
});

test('main loads the optional receipts', (t) => {
	h.patch(t, process.env, { GITHUB_SHA: SOURCE });
	state.owned = null;
	const receipt = (mode) =>
		JSON.stringify({
			mode,
			profile_id: STABLE_ID,
			expires_at: EXPIRY,
			artifact: { methods: { P: ['testP'] }, path: 'x/B.swift', name: 'testB' }
		});
	const directory = h.tmp(t);
	const selected = h.text(h.run({ [SUITE]: METHODS }));
	const pac = h.write(directory, 'pac', receipt('full'));
	const brew = h.write(directory, 'brew', receipt('deferred'));
	const admissions = [swift.readPacQualification(pac), swift.readBrewQualification(brew)];
	const log = h.write(directory, 'log', selected);
	const verdict = h.write(
		directory,
		'verdict',
		JSON.stringify(verdictOf(selected, 0, 0, ...admissions))
	);
	const logs = [];
	const call = (...extra) =>
		notice.main([verdict, log, SOURCE, ...extra], (text) => logs.push(text));
	const P = '--pac-qualification-receipt';
	const B = '--brew-qualification-receipt';
	assert.equal(call(P, pac, B, brew), 0);
	assert(logs.pop().includes('root_xctest_qualified=false'));
	assert.equal(call(P, pac), 1);
	assert(logs.pop().includes('reason=invalid-evidence'));
	const plain = files(t, full());
	assert.equal(
		notice.main([plain.verdict, plain.log, SOURCE, P, pac], (text) => logs.push(text)),
		0
	);
	assert.equal(logs.pop(), line('notice', SOURCE, COMPLETE));
});

test('main defaults to the process arguments and console', (t) => {
	const logs = [];
	t.mock.method(console, 'log', (text) => logs.push(text));
	const { log, verdict } = files(t, full());
	h.patch(t, process, { argv: ['node', 'script', verdict, log, SOURCE] });
	assert.equal(notice.main(), 0);
	assert.equal(logs[0], line('notice', SOURCE, COMPLETE));
});

test('the command line exits with the own verdict', (t) => {
	const { log, verdict } = files(t, full());
	const good = h.cli('owned_program_xctest_notice.cjs', [verdict, log, SOURCE]);
	assert.equal(good.status, 0);
	assert.equal(good.stdout, line('notice', SOURCE, COMPLETE) + '\n');
	assert.equal(h.cli('owned_program_xctest_notice.cjs', []).status, 1);
});

test('the widest exit status is evidence', () => {
	const result = judge(full(), 255, 0);
	assert.deepEqual([result.script, result.own_qualified], [255, true]);
	assert.equal(judge(full(), 0, 255).capture, 255);
});

test('located failures are compared whole, on their real shapes', () => {
	const located = (line) => full() + line + '\n';
	for (const line of [`${h.TOOLS}/x.swift:1: error: m`, '/outside/x.swift:0: error: m'])
		assert.equal(judge(located(line)).reason, 'own-receipts-complete', line);
	// An unrepresentable line number is not evidence.
	const unrepresentable = '/outside/x.swift:99999999999999999999: error: m';
	assert.equal(judge(located(unrepresentable)).reason, 'invalid-evidence');
	// An error line with no text is still an error: the receipts are judged
	assert.equal(judge(located('error: ')).reason, judge(located('error: late')).reason);
});

test('a spelling with anything around an owned name is never its receipt', () => {
	for (const name of [`x${MODULE}Tests.${SUITE}.${FIRST}`, `${MODULE}Tests.${SUITE}.${FIRST} x`]) {
		const result = judge(full() + `Test Case '${name}' started.\n`);
		assert.deepEqual([result.unexpected, result.ordering, result.duplicate], [1, 0, 0], name);
	}
});

test('a second ending of another verdict removes the pass', () => {
	const lines = h.run({ [SUITE]: METHODS }, { root: 'All tests' });
	const at = lines.findIndex((line) => line.includes(`${FIRST}]' passed`));
	lines.splice(at + 1, 0, lines[at].replace(' passed ', ' failed '));
	const result = judge(h.text(lines));
	assert.deepEqual([result.passed, result.failed, result.duplicate], [13, 1, 1]);
});

test('a named receipt that cannot be read is refused even alone', (t) => {
	const { log, verdict, directory } = files(t, full());
	const logs = [];
	const args = [verdict, log, SOURCE, '--pac-qualification-receipt', directory + '/none'];
	assert.equal(
		notice.main(args, (text) => logs.push(text)),
		1
	);
	assert.equal(logs[0], line('warning', SOURCE, INVALID));
});

test('a method started again after its pass is not qualified', () => {
	const lines = h.run({ [SUITE]: METHODS }, { root: 'All tests' });
	const at = lines.findIndex((line) => line.includes(`${FIRST}]' passed`));
	lines.splice(at + 1, 0, `Test Case '${darwin(FIRST)}' started.`);
	const result = judge(h.text(lines));
	assert.deepEqual(
		[result.duplicate, result.ordering, result.passed, result.own_qualified],
		[1, 0, 14, false]
	);
});
