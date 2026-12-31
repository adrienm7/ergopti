// tools/test/ci_readers/report_output.test.cjs

/**
 * ==============================================================================
 * MODULE: Reporter Output Tests
 * DESCRIPTION:
 * What report.cjs writes of a run: the lines a person reads, GitHub's annotations and job
 * summary, and the JSON other tools read.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const test = require('node:test');
const { rel } = require('../../lib/repo-paths.cjs');

const REPORTER = path.join(__dirname, '..', 'report.cjs');
const SKIP = ' # SKIP NOT EXECUTED: no screen';
const RED = '\x1b[31mFAIL\x1b[0m';
const GREEN = '\x1b[32mPASS\x1b[0m';
const YELLOW = (word) => `\x1b[33m${word}\x1b[0m`;
const ROW = {
	schema: 1,
	id: 1,
	kind: 'case',
	status: 'pass',
	driver: 'linux',
	module: 'm',
	name: 'n',
	timing_error: '',
	elapsed_ms: 1234.56
};

/** Reports a captured output, or a child that prints it and ends. */
function report(
	t,
	output,
	{ github = false, child = null, args = ['--name', 'suite'], json = true } = {}
) {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-report-'));
	t.after(() => fs.rmSync(folder, { recursive: true, force: true }));
	const [capture, receipt, summary] = ['capture', 'json', 'summary'].map((name) =>
		path.join(folder, name)
	);
	fs.writeFileSync(capture, output);
	const command = child
		? [
				process.execPath,
				'-e',
				`process.stdout.write(require('fs').readFileSync(process.argv[1]));${child}`,
				capture
			]
		: ['PARSE_FILE', capture];
	const run = spawnSync(
		process.execPath,
		[REPORTER, ...args, ...(json ? ['--json', receipt] : []), '--', ...command],
		{
			encoding: 'utf8',
			env: {
				...process.env,
				GITHUB_ACTIONS: github ? 'true' : '',
				GITHUB_STEP_SUMMARY: github === 'no summary' ? '' : summary
			}
		}
	);
	const text = (file) => (fs.existsSync(file) ? fs.readFileSync(file, 'utf8') : null);
	return { ...run, receipt, json: text(receipt), summary: text(summary) };
}

test('a green run', (t) => {
	const { status, stdout, stderr, json, summary } = report(t, '# 1234 passed, 0 failed.');
	assert.deepEqual([status, stderr, summary], [0, '', null]);
	assert.equal(
		stdout,
		`\n[report:suite] ${GREEN} — 1\u202F234 passed, 0 failed (exit 0, format tap).\n`
	);
	assert.equal(
		json,
		JSON.stringify(
			{
				name: 'suite',
				format: 'tap',
				counts_available: true,
				passed: 1234,
				failed: 0,
				not_executed: 0,
				not_executed_cases: [],
				exit_code: 0,
				failures: []
			},
			null,
			2
		)
	);
});

test('a green run on GitHub', (t) => {
	const { stdout, summary } = report(t, '# 1234 passed, 0 failed.', { github: true });
	assert.equal(
		stdout,
		'::notice title=suite::suite: 1\u202F234 passed, 0 failed\n' +
			`\n[report:suite] ${GREEN} — 1\u202F234 passed, 0 failed (exit 0, format tap).\n`
	);
	assert.equal(summary, '### suite\n\n- ✅ 1\u202F234 passed\n- ✅ 0 failed\n');
});

const MIXED = [
	'not ok 1 - 5% a — why',
	'# duration_ms 1 2',
	`ok 2 - b|c${SKIP}`,
	'# duration_ms 2 12345.67',
	'# 0 passed, 1 failed, 1 not executed.'
].join('\n');
const MIXED_END =
	`\n[report:suite] ${RED} — 0 passed, 1 failed, 1 NOT EXECUTED (exit 1, format tap).\n` +
	'[report:suite] slowest 2 test(s):\n     12345.7 ms  b|c: no screen\n         2.0 ms  5% a — why\n';

test('a red run with a test left out', (t) => {
	const { status, stdout, json } = report(t, MIXED);
	assert.deepEqual([status, stdout], [1, MIXED_END]);
	assert.deepEqual(JSON.parse(json), {
		name: 'suite',
		format: 'tap',
		counts_available: true,
		passed: 0,
		failed: 1,
		not_executed: 1,
		not_executed_cases: ['b|c: no screen'],
		exit_code: 1,
		failures: ['5% a — why'],
		slowest: [
			{ name: 'b|c: no screen', elapsed_ms: 12345.67 },
			{ name: '5% a — why', elapsed_ms: 2 }
		]
	});
});

