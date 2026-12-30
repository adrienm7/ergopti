// tools/test/ci_readers/layout_matrix_summary.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Matrix Summary Tests
 * DESCRIPTION:
 * The table of the job summary names every case of the Windows layout matrix: a red one is
 * never covered by a later green, and a layout the shared list does not hold is refused.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const test = require('node:test');
const { abs } = require('../../lib/repo-paths.cjs');
const { summarize } = require('../layout-matrix-summary.cjs');

const CLASSES = [
	{ id: 'fr', label: 'French' },
	{ id: 'us', label: 'US' }
];
const line = (status, id, what, rest = '') =>
	`${status} 7 - layout matrix [${id}] keys: ${what} (layout-matrix)${rest}`;
const SKIPPED = ' # SKIP NOT EXECUTED: no such layout here';
/** The cells of one feature, in the order of the classes. */
const cells = (tap, what) => {
	const row = summarize(tap, CLASSES)
		.markdown.split('\n')
		.find((text) => text.startsWith(`| keys: ${what} |`));
	return row
		.split('|')
		.slice(2, -1)
		.map((cell) => cell.trim());
};

test('the whole table of a run', () => {
	const tap = [
		'1..4',
		line('ok', 'us', 'types'),
		line('ok', 'fr', 'types'),
		line('not ok', 'fr', 'holds', ' — why'),
		line('ok', 'us', 'holds', SKIPPED),
		line('ok', 'us', 'waits'),
		'ok 9 - another test'
	].join('\r\n');
	assert.deepEqual(summarize(tap, CLASSES), {
		markdown: [
			'### Windows layout matrix',
			'',
			'| Feature | French | US |',
			'|---|---|---|',
			'| keys: types | pass | pass |',
			'| keys: holds | FAIL | n/e |',
			'| keys: waits | - | pass |',
			'',
			'5 cases, 1 failed.',
			''
		].join('\n'),
		cases: 5,
		failures: 1
	});
});

test('of two results of one case, the table shows the worse', () => {
	const [red, green, left] = [
		line('not ok', 'fr', 'x'),
		line('ok', 'fr', 'x'),
		line('ok', 'fr', 'x', SKIPPED)
	];
	for (const [first, second, shown] of [
		[red, green, 'FAIL'],
		[green, red, 'FAIL'],
		[red, left, 'FAIL'],
		[left, red, 'FAIL'],
		[left, green, 'n/e'],
		[green, left, 'n/e']
	])
		assert.deepEqual(cells(`${first}\n${second}`, 'x'), [shown, '-']);
});

test('a case of a layout the list does not hold is refused', () => {
	assert.throws(() => summarize(line('not ok', 'zz', 'x'), CLASSES), /layout zz/);
});

test('the command prints the table, and refuses results without a case or a file', (t) => {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-matrix-'));
	t.after(() => fs.rmSync(folder, { recursive: true, force: true }));
	const file = path.join(folder, 'results.txt');
	const run = (...args) =>
		spawnSync(
			process.execPath,
			[path.join(__dirname, '..', 'layout-matrix-summary.cjs'), ...args],
			{
				encoding: 'utf8'
			}
		);
	const { classes } = require(abs('ergoptia.shared', 'tests/fixtures/os_layout_classes.json'));
	fs.writeFileSync(file, line('ok', classes[0].id, 'types'));
	const whole = run('--input', file);
	assert.deepEqual([whole.status, whole.stderr], [0, '']);
	assert.equal(whole.stdout, summarize(fs.readFileSync(file, 'utf8'), classes).markdown);
	fs.writeFileSync(file, 'ok 1 - another test\n');
	const empty = run('--input', file);
	assert.equal(empty.status, 1);
	assert.match(empty.stderr, /^The results hold no layout matrix case\.\n$/);
	assert.match(empty.stdout, /^### Windows layout matrix\n/);
	for (const args of [[], ['--input'], [file]]) {
		const refused = run(...args);
		assert.deepEqual([refused.status, refused.stdout], [2, '']);
		assert.match(refused.stderr, /^usage: /);
	}
});
