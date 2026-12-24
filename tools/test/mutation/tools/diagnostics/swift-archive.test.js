// tools/test/mutation/tools/diagnostics/swift-archive.test.js

/**
 * ==============================================================================
 * MODULE: Swift XCTest Archive Outcome Tests
 * DESCRIPTION: Archive case outcomes, their closed annotations and the command
 * line of swift_xctest_evidence.cjs.
 * ==============================================================================
 */

import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const { MODULE } = require('./lib/harness.cjs');
const { fresh, tmp, write, cli, text, patch } = require('./lib/harness.cjs');
const {
	EXPIRY,
	SOURCE,
	STABLE_ID,
	POLICY,
	fakeQualification
} = require('./lib/fake-qualification.cjs');

const FAKE = require.resolve('./lib/fake-qualification.cjs');
const state = fakeQualification({ owned: null });
const swift = fresh('swift_xctest_evidence.cjs');

const BREW = `-[${MODULE}Tests.HomebrewArchiveAcceptanceTests testRealBrewZIPInstallXZUpgradeAndRefusalsPreserveInstalledState]`;
const SPARKLE = `-[${MODULE}Tests.SparkleArchiveUpdateAcceptanceTests testActualSparkleTarXZUpdateRefusesWrongKeyPreservesOldAppAndRetriesThroughRelaunch]`;

/** A serial transcript of [name, result] cases with a chosen summary. */
function transcript(cases, { root = 'All tests', verdict = 'passed', count } = {}) {
	const failed = cases.filter((c) => c[1] === 'failed').length;
	const skipped = cases.filter((c) => c[1] === 'skipped').length;
	return [
		`Test Suite '${root}' started at x`,
		...cases.flatMap(([name, result = 'passed']) => [
			`Test Case '${name}' started.`,
			`Test Case '${name}' ${result} (0.5 seconds).`
		]),
		`Test Suite '${root}' ${verdict} at x`,
		count ??
			`\t Executed ${cases.length} tests, with ${skipped ? skipped + ' tests skipped and ' : ''}${failed} failures (0 unexpected) in 1 (1) seconds`
	];
}
const outcomes = (lines, script = 0, tee = 0, ...rest) =>
	swift.archiveOutcomes(text(lines), script, tee, ...rest);
const both = (lines, ...rest) => outcomes(lines, ...rest).map((r) => r.outcome);
const UNAVAILABLE = ['UNAVAILABLE', 'UNAVAILABLE'];
const count = (tests, failures, unexpected = 0, skipped = '') =>
	`Executed ${tests} tests, with ${skipped}${failures} failures (${unexpected} unexpected) in 1 s`;

const pac = (mode) =>
	swift.pacQualification(
		{ mode, profile_id: 'auto', expires_at: EXPIRY, artifact: {} },
		{ GITHUB_SHA: SOURCE },
		new Date(0)
	);
const brew = (mode) => {
	state.owned = null;
	return swift.brewQualification(
		{
			mode,
			profile_id: STABLE_ID,
			expires_at: EXPIRY,
			artifact: { path: 'x/HomebrewArchiveAcceptanceTests.swift', name: 'testRealBrewZIP' }
		},
		{ GITHUB_SHA: SOURCE },
		new Date(0)
	);
};

test('each archive case reports its own completion', () => {
	const receipt = (label, outcome, basis) => ({
		schema: 1,
		case: label,
		outcome,
		basis,
		script_status: 0,
		capture_status: 0
	});
	assert.deepEqual(outcomes(transcript([[BREW], [SPARKLE]])), [
		receipt('brew', 'PASS', 'exact-xctest-completion'),
		receipt('sparkle', 'PASS', 'exact-xctest-completion')
	]);
	assert.deepEqual(outcomes(transcript([['other']])), [
		receipt('brew', 'UNAVAILABLE', 'unavailable'),
		receipt('sparkle', 'UNAVAILABLE', 'unavailable')
	]);
});