test('a red run with a test left out, on GitHub', (t) => {
	const { stdout, summary } = report(t, MIXED, { github: true });
	assert.equal(
		stdout,
		[
			'::error title=suite test failed::5%25 a — why',
			'::warning title=suite test NOT EXECUTED::b|c: no screen',
			'::notice title=suite all failures::1 failure detail:%0A1. 5%25 a — why%0A',
			'::notice title=suite::suite: 0 passed, 1 failed, 1 NOT EXECUTED',
			MIXED_END
		].join('\n')
	);
	assert.equal(
		summary,
		'### suite\n\n- ✅ 0 passed\n- ❌ 1 failed\n- ⚠️ 1 NOT EXECUTED on this host (not passed)\n' +
			'\n<details open><summary>Not executed</summary>\n\n- b|c: no screen\n</details>\n' +
			'\n<details><summary>Failures</summary>\n\n- 5% a — why\n</details>\n' +
			'\n<details><summary>Slowest 2 test(s)</summary>\n\n| ms | test |\n| ---: | --- |\n' +
			'| 12345.7 | b\\|c: no screen |\n| 2.0 | 5% a — why |\n</details>\n'
	);
});

test('a run that only left tests out is no pass', (t) => {
	const { status, stdout } = report(t, `ok 1 - b${SKIP}\n# 0 passed, 0 failed, 1 not executed.`);
	assert.equal(status, 0);
	assert.equal(
		stdout,
		`\n[report:suite] ${YELLOW('NOT EXECUTED')} — 0 passed, 0 failed, 1 NOT EXECUTED (exit 0, format tap).\n`
	);
});

test('a run without its totals is incomplete, wherever it is told', (t) => {
	const { status, stdout, summary, json } = report(t, '', { github: true });
	assert.equal(status, 1);
	assert.equal(
		stdout,
		'::notice title=suite::suite: INCOMPLETE — terminal counts unavailable\n' +
			`\n[report:suite] ${RED} — terminal counts unavailable (exit 1, format unknown).\n`
	);
	assert.equal(summary, '### suite\n\n- INCOMPLETE: terminal counts unavailable (exit 1).\n');
	assert.deepEqual([JSON.parse(json).passed, JSON.parse(json).failed], [null, null]);
});

test('each red test has its annotation, and all of them one notice', (t) => {
	const output = 'not ok 1 - a\nnot ok 2 - b\n# 0 passed, 2 failed.';
	const lines = report(t, output, { github: true, args: ['--name', 'a%b'] }).stdout.split('\n');
	assert.deepEqual(lines.slice(0, 4), [
		'::error title=a%25b test failed::a',
		'::error title=a%25b test failed::b',
		'::notice title=a%25b all failures::2 failure details:%0A1. a%0A2. b%0A',
		'::notice title=a%25b::a%25b: 0 passed, 2 failed'
	]);
});

test('a notice too long for GitHub leaves out the longest details, and counts them', (t) => {
	const notice = (failures) => {
		const output = `${failures.map((name, at) => `not ok ${at + 1} - ${name}`).join('\n')}\n# 0 passed, ${failures.length} failed.`;
		const line = report(t, output, { github: true })
			.stdout.split('\n')
			.find((text) => text.startsWith('::notice title=suite all failures::'));
		return line
			.slice('::notice title=suite all failures::'.length)
			.replaceAll('%0A', '\n')
			.replaceAll('%25', '%');
	};
	const LIMIT = 48 * 1024;
	const omitted = (count, details) =>
		`\n${count} failure detail${details} omitted because the annotation message budget was exceeded. Full details remain in the runner output.`;
	// The size counts the bytes GitHub receives: each line end takes three, an accent two.
	const head = Buffer.byteLength('1 failure detail:%0A1. %0A');
	const fits = `é${'x'.repeat(LIMIT - head - 2)}`;
	assert.equal(notice([fits]), `1 failure detail:\n1. ${fits}\n`);
	assert.equal(notice([`${fits}x`]), `1 failure detail:\n${omitted(1, '')}`);
	const long = 'y'.repeat(LIMIT);
	assert.equal(
		notice(['a', long, 'b', `${long}y`]),
		`4 failure details:\n1. a\n3. b\n${omitted(2, 's')}`
	);
	const half = 'z'.repeat(LIMIT / 2);
	assert.equal(
		notice([half, `${half}z`, 'c']),
		`3 failure details:\n1. ${half}\n3. c\n${omitted(1, '')}`
	);
});

test('timing rows that are damaged make the run incomplete', (t) => {
	const output = `# lua_timing ${JSON.stringify(ROW)}\n# lua_timing {\nPassed tests: 1\nFailed tests: 0\n`;
	const told = (json) =>
		`Lua timing INCOMPLETE: 1 error(s), 1 parsed record(s). Timing input: capture file. Assertion counts are unchanged. ${json} Rerun the same test command with stdout and stderr captured separately.`;
	const details = '1 failure detail:\n1. Timing input line 2: malformed JSON\n';
	const run = report(t, output, { github: true });
	const text = `${told(`Inspect timing_errors in ${run.receipt}.`)}\n${details}`;
	assert.equal(run.status, 1);
	assert.equal(
		run.stderr,
		`${text
			.split('\n')
			.map((line) => `[report:suite] ${line}`)
			.join('\n')}\n`
	);
	assert.deepEqual(run.stdout.split('\n').slice(0, 2), [
		`::notice title=suite timing incomplete::${text.replaceAll('\n', '%0A')}`,
		'::notice title=suite::suite: 1 passed, 0 failed — Lua timing INCOMPLETE'
	]);
	assert.ok(run.summary.endsWith(`| 1234.6 | m: n |\n</details>\n\n${text}\n`));
	assert.deepEqual(JSON.parse(run.json).timings, [ROW]);
	assert.deepEqual(JSON.parse(run.json).timing_errors, ['Timing input line 2: malformed JSON']);
	const alone = report(t, '# lua_timing {\n# 1 passed, 0 failed.', { json: false });
	assert.match(
		alone.stderr,
		/1 error\(s\), 0 parsed record\(s\)\..* Use --json to retain timing_errors\. /
	);
	const child = report(t, output, { child: ';' });
	assert.match(child.stderr, /Timing input: child stdout\./);
	assert.equal(child.status, 1);
});

