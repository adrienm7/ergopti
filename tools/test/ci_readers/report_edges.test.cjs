// tools/test/ci_readers/report_edges.test.cjs

/**
 * ==============================================================================
 * MODULE: Reporter Edges Tests
 * DESCRIPTION:
 * The borders of report.cjs: a summary it cannot write, a list of one or of two, and the
 * last detail that fits a notice.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const test = require('node:test');

const REPORTER = path.join(__dirname, '..', 'report.cjs');
const SKIP = ' # SKIP NOT EXECUTED: no screen';

/** Reports a captured output, on GitHub, with the arguments and the summary file given. */
function report(t, output, { args = [], summary = '' } = {}) {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-report-edges-'));
	t.after(() => fs.rmSync(folder, { recursive: true, force: true }));
	const capture = path.join(folder, 'capture');
	fs.writeFileSync(capture, output);
	return spawnSync(process.execPath, [REPORTER, ...args, '--', 'PARSE_FILE', capture], {
		encoding: 'utf8',
		env: { ...process.env, GITHUB_ACTIONS: 'true', GITHUB_STEP_SUMMARY: summary }
	});
}

test('a summary that cannot be written is told, and changes no verdict', (t) => {
	const nowhere = path.join(os.tmpdir(), 'no', 'such', 'folder', 'file');
	const green = '# 1 passed, 0 failed.';
	for (const given of [{ args: ['--json', nowhere] }, { summary: nowhere }]) {
		const { status, stderr } = report(t, green, given);
		assert.equal(status, 0);
		assert.match(stderr, /^\[report:tests\] a summary was not written: ENOENT.*\n$/);
	}
	assert.equal(report(t, green).stderr, '');
});

test('each test of a list has its own line of the summary', (t) => {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-report-list-'));
	t.after(() => fs.rmSync(folder, { recursive: true, force: true }));
	const summary = path.join(folder, 'summary');
	const output = [
		'not ok 1 - a',
		'not ok 2 - b',
		`ok 3 - c${SKIP}`,
		`ok 4 - d${SKIP}`,
		'# 0 passed, 2 failed, 2 not executed.'
	];
	report(t, output.join('\n'), { summary });
	const text = fs.readFileSync(summary, 'utf8');
	assert.ok(text.includes('\n- a\n- b\n</details>\n'), text);
	assert.ok(text.includes('\n- c: no screen\n- d: no screen\n</details>\n'), text);
});

test('one timed test is a slowest test', (t) => {
	const { stdout } = report(t, 'ok 1 - a\n# duration_ms 1 2\n# 1 passed, 0 failed.');
	assert.ok(stdout.endsWith('[report:tests] slowest 1 test(s):\n         2.0 ms  a\n'), stdout);
});

test('the last detail that fits exactly is kept', (t) => {
	const LIMIT = 48 * 1024;
	const footer = (count) =>
		`\n${count} failure detail${count === 1 ? '' : 's'} omitted because the annotation message budget was exceeded. Full details remain in the runner output.`;
	// GitHub receives each line end as three characters.
	const size = (text) => text.replaceAll('\n', '%0A').length;
	const room = LIMIT - size('2 failure details:\n') - size(footer(2)) - size('1. \n');
	const long = 'y'.repeat(LIMIT);
	const notice = (first) =>
		report(t, `not ok 1 - ${first}\nnot ok 2 - ${long}\n# 0 passed, 2 failed.`)
			.stdout.split('\n')
			.find((line) => line.startsWith('::notice title=tests all failures::'));
	assert.ok(notice('x'.repeat(room)).includes('%0A1. xxx'));
	assert.ok(notice('x'.repeat(room)).endsWith(footer(1).replace('\n', '%0A')));
	assert.ok(notice('x'.repeat(room + 1)).endsWith(footer(2).replace('\n', '%0A')));
});

test('totals that end a stream without a line end are read', () => {
	const code = "process.stdout.write('# 1 passed, 0 failed.')";
	const env = { ...process.env, GITHUB_ACTIONS: '' };
	const run = spawnSync(process.execPath, [REPORTER, '--', process.execPath, '-e', code], {
		encoding: 'utf8',
		env
	});
	assert.equal(run.status, 0, run.stdout);
});

test('an option of the command measured is not one of the report', () => {
	const run = spawnSync(
		process.execPath,
		[
			REPORTER,
			'--',
			process.execPath,
			'-e',
			"console.log('# 1 passed, 0 failed.')",
			'--',
			'--name',
			'x',
			'y'
		],
		{ encoding: 'utf8', env: { ...process.env, GITHUB_ACTIONS: '' } }
	);
	assert.equal(run.status, 0, run.stderr);
	assert.match(run.stdout, /\[report:tests\] /);
});