test('failed and skipped cases are told apart, under a failed root', () => {
	const lines = transcript(
		[
			[BREW, 'failed'],
			[SPARKLE, 'skipped']
		],
		{ verdict: 'failed' }
	);
	assert.deepEqual(both(lines, 1), ['FAIL', 'SKIP']);
	assert.equal(outcomes(lines, 7)[0].script_status, 7);
});

test('an unusable capture reports nothing', () => {
	const lines = transcript([[BREW], [SPARKLE]]);
	assert.deepEqual(outcomes(lines, 2, 3), [
		{
			schema: 1,
			case: 'brew',
			outcome: 'UNAVAILABLE',
			basis: 'unavailable',
			script_status: 2,
			capture_status: 3
		},
		{
			schema: 1,
			case: 'sparkle',
			outcome: 'UNAVAILABLE',
			basis: 'unavailable',
			script_status: 2,
			capture_status: 3
		}
	]);
});

test('each structural defect makes every outcome unavailable', () => {
	const good = () => transcript([[BREW]]);
	const [open, start, end, close, summary] = good();
	const other = "Test Case 'o' started.";
	const cases = {
		'no root start': [start, end, close, summary],
		'two root starts': [open, open, start, end, close, summary],
		'root start after the summary': [...good(), open, close, summary],
		'finish without a start': [start, end, open, close, count(0, 0)],
		'finish while a case runs': [open, start, close, summary, end],
		'two root finishes': [open, start, end, close, close, summary],
		'no root finish': [open, start, end],
		'no summary line': [open, start, end, close],
		'blank only summary': [open, start, end, close, '', ' '],
		'summary is another line': [open, start, end, close, 'noise', summary],
		'case before the root': [start, open, end, close, summary],
		'case after the root': [open, close, count(1, 0), start, end],
		'two cases at once': [
			open,
			start,
			other,
			end,
			"Test Case 'o' passed (1 second).",
			close,
			count(2, 0)
		],
		'a case started twice': [open, start, end, start, close, summary],
		'a finish of another case': [open, start, "Test Case 'o' passed (1 second).", close, summary],
		'a finish without a case': [open, start, end, end, close, summary],
		'an unknown case frame': [...good().slice(0, 3), 'Test Case nonsense', close, summary],
		'a finish without its duration': [open, start, `Test Case '${BREW}' passed`, close, summary],
		'a start never finished': [open, start, close, summary],
		'fewer cases than the summary': [open, start, end, close, count(2, 0)],
		'more cases than the summary': [...transcript([[BREW], [SPARKLE]]).slice(0, -1), count(1, 0)],
		'zero tests': [open, close, count(0, 0)],
		'skips not observed': [open, start, end, close, count(1, 0, 0, '1 test skipped and ')],
		'unexpected above failures': [open, start, end, close, count(1, 0, 1)],
		'passed root with failures': transcript([[BREW]], { count: count(1, 1) }),
		'failed root without failures': transcript([[BREW]], { verdict: 'failed' })
	};
	for (const [label, lines] of Object.entries(cases))
		assert.deepEqual(both(lines), UNAVAILABLE, label);
});

test('failures and script statuses must agree with the root verdict', () => {
	const failedCase = transcript([[BREW, 'failed']], { verdict: 'failed', count: count(1, 0) });
	assert.deepEqual(both(failedCase, 1), UNAVAILABLE);
	assert.deepEqual(both(transcript([[BREW]]), 1), UNAVAILABLE);
	// A crash may count more failures than finished failed cases.
	const extra = transcript([[BREW]], { verdict: 'failed', count: count(1, 2, 2) });
	assert.deepEqual(both(extra, 1), ['PASS', 'UNAVAILABLE']);
});

test('summary counts are bounded at one million', () => {
	const at = (failures) =>
		both(transcript([[BREW]], { verdict: 'failed', count: count(1, failures) }), 1);
	assert.deepEqual(at(1000000), ['PASS', 'UNAVAILABLE']);
	assert.deepEqual(at(1000001), UNAVAILABLE);
});

test('one skipped test and blank lines before the summary are accepted', () => {
	const lines = transcript([[BREW, 'skipped']], {
		count: 'Executed 1 test, with 1 test skipped and 0 failures (0 unexpected) in 1 s'
	});
	lines.splice(-1, 0, '', '  ');
	assert.deepEqual(both(lines), ['SKIP', 'UNAVAILABLE']);
});

