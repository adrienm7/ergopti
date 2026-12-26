// tools/test/mutation/tools/diagnostics/swift-verdict.test.js

/**
 * ==============================================================================
 * MODULE: Swift XCTest Verdict Tests
 * DESCRIPTION: The transcript cleaner, annotations and the full or selected
 * suite verdict of swift_xctest_evidence.cjs.
 * ==============================================================================
 */

import test from 'node:test';
import assert from 'node:assert/strict';
import path from 'node:path';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const { MODULE } = require('./lib/harness.cjs');
const { TOOLS, diagnostics, fresh, run, text, caseName } = require('./lib/harness.cjs');
const { EXPIRY, SOURCE, STABLE_ID, fakeQualification } = require('./lib/fake-qualification.cjs');

const state = fakeQualification({ owned: null });
const swift = fresh('swift_xctest_evidence.cjs');
const WORKERS = require(diagnostics('managed_http_pac_xctest_evidence.cjs')).METHODS
	.ManagedHTTPWorkerTests;

const PASSING = () => run({ S: ['testA', 'testB'] }, { root: 'All tests' });
const INCOMPLETE = {
	message:
		'The XCTest process ended without its complete successful suite summary and every test-case receipt.'
};
const A = caseName('S', 'testA');
const B = caseName('S', 'testB');

const judge = (lines, ...rest) => swift.evaluate(text(lines), 0, 0, '/repo', ...rest);
const summary = (tests, failures = 0, unexpected = 0) =>
	`\t Executed ${tests} tests, with ${failures} failures (${unexpected} unexpected) in 0.1 (0.2) seconds`;
const bare = (cases, count = summary(cases.length)) => [
	"Test Suite 'All tests' started at x",
	...cases.flatMap(([name, result = 'passed']) => [
		`Test Case '${name}' started.`,
		`Test Case '${name}' ${result} (0.1 seconds).`
	]),
	"Test Suite 'All tests' passed at x",
	count
];

/** Admits a PAC receipt for the fake publication. */
const pac = (mode, profile = STABLE_ID, methods = { P: ['testPac'] }) =>
	swift.pacQualification(
		{ mode, profile_id: profile, expires_at: EXPIRY, artifact: { methods } },
		{ GITHUB_SHA: SOURCE },
		new Date(0)
	);
/** Admits a Brew receipt, optionally with owned-runtime methods. */
const brew = (mode, ownedMethods = null) => {
	state.owned = ownedMethods && {
		id: STABLE_ID,
		expires_at: EXPIRY,
		scopes: { 'macos-owned-runtime': { methods: ownedMethods } }
	};
	return swift.brewQualification(
		{
			mode,
			profile_id: STABLE_ID,
			expires_at: EXPIRY,
			artifact: { path: 'x/BrewT.swift', name: 'testBrew' }
		},
		{ GITHUB_SHA: SOURCE },
		new Date(0)
	);
};

test('cleanTranscript removes terminal control sequences and normalizes newlines', () => {
	assert.equal(swift.cleanTranscript('a\x1b]0;title\x07b\x1b]8;;link\x1b\\c'), 'abc');
	assert.equal(swift.cleanTranscript('a\x1b[31mb\x1b[0;1 qc\x1b[?25hd\x1b[@e'), 'abcde');
	assert.equal(swift.cleanTranscript('é\r\nb\rc\nd\r\r\n'), 'é\nb\nc\nd\n\n');
	assert.equal(swift.cleanTranscript('[31m ]0;x'), '[31m ]0;x');
});

test('annotations escape workflow data and properties', () => {
	assert.equal(
		swift.annotation({ message: '50% a\r\nb: c, d%' }),
		'::error title=Swift XCTest failure::50%25 a%0D%0Ab: c, d%25'
	);
	assert.equal(
		swift.annotation({ message: 'm', file: 'a:b,c%.swift', line: 7 }),
		'::error title=Swift XCTest failure,file=a%3Ab%2Cc%25.swift,line=7::m'
	);
	assert.equal(
		swift.annotation({ message: 'm', file: '', line: 0 }),
		'::error title=Swift XCTest failure::m'
	);
});

