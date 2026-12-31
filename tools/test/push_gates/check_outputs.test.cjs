// tools/test/push_gates/check_outputs.test.cjs

/**
 * ==============================================================================
 * MODULE: What A Red Check Says Units
 * DESCRIPTION:
 * A red check is excused when it says what it says on the base. These hold what is
 * taken out of a line because the next run would say it otherwise, and nothing more:
 * a value taken out by mistake is a new failure nobody sees.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { test } = require('node:test');
const { compareOutputs, outputsOf, repeatable } = require('../lib/check-outputs.cjs');

const ROOT = path.join(os.tmpdir(), 'push-gates (one+two)');
const line = (text, root = 'nowhere') => repeatable(text, root)[0];

test('what another run would say otherwise has a sign in its place', () => {
	const signs = {
		'at 2026-12-30T17:40:12.123Z it': 'at <time> it',
		'at 2026-12-30 17:40 it': 'at <time> it',
		'at 1767110400000 it': 'at <time> it',
		'at 17:40:12.5 it': 'at <time> it',
		'took 12.5 ms, 3 seconds': 'took <duration>, <duration>',
		'duration_ms: 12.5': 'duration_ms: <duration>',
		'table: 0x7fAB12': 'table: <address>',
		'in x-aB3dE9/run': 'in x-<random>/run',
		'on 127.0.0.1:8080 and localhost:90': 'on 127.0.0.1:<port> and localhost:<port>',
		'pid 1234, process=55': 'pid <pid>, process=<pid>',
		'[3/12] FAIL a': '[<count>] FAIL a',
		'FAIL 3/12 a': 'FAIL <count> a',
		'not ok 7 - a': 'not ok <count> - a',
		'fail 7 cases': 'fail <count> cases',
		'x/a.cjs:12:5: wrong': 'x/a.cjs:<line>: wrong',
		'x/a.toml:12 wrong': 'x/a.toml:<line> wrong'
	};
	for (const [said, kept] of Object.entries(signs)) assert.equal(line(said), kept);
});

test('every other number is what the check found', () => {
	for (const said of [
		'expected 12, got 13',
		'baseline 3 -> 4',
		'2026-12-30 is the date',
		'x/a.txt:12 wrong',
		'the 3/12 of it',
		'a.b.c-abcdef',
		'port 8080'
	])
		assert.equal(line(said), said);
});

test('a checkout and the temporary folder are the same in every spelling', () => {
	const said = [
		`in ${ROOT}/a.js`,
		`at file://${ROOT}/a.js twice ${ROOT}/b.js`,
		`in ${os.tmpdir()}/other-folder/x.txt, then ${os.tmpdir()}/b`
	].join('\n');
	assert.deepEqual(repeatable(said, ROOT), [
		'at <checkout>/a.js twice <checkout>/b.js',
		'in <checkout>/a.js',
		'in <temporary>, then <temporary>'
	]);
	const windows = 'C:\\work (x)\\repo';
	assert.deepEqual(
		repeatable(
			['1 C:\\work (x)\\repo\\a', '2 C:/work (x)/repo/a', '3 C:\\\\work (x)\\\\repo\\\\a'].join(
				'\n'
			),
			windows
		),
		['1 <checkout>\\a', '2 <checkout>/a', '3 <checkout>\\\\a']
	);
});

test('a checkout reached through a link is the same checkout', (t) => {
	const folder = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'push-gates-link-')));
	t.after(() => fs.rmSync(folder, { recursive: true, force: true }));
	const real = path.join(folder, 'link-target');
	const link = path.join(folder, 'link');
	fs.mkdirSync(real);
	fs.symlinkSync(real, link, 'junction');
	assert.deepEqual(repeatable(`1 ${real}/a\n2 ${link}/a`, link), [
		'1 <checkout>/a',
		'2 <checkout>/a'
	]);
});

test('lines are trimmed and sorted, one said twice stays twice, and the silent ones go', () => {
	const silent = [
		'# lua_timing {}',
		'at x (/a.cjs:3:1)',
		'at Array.map (native)',
		'at new Promise (<anonymous>)',
		'ok 1 - a',
		'PASS a',
		'passed',
		'✓ a',
		'Node.js v22.1.0',
		'   ^^^~~ ',
		''
	];
	assert.deepEqual(repeatable(['  b', '\x1b[31ma\x1b[0m', 'b', ...silent].join('\r\n'), 'x'), [
		'a',
		'b',
		'b'
	]);
	for (const said of ['okay', 'at last', 'passwords differ', 'Node.js is old'])
		assert.equal(line(said), said);
});

/** The capture of one red check, as run-js-suite.cjs leaves it. */
function captured(t, receipt = {}) {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'push-gates-capture-'));
	t.after(() => fs.rmSync(folder, { recursive: true, force: true }));
	const own = path.join(folder, 'run', 'failures', 'x');
	fs.mkdirSync(own, { recursive: true });
	fs.writeFileSync(path.join(own, 'stdout.txt'), 'sortie é');
	fs.writeFileSync(path.join(own, 'stderr.txt'), 'erreur');
	const whole = { check_id: 'x', exit_code: 3, signal: null, error_code: null, ...receipt };
	fs.writeFileSync(path.join(own, 'receipt.json'), JSON.stringify(whole));
	return folder;
}

test('a red check says its exit status and both its streams', (t) => {
	assert.deepEqual(
		[...outputsOf(captured(t), 'nowhere')],
		[['x', { lines: ['exit code 3', 'erreur', 'sortie é'], cut: false }]]
	);
	assert.equal(outputsOf(captured(t, { signal: 'SIGKILL' }), 'x').get('x').cut, true);
	assert.equal(outputsOf(captured(t, { error_code: 'ENOBUFS' }), 'x').get('x').cut, true);
	assert.equal(outputsOf(path.join(os.tmpdir(), 'push-gates-absent'), 'x').size, 0);
});

test('only a whole output with no new line is known, and the others are shown', () => {
	const ran = (cut, ...lines) => ({ lines, cut });
	const here = new Map([
		['same', ran(false, 'a')],
		['less', ran(false, 'a')],
		['twice', ran(false, 'a', 'a')],
		['killed', ran(true, 'a')],
		['fixed', ran(false, 'a')]
	]);
	const base = { same: ['a'], less: ['a', 'b'], twice: ['a', 'c'], killed: ['a'], silent: ['a'] };
	assert.deepEqual(compareOutputs([...here.keys(), 'silent'], here, base), {
		known: ['same', 'less'],
		report: [
			'twice is red on the base too, but says something else here:',
			'  here: a',
			'  base: c',
			'killed is red on the base too, but did not reach its end here:',
			'silent is red on the base too, but did not reach its end here:',
			'  base: a'
		]
	});
});