test('only anchored frames are read', () => {
	const lines = transcript([[BREW]]);
	lines.splice(
		1,
		0,
		" Test Case 'z' started.",
		"x Test Case 'z' passed (1 second).",
		" Test Suite 'All tests' started at x"
	);
	lines.push('Executed nonsense', 'trailing');
	assert.deepEqual(both(lines), ['PASS', 'UNAVAILABLE']);
});

test('a case duration may be an integer, a decimal and one second', () => {
	for (const duration of ['1 second', '12 seconds', '1.25 seconds']) {
		const lines = transcript([[BREW]]).map((line) => line.replace('0.5 seconds', duration));
		assert.deepEqual(both(lines), ['PASS', 'UNAVAILABLE'], duration);
	}
});

test('a deferred Brew case is reported with its qualification', () => {
	const lines = transcript([[SPARKLE]], { root: 'Selected tests' });
	const result = outcomes(lines, 0, 0, pac('full'), brew('deferred'));
	assert.deepEqual(result[0], {
		schema: 1,
		case: 'brew',
		outcome: 'DEFERRED',
		basis: 'scoped-qualification',
		qualification: {
			scope: 'macos-brew-archive',
			status: 'deferred',
			qualified: false,
			methods: { HomebrewArchiveAcceptanceTests: ['testRealBrewZIP'] },
			source_sha: SOURCE,
			profile_id: STABLE_ID,
			expires_at: EXPIRY
		},
		script_status: 0,
		capture_status: 0
	});
	assert.equal(result[1].outcome, 'PASS');
	assert.equal(result[1].qualification, undefined);
	const executed = transcript([[`${MODULE}Tests.HomebrewArchiveAcceptanceTests.testRealBrewZIP`]], {
		root: 'Selected tests'
	});
	assert.deepEqual(both(executed, 0, 0, pac('full'), brew('deferred')), UNAVAILABLE);
	const pacCase = transcript([[`${MODULE}Tests.ManagedHTTPWireTests.testX`]], {
		root: 'Selected tests'
	});
	assert.deepEqual(both(pacCase, 0, 0, pac('deferred')), UNAVAILABLE);
});

const PASS = {
	schema: 1,
	case: 'brew',
	outcome: 'PASS',
	basis: 'exact-xctest-completion',
	script_status: 0,
	capture_status: 0
};

test('archive annotations print only the closed fields', () => {
	const prefix = '::notice title=Native archive XCTest outcome::';
	assert.equal(
		swift.archiveAnnotation({ ...PASS, secret: 'x', qualification: {} }),
		prefix +
			'{"schema":1,"case":"brew","outcome":"PASS","basis":"exact-xctest-completion","script_status":0,"capture_status":0}'
	);
	for (const outcome of ['FAIL', 'SKIP'])
		assert(swift.archiveAnnotation({ ...PASS, case: 'sparkle', outcome }).startsWith(prefix));
	assert(
		swift
			.archiveAnnotation({ ...PASS, outcome: 'UNAVAILABLE', basis: 'unavailable' })
			.includes('"outcome":"UNAVAILABLE"')
	);
	const refusal = { name: 'TypeError', message: 'Invalid native archive XCTest receipt.' };
	for (const bad of [
		{ schema: 2 },
		{ case: 'other' },
		{ outcome: 'OK' },
		{ basis: 'unavailable' },
		{ basis: 'scoped-qualification' },
		{ outcome: 'UNAVAILABLE' },
		{ outcome: 'DEFERRED' }
	])
		assert.throws(() => swift.archiveAnnotation({ ...PASS, ...bad }), refusal, JSON.stringify(bad));
	assert.throws(() => swift.archiveAnnotation({ ...PASS, script_status: 300 }), TypeError);
	assert.throws(() => swift.archiveAnnotation({ ...PASS, capture_status: 'x' }), TypeError);
});

