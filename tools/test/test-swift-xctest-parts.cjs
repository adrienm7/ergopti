// tools/test/test-swift-xctest-parts.cjs

/**
 * ==============================================================================
 * MODULE: Launcher XCTest Parts Test
 * DESCRIPTION:
 * Runs the parts runner with stand-in `swift`, `xcrun` and `script` programs:
 * every listed test runs once, and only a run whose parts all finished their own
 * tests closes the transcript the verdict reads.
 *
 * FEATURES & RATIONALE:
 * 1. The judge is the real one (swift_xctest_evidence.cjs), so a transcript that
 *    this runner writes and that one would refuse is a red here.
 * 2. A part that dies, forgets a test, repeats one or fails must never read as
 *    green, whatever its exit status says. No native run is claimed.
 * ==============================================================================
 */
'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { evaluate } = require('../diagnostics/swift_xctest_evidence.cjs');
const { PARTS, assign, listedTests, options } = require('../diagnostics/swift_xctest_parts.cjs');

const RUNNER = path.resolve(__dirname, '../diagnostics/swift_xctest_parts.cjs');
const LISTED = [
	'LauncherTests.LeaseSessionTests/testRenews',
	'LauncherTests.LeaseSessionTests/testEnds',
	'LauncherTests.OwnedRuntimeStepsTests/testRemoves',
	'LauncherTests.KeyboardSourceTests/testSelects',
	'LauncherTests.KarabinerLeaseTests/testWrites',
	'LauncherTests.ManagedAnswerTests/testReads'
];
const TOOLCHAIN = `#!/usr/bin/env node
const fs = require('node:fs'), path = require('node:path');
const args = process.argv.slice(2), scenario = process.env.PARTS_SCENARIO;
const listed = JSON.parse(process.env.PARTS_LISTED);
fs.appendFileSync(process.env.PARTS_CALLS, JSON.stringify([path.basename(process.argv[1]), ...args]) + '\\n');
if (path.basename(process.argv[1]) === 'swift') {
	if (args.includes('--show-bin-path')) console.log(process.env.PARTS_BIN);
	else if (args[1] === 'list') console.log('warning: a line that names no test\\n' + listed.join('\\n'));
	else { console.log('Build complete!'); if (scenario === 'no-build') process.exit(3); }
} else {
	const classes = args[args.indexOf('-XCTest') + 1].split(',');
	const lease = classes.some((name) => name.endsWith('.LeaseSessionTests'));
	let own = listed.filter((name) => classes.includes(name.split('/')[0]));
	const out = (line) => process.stdout.write(line + '\\r\\n');
	out("Test Suite 'Selected tests' started at 2026-12-31 01:00:00.000.");
	if (lease && scenario === 'forgotten') own = own.slice(1);
	if (lease && scenario === 'repeated') own = [own[0], own[0]];
	let failures = 0;
	for (const name of own) {
		const [suite, test] = name.split('/'), full = '-[' + suite + ' ' + test + ']';
		out("Test Case '" + full + "' started.");
		if (lease && scenario === 'dead') process.exit(0);
		const failed = lease && scenario === 'failed' && !failures;
		if (failed) { failures++; out('/work/A.swift:7: error: ' + full + ' : broken'); }
		out("Test Case '" + full + "' " + (failed ? 'failed' : 'passed') + ' (0.010 seconds).');
	}
	out("Test Suite 'Selected tests' " + (failures ? 'failed' : 'passed') + ' at 2026-12-31 01:00:01.000.');
	out('\\t Executed ' + own.length + ' tests, with ' + failures + ' failures (0 unexpected) in 0.500 (0.501) seconds');
	process.exit(failures || (lease && scenario === 'status') ? 1 : 0);
}
`;

const home = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-xctest-parts-'));

/** Runs the real runner with the stand-in programs of one scenario. */
function run(scenario) {
	const folder = path.join(home, scenario);
	const programs = path.join(folder, 'programs');
	fs.mkdirSync(path.join(folder, 'bin', 'Launcher.xctest'), { recursive: true });
	fs.mkdirSync(programs);
	for (const name of ['swift', 'xcrun'])
		fs.writeFileSync(path.join(programs, name), TOOLCHAIN, { mode: 0o755 });
	fs.writeFileSync(path.join(programs, 'script'), '#!/bin/sh\nshift 2\nexec "$@"\n', {
		mode: 0o755
	});
	const calls = path.join(folder, 'calls');
	const ended = spawnSync(
		process.execPath,
		[
			RUNNER,
			'--package-path',
			'launcher',
			'--scratch-path',
			'scratch',
			'--transcripts',
			path.join(folder, 'parts')
		],
		{
			encoding: 'utf8',
			env: {
				...process.env,
				PATH: programs + path.delimiter + process.env.PATH,
				PARTS_SCENARIO: scenario,
				PARTS_LISTED: JSON.stringify(LISTED),
				PARTS_BIN: path.join(folder, 'bin'),
				PARTS_CALLS: calls
			}
		}
	);
	return {
		status: ended.status,
		text: ended.stdout,
		verdict: evaluate(ended.stdout, ended.status, 0),
		calls: fs.readFileSync(calls, 'utf8').trim().split('\n').map(JSON.parse),
		parts: path.join(folder, 'parts')
	};
}