test('pipeline statuses are canonical integers from 0 to 255', () => {
	for (const value of [0, 1, 9, 10, 99, 100, 255, '255'])
		assert.equal(swift.evaluate('', value, 0).script_status, Number(value));
	for (const value of [256, 999, 1000, -1, '01', '00', '1.5', '', ' 1', '1 ', 'a1', '1a', null]) {
		const refusal = {
			name: 'TypeError',
			message: 'Swift transcript pipeline statuses must be integers from 0 through 255.'
		};
		assert.throws(() => swift.evaluate('', value, 0), refusal, `script ${value}`);
		assert.throws(() => swift.evaluate('', 0, value), refusal, `tee ${value}`);
	}
});

test('a complete serial run yields the exact verdict', () => {
	assert.deepEqual(judge(PASSING()), {
		schema_version: 1,
		script_status: 0,
		tee_status: 0,
		complete: true,
		summary: { tests: 2, failures: 0, unexpected: 0 },
		completed_tests: [
			{ name: A, result: 'passed' },
			{ name: B, result: 'passed' }
		],
		failures: [],
		exit_status: 0
	});
});

test('the singular summary and blank lines before it are accepted', () => {
	const lines = bare([[A]], 'Executed 1 test, with 0 failures (0 unexpected) in 0.1 (0.2) seconds');
	lines.splice(-1, 0, '', '   ');
	assert.equal(judge(lines).complete, true);
});

test('process statuses decide the exit status, script before tee before evidence', () => {
	const script = swift.evaluate(text(PASSING()), 3, 4, '/repo');
	assert.equal(script.exit_status, 3);
	assert.equal(script.complete, true);
	assert.deepEqual(script.failures, [
		{ message: 'The native Swift/PTY command exited with status 3.' },
		{ message: 'XCTest transcript capture exited with status 4.' }
	]);
	assert.equal(swift.evaluate(text(PASSING()), 0, 4, '/repo').exit_status, 4);
	assert.equal(swift.evaluate('', 0, 0, '/repo').exit_status, 1);
	assert.deepEqual(swift.evaluate('', 0, 0, '/repo').failures, [INCOMPLETE]);
	assert.equal(swift.evaluate('', 0, 0, '/repo').summary, null);
});

test('each missing or contradictory piece of evidence leaves the run incomplete', () => {
	const cases = {
		'no root start': bare([[A]]).slice(1),
		'two root starts': ["Test Suite 'All tests' started at x", ...bare([[A]])],
		'no root finish': bare([[A]]).filter((line) => !line.includes("All tests' passed")),
		'two root finishes': [...bare([[A]]), "Test Suite 'All tests' passed at x", summary(1)],
		'no summary': bare([[A]]).slice(0, -1),
		'another line before the summary': bare([[A]], 'noise').concat(summary(1)),
		'zero tests': bare([]),
		'summary failures': bare([[A]], summary(1, 1, 0)),
		'summary unexpected': bare([[A]], summary(1, 0, 1)),
		'summary above the receipts': bare([[A]], summary(2)),
		'summary below the receipts': bare([[A], [B]], summary(1)),
		'a start without a finish': [...bare([[A]]), `Test Case '${B}' started.`],
		'a finish without a start': bare([[A], [B]]).filter(
			(line) => line !== `Test Case '${B}' started.`
		),
		'one name started twice': bare([[A], [A]]),
		'starts that are other names': bare([[A], [B]]).map((line) =>
			line === `Test Case '${B}' started.` ? "Test Case 'other' started." : line
		),
		'a repeated receipt': bare([[A], [B]]).map((line) =>
			line.startsWith(`Test Case '${B}' passed`) ? `Test Case '${A}' passed (1 s)` : line
		)
	};
	for (const [label, lines] of Object.entries(cases)) {
		const result = judge(lines);
		assert.equal(result.complete, false, label);
		assert.equal(result.exit_status, 1, label);
		assert.deepEqual(result.failures.at(-1), INCOMPLETE, label);
	}
});

test('a count of starts above the summary is refused', () => {
	const lines = bare([[A]]);
	lines.splice(1, 0, `Test Case '${B}' started.`);
	assert.equal(judge(lines).complete, false);
});

test('starting, failing and skipping cases are each named', () => {
	const failed = judge(
		bare([
			[A, 'failed'],
			[B, 'skipped']
		])
	);
	assert.equal(failed.complete, false);
	assert.deepEqual(failed.completed_tests, [
		{ name: A, result: 'failed' },
		{ name: B, result: 'skipped' }
	]);
	assert.deepEqual(failed.failures, [
		{ message: 'Failed XCTest case: ' + A },
		{ message: 'Skipped XCTest case: ' + B },
		INCOMPLETE
	]);
	const hanging = judge([...bare([[A]]), `Test Case '${B}' started.`]);
	assert.deepEqual(hanging.failures, [
		{ message: 'XCTest case did not complete: ' + B },
		INCOMPLETE
	]);
});