test('the output of a child goes through as it is, both its streams', (t) => {
	const output = '# 1 passed, 0 failed.\né\n';
	const { status, stdout, stderr, json } = report(t, output, {
		child: "process.stderr.write('told\\n')"
	});
	assert.deepEqual([status, stderr], [0, 'told\n']);
	assert.equal(
		stdout,
		`${output}\n[report:suite] ${GREEN} — 1 passed, 0 failed (exit 0, format tap).\n`
	);
	assert.ok(!('signal' in JSON.parse(json)));
	const errors = report(t, '', {
		child:
			"const all = Buffer.from('not ok 1 - é\\n# 0 passed, 1 failed.'); process.stderr.write(all.subarray(0, 12)); setTimeout(() => process.stderr.write(all.subarray(12)), 200)"
	});
	assert.deepEqual(JSON.parse(errors.json).failures, ['é']);
	const cut = report(
		t,
		Buffer.concat([Buffer.from('# 1 passed, 0 failed.\n'), Buffer.from([0xc3])]),
		{ child: ';' }
	);
	assert.equal(cut.status, 0);
});

test('a character cut between two pieces of the output is read whole', (t) => {
	const { json } = report(t, '', {
		child:
			"const all = Buffer.from('not ok 1 - é\\n# 0 passed, 1 failed.'); process.stdout.write(all.subarray(0, 12)); setTimeout(() => process.stdout.write(all.subarray(12)), 200)"
	});
	assert.deepEqual(JSON.parse(json).failures, ['é']);
});

test(
	'a child ended by a signal is red, and the signal is told',
	{ skip: process.platform === 'win32' },
	(t) => {
		const { status, stderr, json, stdout } = report(t, '# 1 passed, 0 failed.\n', {
			child: "setTimeout(() => process.kill(process.pid, 'SIGKILL'), 100)"
		});
		assert.equal(status, 1);
		assert.equal(stderr, '[report:suite] child terminated by signal SIGKILL\n');
		assert.equal(JSON.parse(json).signal, 'SIGKILL');
		assert.match(stdout, /FAIL.*\(exit 1, format tap\)/);
	}
);

test('a summary or a JSON that cannot be written changes no verdict', (t) => {
	const { status } = report(t, '# 1 passed, 0 failed.', {
		github: true,
		json: false,
		args: ['--json', path.join(os.tmpdir(), 'no', 'such', 'folder', 'x.json')]
	});
	assert.equal(status, 0);
	const none = report(t, '# 1 passed, 0 failed.', { github: 'no summary' });
	assert.deepEqual([none.status, none.stderr, none.summary], [0, '', null]);
	const env = { ...process.env, GITHUB_ACTIONS: 'true', GITHUB_STEP_SUMMARY: os.tmpdir() };
	const child = ['--', process.execPath, '-e', "console.log('# 1 passed, 0 failed.')"];
	assert.equal(spawnSync(process.execPath, [REPORTER, ...child], { env }).status, 0);
});

test('the command needs a program to run', () => {
	const run = (...args) => spawnSync(process.execPath, [REPORTER, ...args], { encoding: 'utf8' });
	const usage = `Usage: node ${rel('tools.test')}/report.cjs --name <label> [--json out.json] -- <cmd> [args…]\n`;
	for (const args of [[], ['--name', 'x'], ['--'], ['node', '-e', '']]) {
		const { status, stdout, stderr } = run(...args);
		assert.deepEqual([status, stdout, stderr], [2, '', usage]);
	}
	const absent = run('--', path.join(os.tmpdir(), 'no-such-program'));
	assert.deepEqual([absent.status, absent.stdout], [2, '']);
	assert.match(absent.stderr, /^\[report:tests\] failed to spawn: .*ENOENT\n$/);
	const code = "console.log('# 1 passed, 0 failed.\\n' + process.argv.slice(1))";
	const named = run('--', process.execPath, '-e', code, '--', '--name', 'mine');
	assert.match(named.stdout, /^# 1 passed, 0 failed\.\n--name,mine\n/);
	assert.match(named.stdout, /\[report:tests\]/);
});
