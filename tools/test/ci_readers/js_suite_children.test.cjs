// tools/test/ci_readers/js_suite_children.test.cjs

/**
 * ==============================================================================
 * MODULE: JavaScript Suite Children Tests
 * DESCRIPTION:
 * How run-js-suite.cjs starts its checks: several at once or alone, what each one is given,
 * and the ways one can end that are red.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const test = require('node:test');
const { name: nameOf } = require('../../lib/product/products.cjs');
const { REPO_ROOT } = require('../../lib/repo-paths.cjs');
const { says, GREEN, run, RULE } = require('./support/suite_run.cjs');

test('several checks at once: each is told whole when it ends', (t) => {
	const { status, stdout, journal, home } = run(t, ['--jobs=2']);
	assert.equal(status, 1);
	assert.match(stdout, /^pool of 3 over 2: js\/green,js\/red,js\/last$/m);
	const red = journal.find(({ type, check_id }) => type === 'result' && check_id === 'red');
	assert.deepEqual(
		[red.ordinal, red.status, red.exit_code, red.signal, red.error_code],
		[2, 'FAIL', 3, null, null]
	);
	assert.ok(
		stdout.includes(
			`    process: status=3 signal=none error=none\n    stdout:\n    told\n\n    stderr:\n    why\n`
		)
	);
	const receipt = JSON.parse(
		fs.readFileSync(path.join(home, 'failures', 'red', 'receipt.json'), 'utf8')
	);
	assert.deepEqual([receipt.capture.spawn_error, receipt.capture.spawn_threw], [false, false]);
	assert.equal(journal.at(-1).executed_count, 3);
	assert.deepEqual(
		journal
			.filter(({ type }) => type === 'start')
			.map(({ ordinal, check_id }) => [ordinal, check_id])
			.sort(),
		[
			[1, 'green'],
			[2, 'red'],
			[3, 'last']
		]
	);
});

test('a check that plants files runs alone, after all the others', (t) => {
	const slow = 'setTimeout(() => {}, 400)';
	const checks = [
		{ id: 'alone', feature: 'a', exclusive: true, ...says('') },
		{ id: 'alone-too', feature: 'a', exclusive: true, ...says('') },
		{ id: 'slow', feature: 'a', ...says(slow) },
		{ id: 'other', feature: 'a', ...says(slow) }
	];
	const { journal, stdout } = run(t, ['--jobs=4'], { checks });
	const rows = journal.slice(1, -1).map(({ type, check_id }) => `${type} ${check_id}`);
	assert.deepEqual(rows.slice(0, 2).sort(), ['start other', 'start slow']);
	assert.deepEqual(rows.slice(4), [
		'start alone',
		'result alone',
		'start alone-too',
		'result alone-too'
	]);
	assert.match(stdout, /^pool of 2 over 1: js\/alone,js\/alone-too$/m);
});

test(
	'a check stopped by a signal, or that says too much, is red',
	{ skip: process.platform === 'win32' },
	(t) => {
		const checks = [
			{
				id: 'killed',
				feature: 'a',
				...says("process.kill(process.pid, 'SIGKILL'); setTimeout(() => {}, 9e3)")
			},
			{ id: 'loud', feature: 'a', ...says("process.stdout.write('x'.repeat(1048577))") },
			{ id: 'full', feature: 'a', ...says("process.stdout.write('x'.repeat(1048576))") }
		];
		for (const jobs of ['--jobs=1', '--jobs=2']) {
			const { status, journal, home } = run(t, [jobs], { checks });
			assert.equal(status, 1);
			const row = (id) =>
				journal.find(({ type, check_id }) => type === 'result' && check_id === id);
			assert.deepEqual(
				[row('killed').status, row('killed').exit_code, row('killed').signal],
				['FAIL', null, 'SIGKILL'],
				jobs
			);
			assert.deepEqual([row('loud').status, row('full').status], ['FAIL', 'PASS'], jobs);
			assert.match(row('loud').error_code, /^(ENOBUFS|ERR_CHILD_PROCESS_STDIO_MAXBUFFER)$/);
			const capture = (id) =>
				JSON.parse(fs.readFileSync(path.join(home, 'failures', id, 'receipt.json'), 'utf8'))
					.capture;
			assert.equal(capture('loud').spawn_error, true);
			assert.equal(capture('killed').spawn_threw, false);
		}
	}
);

test('a check that cannot be started is red, and says why', (t) => {
	const checks = [{ id: 'odd', feature: 'a', cmd: 'bash', args: ['x'] }, GREEN];
	for (const jobs of ['--jobs=1', '--jobs=2']) {
		const { status, stdout, journal, home } = run(t, [jobs], { checks });
		assert.equal(status, 1);
		assert.ok(
			stdout.includes(
				'process: status=none signal=none error=none\n    stderr:\n    Error: Check odd names an unsupported command: bash'
			),
			stdout
		);
		const row = journal.find(({ type, check_id }) => type === 'result' && check_id === 'odd');
		assert.deepEqual([row.exit_code, row.status], [null, 'FAIL']);
		const { capture } = JSON.parse(
			fs.readFileSync(path.join(home, 'failures', 'odd', 'receipt.json'), 'utf8')
		);
		assert.deepEqual([capture.spawn_error, capture.spawn_threw], [true, true]);
	}
});

test('a check runs from the repository, without input, and leaves no Python cache', (t) => {
	const code =
		"const seen = require('fs').readFileSync(0, 'utf8'); console.log([process.cwd(), JSON.stringify(seen), process.env.PYTHONDONTWRITEBYTECODE, process.env.GUARDED].join(' ')); process.exit(1)";
	for (const jobs of ['--jobs=1', '--jobs=2']) {
		const seen = (guarded) =>
			run(t, [jobs], { checks: [{ id: 'look', feature: 'a', ...says(code) }], guarded }).stdout;
		assert.ok(seen(true).includes(`    ${REPO_ROOT} "" 1 look true\n`), jobs);
		assert.ok(
			seen(false).includes(`    ${REPO_ROOT} "" 1 \n`) ||
				seen(false).includes(`    ${REPO_ROOT} "" 1\n`),
			jobs
		);
	}
});

test('a green check that opened a file it does not name is red', (t) => {
	const { status, stdout, journal } = run(t, [], { guarded: true, refused: ['green', 'red'] });
	assert.equal(status, 1);
	assert.deepEqual(
		journal.filter(({ type }) => type === 'result').map((row) => row.status),
		['FAIL', 'FAIL', 'PASS']
	);
	assert.ok(stdout.includes('    stderr:\n    green opened another file\n'), stdout);
	// A check already red keeps its own reason.
	assert.ok(!stdout.includes('red opened another file'));
});

test('a check that leaves no result fails the run', (t) => {
	const { status, stderr, stdout } = run(t, ['--jobs=2'], { lose: true });
	assert.equal(status, 1);
	assert.match(stderr, /Error: 2 of 3 planned checks have a result\./);
	assert.ok(!stdout.includes('passed'));
});

test('the run says which commit and which run of CI it is, when it knows', (t) => {
	const header = (env) => run(t, [], { checks: [GREEN], env }).journal[0];
	const known = header({
		GITHUB_SHA: 'a'.repeat(40),
		GITHUB_RUN_ID: '12',
		GITHUB_RUN_ATTEMPT: '2'
	});
	assert.deepEqual(
		[known.ci_source_sha, known.ci_run_id, known.ci_run_attempt],
		['a'.repeat(40), '12', '2']
	);
	for (const [GITHUB_SHA, id] of [
		['a'.repeat(41), '012'],
		[`x${'a'.repeat(40)}`, '1x'],
		['A'.repeat(40), 'x1']
	]) {
		const unknown = header({ GITHUB_SHA, GITHUB_RUN_ID: id, GITHUB_RUN_ATTEMPT: id });
		assert.deepEqual(
			[unknown.ci_source_sha, unknown.ci_run_id, unknown.ci_run_attempt],
			[null, null, null]
		);
	}
});

test('without a folder of CI, the journal goes to the temporary one', (t) => {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-suite-tmp-'));
	t.after(() => fs.rmSync(folder, { recursive: true, force: true }));
	const { stdout } = run(t, [], {
		checks: [GREEN],
		env: { RUNNER_TEMP: '', TMPDIR: folder, TEMP: folder, TMP: folder }
	});
	assert.ok(stdout.includes(`Timing journal: ${path.join(folder, 'ergopti-js-suite-')}`), stdout);
});

test('--full adds the slow suites at the end', { skip: process.platform === 'win32' }, (t) => {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-suite-npm-'));
	t.after(() => fs.rmSync(folder, { recursive: true, force: true }));
	fs.writeFileSync(path.join(folder, 'npm'), '#!/bin/sh\necho "npm $*"\nexit 4\n', { mode: 0o755 });
	const { stdout, journal } = run(t, ['--full'], {
		checks: [GREEN],
		env: { PATH: `${folder}:${process.env.PATH}` }
	});
	assert.ok(
		stdout.includes(`\n${nameOf('layout', 'display_plus')} JS validation suite (full)\n${RULE}\n`)
	);
	assert.deepEqual([journal[0].mode, journal[0].planned_count], ['full', 3]);
	assert.deepEqual(
		journal
			.filter(({ type }) => type === 'result')
			.map((row) => [row.check_id, row.global_ordinal, row.name, row.reproduce]),
		[
			['green', 1, 'check green', 'run green'],
			['slow-properties', 2, 'property-based tests (fast-check)', 'npm run test:properties'],
			['slow-mutation', 3, 'mutation tests (Stryker)', 'npm run test:mutation']
		]
	);
	for (const name of ['properties', 'mutation'])
		assert.ok(stdout.includes(`    npm run --silent test:${name}\n`), stdout);
	fs.writeFileSync(path.join(folder, 'npm'), '#!/bin/sh\n', { mode: 0o755 });
	const green = run(t, ['--full'], {
		checks: [GREEN],
		env: { PATH: `${folder}:${process.env.PATH}` }
	});
	assert.ok(green.stdout.endsWith('✅  All 3 JS check(s) passed.\n\n'), green.stdout);
});

test('the inventory is listed without running a check', (t) => {
	const { status, stdout, folder } = run(t, ['--list-features'], { platform: 'win32' });
	assert.equal(status, 0);
	assert.equal(
		stdout,
		`${JSON.stringify({ features: ['alpha', 'beta'], inventory_sha256: 'd'.repeat(64), platform: 'win32', planned_count: 3 })}\n`
	);
	assert.deepEqual(fs.readdirSync(folder), []);
});