test('a failed root suite is reported even with passing cases', () => {
	const lines = PASSING().map((line) => line.replace("'All tests' passed", "'All tests' failed"));
	const result = judge(lines);
	assert.equal(result.complete, false);
	assert.deepEqual(result.failures[0], { message: 'The complete XCTest suite reported failure.' });
	assert.equal(result.failures.length, 2);
	assert.deepEqual(result.summary, { tests: 2, failures: 0, unexpected: 0 });
});

test('only anchored frames count', () => {
	const result = judge([
		...PASSING(),
		" Test Suite 'All tests' started at x",
		"x Test Suite 'All tests' passed at x",
		" Test Case 'n' started.",
		"Test Case 'n' started. trailing",
		"x Test Case 'n' failed (1 s)",
		'x error: no',
		'note Executed 2 tests'
	]);
	assert.equal(result.complete, true);
	assert.deepEqual(result.failures, []);
});

test('compiler and runtime errors become located failures', () => {
	const result = judge([
		...PASSING(),
		'/repo/apps/A.swift:12: error: boom',
		'/repo/apps/B.swift:3:44: fatal error: crash: here',
		'/repo/back\\slash.swift:123:4: error: m',
		'/elsewhere/C.swift:5: error: outside',
		'error: package failed',
		'/repo/D.swift:5: warning: no',
		'/repo/E.txt:5: error: not swift'
	]);
	assert.deepEqual(result.failures, [
		{ file: 'apps/A.swift', line: 12, message: 'boom' },
		{ file: 'apps/B.swift', line: 3, message: 'crash: here' },
		{ file: 'back/slash.swift', line: 123, message: 'm' },
		{ file: undefined, line: 5, message: 'outside' },
		{ message: 'package failed' }
	]);
	assert.equal(result.complete, true);
	assert.equal(result.exit_status, 1);
});

test('the default repository is the checkout that holds the reader', () => {
	const file = path.resolve(TOOLS, '..', 'apps/x.swift');
	const result = swift.evaluate(`${file}:1: error: m\n`, 0, 0);
	assert.equal(result.failures[0].file, 'apps/x.swift');
});

test('a deferred run is judged on the Selected tests root', () => {
	const admission = pac('deferred', 'auto');
	const selected = run({ S: ['testA'] });
	const result = judge(selected, admission);
	assert.equal(result.complete, true);
	assert.equal(result.qualification.status, 'deferred');
	assert.equal(result.brew_qualification, undefined);
	assert.equal(judge(run({ S: ['testA'] }, { root: 'All tests' }), admission).complete, false);
	assert.equal(judge(selected).complete, false);
});

test('a narrow PAC deferral requires each of the twelve workers exactly once', () => {
	const admission = pac('deferred');
	const workers = run({ ManagedHTTPWorkerTests: WORKERS });
	assert.equal(WORKERS.length, 12);
	assert.equal(judge(workers, admission).complete, true);
	const missing = { message: 'The twelve mandatory HTTP Worker cases did not complete.' };
	const lacking = judge(run({ ManagedHTTPWorkerTests: WORKERS.slice(1) }), admission);
	assert.equal(lacking.complete, false);
	assert.deepEqual(lacking.failures, [missing, INCOMPLETE]);
	const failed = workers.map((line) =>
		line.includes(`${WORKERS[0]}]' passed`) ? line.replace(' passed ', ' failed ') : line
	);
	assert(judge(failed, admission).failures.some((f) => f.message === missing.message));
	const twice = run({ ManagedHTTPWorkerTests: [...WORKERS, WORKERS[0]] });
	assert(judge(twice, admission).failures.some((f) => f.message === missing.message));
	// Neither a full receipt nor an unstable profile carries this obligation.
	const other = run({ S: ['testA'] }, { root: 'All tests' });
	assert.equal(judge(other, pac('full')).complete, true);
	assert.equal(judge(run({ S: ['testA'] }), pac('deferred', 'auto')).complete, true);
});