test('a deferred annotation must match the approved policy exactly', () => {
	const fact = {
		scope: 'macos-brew-archive',
		status: 'deferred',
		qualified: false,
		methods: { BrewArchiveTests: ['testBrew'] },
		source_sha: SOURCE,
		profile_id: STABLE_ID,
		expires_at: EXPIRY
	};
	const receipt = {
		...PASS,
		outcome: 'DEFERRED',
		basis: 'scoped-qualification',
		qualification: fact
	};
	assert.equal(POLICY.scopes['macos-brew-archive'].name, 'testBrew');
	assert.equal(
		swift.archiveAnnotation(receipt),
		'::notice title=Native archive XCTest outcome::' +
			JSON.stringify({
				schema: 1,
				case: 'brew',
				outcome: 'DEFERRED',
				basis: 'scoped-qualification',
				qualification: fact,
				script_status: 0,
				capture_status: 0
			})
	);
	const refusal = { name: 'TypeError', message: 'Unbound deferred native archive receipt.' };
	const bad = [
		{ qualification: undefined },
		{ qualification: { ...fact, profile_id: 'auto' } },
		{ case: 'sparkle' },
		{ qualification: { ...fact, extra: 1 } },
		{ qualification: { ...fact, scope: 'x' } },
		{ qualification: { ...fact, status: 'full' } },
		{ qualification: { ...fact, qualified: true } },
		{ qualification: { ...fact, source_sha: 'a'.repeat(39) } },
		{ qualification: { ...fact, source_sha: 'a'.repeat(41) } },
		{ qualification: { ...fact, source_sha: 'g' + 'a'.repeat(40) } },
		{ qualification: { ...fact, source_sha: 'a'.repeat(40) + 'g' } },
		{ qualification: { ...fact, expires_at: 'other' } },
		{ qualification: { ...fact, methods: { BrewArchiveTests: ['testOther'] } } }
	];
	for (const change of bad)
		assert.throws(
			() => swift.archiveAnnotation({ ...receipt, ...change }),
			refusal,
			JSON.stringify(change)
		);
});

const PASSING = () => text(transcript([[BREW], [SPARKLE]]));

test('main writes the verdict and logs archive, failures then summary', (t) => {
	const directory = tmp(t);
	const input = write(directory, 'log', text(transcript([[BREW], [SPARKLE]])) + 'error: late\n');
	const output = directory + '/verdict.json';
	const logs = [];
	assert.equal(
		swift.main([input, '0', '0', output], (line) => logs.push(line)),
		1
	);
	const expected = swift.evaluate(fs.readFileSync(input, 'utf8'), 0, 0);
	expected.archive_outcomes = swift.archiveOutcomes(fs.readFileSync(input, 'utf8'), 0, 0);
	assert.equal(fs.readFileSync(output, 'utf8'), JSON.stringify(expected, null, '\t') + '\n');
	assert.deepEqual(logs, [
		...expected.archive_outcomes.map((r) => swift.archiveAnnotation(r)),
		'::error title=Swift XCTest failure::late',
		'[Swift XCTest] 2 completed test(s); script=0; capture=0; verdict=1.'
	]);
});

test('main admits the optional receipts in order', (t) => {
	const directory = tmp(t);
	patch(t, process.env, { GITHUB_SHA: SOURCE });
	const input = write(directory, 'log', text(transcript([[SPARKLE]], { root: 'Selected tests' })));
	const receipt = (mode) =>
		JSON.stringify({
			mode,
			profile_id: STABLE_ID,
			expires_at: EXPIRY,
			artifact: { methods: {}, path: 'x/BrewArchiveTests.swift', name: 'testBrew' }
		});
	const pacFile = write(directory, 'pac', receipt('full'));
	const brewFile = write(directory, 'brew', receipt('deferred'));
	const output = directory + '/v.json';
	const args = [input, '0', '0', output, '--pac-qualification-receipt', pacFile];
	state.owned = null;
	assert.equal(
		swift.main(args, () => {}),
		1
	);
	const logs = [];
	assert.equal(
		swift.main([...args, '--brew-qualification-receipt', brewFile], (l) => logs.push(l)),
		0
	);
	assert.equal(JSON.parse(fs.readFileSync(output, 'utf8')).archive_outcomes[0].outcome, 'DEFERRED');
	assert(logs[0].includes('"outcome":"DEFERRED"'));
});