const count = (text, part) => text.split(part).length - 1;

// Each test goes to one part, and a class no part names to the last.
const parts = assign(listedTests(LISTED.join('\n')));
assert.deepEqual(
	parts.map((part) => [part.name, part.tests.map((one) => one.test)]),
	[
		['workers', ['testRenews', 'testEnds', 'testReads']],
		['owned', ['testRemoves']],
		['desktop', ['testSelects', 'testWrites']]
	]
);
assert.ok(PARTS.at(-1).classes.test('AnyOtherTests'), 'the last part takes what no other names');
assert.equal(assign(listedTests('M.LeaseTests/testOne')).length, 1, 'an empty part is not run');
assert.throws(() => listedTests('nothing\n'), /no test/);
assert.throws(() => listedTests('M.ATests/testOne\nM.ATests/testOne'), /twice/);
for (const args of [
	[],
	['--package-path', 'a', '--scratch-path', 'b'],
	['--package-path', 'a', '--scratch-path', 'b', '--transcripts'],
	['--package-path', 'a', '--scratch-path', 'b', '--filter', 'c'],
	['--package-path', 'a', '--scratch-path', 'b', '--transcripts', 'c', '--filter', 'd']
])
	assert.throws(() => options(args), /Expected exactly/, args.join(' '));

if (process.platform === 'win32') {
	console.log('[OK] XCTest parts: the assignment holds; the stand-in programs need a POSIX host.');
} else {
	try {
		const green = run('green');
		assert.equal(green.status, 0, green.text);
		assert.equal(green.verdict.exit_status, 0, JSON.stringify(green.verdict.failures));
		assert.equal(green.verdict.summary.tests, LISTED.length);
		assert.equal(count(green.text, "'Selected tests'"), 0, 'one suite, not three');
		assert.equal(count(green.text, "'All tests' started"), 1);
		assert.deepEqual(
			fs.readdirSync(green.parts).sort(),
			['desktop.log', 'owned.log', 'workers.log'],
			'each transcript is kept'
		);
		const folders = ['--package-path', 'launcher', '--scratch-path', 'scratch'];
		assert.deepEqual(green.calls.slice(0, 3), [
			['swift', 'build', '--build-tests', ...folders],
			['swift', 'build', '--show-bin-path', ...folders],
			['swift', 'test', 'list', '--skip-build', ...folders]
		]);
		assert.deepEqual(
			green.calls
				.slice(3)
				.map((call) => call.slice(0, 4).join(' '))
				.sort(),
			[
				'xcrun xctest -XCTest LauncherTests.KeyboardSourceTests,LauncherTests.KarabinerLeaseTests',
				'xcrun xctest -XCTest LauncherTests.LeaseSessionTests,LauncherTests.ManagedAnswerTests',
				'xcrun xctest -XCTest LauncherTests.OwnedRuntimeStepsTests'
			]
		);
		for (const scenario of ['dead', 'forgotten', 'repeated']) {
			const broken = run(scenario);
			assert.equal(broken.status, 1, scenario);
			assert.equal(broken.verdict.complete, false, scenario);
			assert.equal(count(broken.text, "'All tests' passed"), 0, scenario);
			assert.match(broken.text, /^error: the XCTest part workers did not finish its tests\.$/m);
		}
		const failed = run('failed');
		assert.equal(failed.status, 1);
		assert.equal(count(failed.text, "'All tests' failed"), 1, 'it finished, and it is red');
		assert.deepEqual(failed.verdict.summary, { tests: LISTED.length, failures: 1, unexpected: 0 });
		assert.ok(
			failed.verdict.failures.some((one) => one.line === 7),
			'the cause is named'
		);
		const status = run('status');
		assert.equal(status.status, 1, 'the status of a part is never lost');
		assert.equal(status.verdict.exit_status, 1);
		const unbuilt = run('no-build');
		assert.equal(unbuilt.status, 1);
		assert.equal(unbuilt.calls.length, 1, 'nothing runs after a build that failed');
		assert.equal(unbuilt.verdict.complete, false);
	} finally {
		fs.rmSync(home, { recursive: true, force: true });
	}
	console.log(
		'[OK] XCTest parts: every test runs once, and only whole parts close the transcript.'
	);
}