test('executing a deferred case is refused under each spelling', () => {
	const admission = pac('deferred', 'auto');
	const message = { message: 'A deferred PAC case was unexpectedly executed.' };
	const started = (name, ...rest) =>
		judge([`Test Case '${name}' started.`], ...rest).failures.filter((f) =>
			f.message.startsWith('A deferred')
		);
	for (const name of [
		`-[${MODULE}Tests.ManagedHTTPWireTests testNew]`,
		`${MODULE}Tests.ManagedHTTPWPADWireTests.testNew`,
		`${MODULE}Tests.ManagedHTTPWorkerTests/testNew`,
		`-[${MODULE}Tests.ManagedBootstrapDownloadTests testActualNativeBootstrapTLSFullURLPACAndArtifactPublication]`,
		`${MODULE}Tests.ManagedBootstrapDownloadTests.testActualNativeBootstrapTLSFullURLPACAndArtifactPublication`,
		`${MODULE}Tests.ManagedBootstrapDownloadTests/testActualNativeBootstrapTLSFullURLPACAndArtifactPublication`
	])
		assert.deepEqual(started(name, admission), [message], name);
	for (const name of [
		`-[${MODULE}Tests.ManagedHTTPWireTestsMore testNew]`,
		`${MODULE}Tests.ManagedHTTPWireTestsMore/testNew`,
		`x ${MODULE}Tests.ManagedHTTPWireTests.testNew`,
		`-[${MODULE}Tests.ManagedBootstrapDownloadTests testOther]`
	])
		assert.deepEqual(started(name, admission), [], name);
	const narrow = pac('deferred');
	assert.deepEqual(started(`${MODULE}Tests.P.testPac`, narrow), [message]);
	assert.deepEqual(started(`${MODULE}Tests.ManagedHTTPWireTests.testNew`, narrow), []);
	assert.deepEqual(started(`${MODULE}Tests.P.testPac`, pac('full')), []);
	assert.deepEqual(started(`${MODULE}Tests.P.testPac`), []);
});

test('executing a deferred Brew or owned-runtime case names its own scope', () => {
	const full = pac('full');
	const admission = brew('deferred', { Own: ['testOwn'] });
	const result = judge(
		[
			`Test Case '${MODULE}Tests.BrewT.testBrew' started.`,
			`Test Case '${MODULE}Tests.Own/testOwn' started.`
		],
		full,
		admission
	);
	assert.deepEqual(
		result.failures.filter((f) => f.message.startsWith('A deferred')),
		[
			{ message: 'A deferred owned-runtime case was unexpectedly executed.' },
			{ message: 'A deferred Brew case was unexpectedly executed.' }
		]
	);
	assert.equal(result.brew_qualification.scope, 'macos-brew-archive');
	assert.deepEqual(result.owned_runtime_qualification, {
		scope: 'macos-owned-runtime',
		status: 'deferred',
		qualified: false,
		methods: { Own: ['testOwn'] },
		source_sha: SOURCE,
		profile_id: STABLE_ID,
		expires_at: EXPIRY
	});
	const quiet = judge([`Test Case '${MODULE}Tests.BrewT.testBrew' started.`], full, brew('full'));
	assert.equal(quiet.owned_runtime_qualification, undefined);
	assert(!quiet.failures.some((f) => f.message.startsWith('A deferred')));
});

test('the reported summary keeps every digit and only a real summary line', () => {
	const lines = (count) => bare([[A]], count);
	assert.deepEqual(
		judge(lines('Executed 12 tests, with 10 failures (11 unexpected) in 1 s')).summary,
		{ tests: 12, failures: 10, unexpected: 11 }
	);
	assert.deepEqual(judge(lines('Executed 1 test, with 1 failure (1 unexpected) in 1 s')).summary, {
		tests: 1,
		failures: 1,
		unexpected: 1
	});
	assert.equal(judge(lines('noise ' + summary(1).trim())).summary, null);
	assert.equal(judge([summary(1)]).summary, null);
});

test('every suite and every method of a deferral is matched', () => {
	const admission = pac('deferred', STABLE_ID, { P: ['testOne', 'testTwo'], Q: ['testThree'] });
	for (const name of [`${MODULE}Tests.P.testTwo`, `${MODULE}Tests.Q/testThree`]) {
		const failures = judge([`Test Case '${name}' started.`], admission).failures;
		assert(
			failures.some((f) => f.message === 'A deferred PAC case was unexpectedly executed.'),
			name
		);
	}
});