test('main refuses other argument shapes with unavailable outcomes', (t) => {
	const directory = tmp(t);
	const input = write(directory, 'log', PASSING());
	const file = write(directory, 'r', '{}');
	const four = [input, '0', '0', directory + '/v'];
	const P = '--pac-qualification-receipt';
	const B = '--brew-qualification-receipt';
	for (const args of [
		[],
		four.slice(0, 3),
		[...four, P],
		[...four, B, file],
		[...four, P, file, B],
		[...four, P, file, P, file],
		[...four, B, file, B, file],
		[...four, P, file, B, file, B, file]
	]) {
		const logs = [];
		assert.equal(
			swift.main(args, (l) => logs.push(l)),
			1,
			args.join(' ')
		);
		assert.deepEqual(logs.slice(2), [
			'::error title=Swift XCTest failure::Swift XCTest evidence could not be judged: Expected transcript path, script status, tee status and verdict path.'
		]);
		assert.equal(logs.filter((l) => l.includes('UNAVAILABLE')).length, 2);
	}
	assert(!fs.existsSync(directory + '/v'));
});

test('main keeps the pipeline status when the evidence cannot be read', (t) => {
	const directory = tmp(t);
	const missing = directory + '/none';
	const logs = [];
	const log = (l) => logs.push(l);
	assert.equal(swift.main([missing, '5', '6', missing], log), 5);
	assert(logs[0].includes('"script_status":5,"capture_status":6'));
	assert(logs[2].startsWith('::error title=Swift XCTest failure::Swift XCTest evidence'));
	assert.equal(swift.main([missing, '0', '6', missing], log), 6);
	assert.equal(swift.main([missing, '0', '0', missing], log), 1);
});

test('main defaults to the process arguments and console', (t) => {
	const lines = [];
	t.mock.method(console, 'log', (line) => lines.push(line));
	patch(t, process, { argv: ['node', 'script'] });
	assert.equal(swift.main(), 1);
	assert.equal(lines.length, 3);
});

test('the command line prints the skip patterns and judges transcripts', (t) => {
	const directory = tmp(t);
	const receipt = (mode) =>
		JSON.stringify({
			mode,
			profile_id: STABLE_ID,
			expires_at: EXPIRY,
			artifact: { methods: { P: ['testP'] }, path: 'x/B.swift', name: 'testB' }
		});
	const pacFile = write(directory, 'pac', receipt('deferred'));
	const brewFile = write(directory, 'brew', receipt('deferred'));
	const options = {
		preload: [FAKE],
		env: { DIAG_FAKE_QUALIFICATION: '{"owned":null}', GITHUB_SHA: SOURCE }
	};
	const call = (...args) => cli('swift_xctest_evidence.cjs', args, options);
	const joined = `^${MODULE}Tests[.](?:P/testP$|B/testB$)`;
	for (const [args, stdout] of [
		[['--package-skip-pattern', pacFile, brewFile], joined],
		[['--pac-skip-pattern', pacFile], `^${MODULE}Tests[.](?:P/testP$)`],
		[['--pac-skip-pattern', pacFile, '--brew-qualification-receipt', brewFile], joined]
	]) {
		const result = call(...args);
		assert.equal(result.stdout, stdout, args.join(' '));
		assert.equal(result.status, 0);
	}
	for (const args of [
		['--package-skip-pattern', pacFile],
		['--pac-skip-pattern', pacFile, brewFile],
		['--pac-skip-pattern', pacFile, '--other', brewFile],
		['--other', pacFile],
		['--other', pacFile, brewFile]
	]) {
		const result = call(...args);
		assert.equal(result.status, 1, args.join(' '));
		assert(result.stdout.includes('could not be judged'), args.join(' '));
	}
	const input = write(directory, 'log', PASSING());
	const judged = call(input, '0', '0', directory + '/v.json');
	assert.equal(judged.status, 0);
	assert(judged.stdout.includes('verdict=0.'));
});
