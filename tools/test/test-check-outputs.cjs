// tools/test/test-check-outputs.cjs

/**
 * ==============================================================================
 * MODULE: A Red JS Check Is Excused By What It Says
 * DESCRIPTION:
 * Runs real red checks through the runner of the JS suite, in a checkout and in
 * its base, and holds what the comparison calls new, and what it calls a repeat.
 *
 * ROOT CAUSE ENCODED:
 * A check red on the base was excused whatever it said: a ratchet already red
 * hid each count a later change added to it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { compareOutputs, outputsOf, repeatable } = require('./lib/check-outputs.cjs');
const { judgeRed } = require('./verify-change.cjs');
const repoPaths = require('../lib/repo-paths.cjs');

const lines = (...said) => said.join('\n');

// ==================================================
// ==================================================
// ======= 1/ What two runs repeat ==================
// ==================================================
// ==================================================

const parent = fs.mkdtempSync(path.join(os.homedir(), '.check-outputs-'));
process.once('exit', () => fs.rmSync(parent, { recursive: true, force: true }));
const checkout = (name) => {
	const folder = path.join(parent, name);
	fs.mkdirSync(folder);
	return folder;
};
const HERE = checkout('here');
const BASE = checkout('base of the change');

/** The same failure as two runs print it. */
const said = (root, seed) =>
	lines(
		`${root}/${repoPaths.expand('{tools}')}/a.cjs:${seed}`,
		'  throw new AssertionError(obj);',
		'  ^',
		'',
		`AssertionError [ERR_ASSERTION]: ${root}/${repoPaths.expand('{tools}')}/b.cjs:${seed}:4 is wrong`,
		`    at Object.<anonymous> (${root}/${repoPaths.expand('{tools}')}/a.cjs:${seed}:9)`,
		'    at node:internal/main/run_main_module:36:49 {',
		`  file: 'file://${root}/${repoPaths.expand('{tools}')}/a.cjs',`,
		`browserType.launch: no browser at ${path.join(os.tmpdir(), `run-${seed}`, 'chrome')}`,
		`FAIL ${seed}/481 — a rule`,
		`duration: ${seed}.5 ms, then ${seed} s`,
		`connect ECONNREFUSED 127.0.0.1:${seed}`,
		`at ${String(seed % 24).padStart(2, '0')}:12:13 pid ${seed} read 0x${seed}`,
		`ok ${seed} - a passed case`,
		`{"started_ms":1798350${String(seed).padStart(6, '0')}}`,
		`# lua_timing {"id":${seed}}`,
		`{"duration_ms":${seed}.25,"log":"a b-x${seed}Ab/unit.log"}`.replace(
			/x\d+/,
			`x${String(seed).padStart(3, '0').slice(-3)}`
		),
		`\u001b[31m[FAIL]\u001b[0m a rule`,
		'Node.js v22.22.2'
	);
assert.deepEqual(repeatable(said(HERE, 41), HERE), repeatable(said(BASE, 5873), BASE));
assert.deepEqual(repeatable('b\r\n a\nb', HERE), ['a', 'b', 'b'], 'the order is not compared');

for (const [first, second] of [
	['a.cjs: slash 0 -> 1', 'a.cjs: slash 0 -> 2'],
	['1 new count(s)', '2 new count(s)'],
	['expected: <3>', 'expected: <4>'],
	['a.cjs:3 is wrong', 'b.cjs:3 is wrong'],
	['the menu-layout page', 'the menu-metric page']
])
	assert.notDeepEqual(repeatable(first, HERE), repeatable(second, HERE), `${first} / ${second}`);

// ==================================================
// ==================================================
// ======= 2/ New beside known ======================
// ==================================================
// ==================================================

const ran = (...says) => ({ lines: [...says], cut: false });
const compared = (here, base) => compareOutputs(['x'], new Map([['x', here]]), { x: base });

assert.deepEqual(compared(ran('a', 'b'), ['b', 'a']).known, ['x']);
assert.deepEqual(compared(ran('a'), ['a', 'b']).known, ['x'], 'a failure less is not new');
assert.deepEqual(compared(ran('a', 'b'), ['a', 'c']), {
	known: [],
	report: ['x is red on the base too, but says something else here:', '  here: b', '  base: c']
});
assert.deepEqual(compared(ran('a', 'a'), ['a']).known, [], 'the same finding once more is new');
assert.deepEqual(compared({ lines: ['a'], cut: true }, ['a']).known, [], 'a killed check');
assert.deepEqual(
	compareOutputs(['x'], new Map(), { x: ['a'] }).known,
	[],
	'a check that left nothing'
);
assert.deepEqual(
	compareOutputs(['x'], new Map([['x', ran('a')]]), {}),
	{ known: [], report: [] },
	'a check green on the base needs no comparison'
);

// ==================================================
// ==================================================
// ======= 3/ Through the verdict ===================
// ==================================================
// ==================================================

/** The journal and the capture run-js-suite.cjs leaves for one red check. */
function redRun(id, text, receipt = {}) {
	const directory = fs.mkdtempSync(path.join(parent, 'journal-'));
	const folder = path.join(directory, 'run', 'failures', id);
	fs.mkdirSync(folder, { recursive: true });
	fs.writeFileSync(
		path.join(directory, 'run', 'timings.ndjson'),
		`${JSON.stringify({ type: 'result', check_id: id, status: 'FAIL' })}\n${JSON.stringify({ type: 'complete' })}\n`
	);
	fs.writeFileSync(path.join(folder, 'stdout.txt'), text);
	fs.writeFileSync(path.join(folder, 'stderr.txt'), '');
	fs.writeFileSync(
		path.join(folder, 'receipt.json'),
		JSON.stringify({ check_id: id, exit_code: 1, signal: null, error_code: null, ...receipt })
	);
	return directory;
}

assert.deepEqual(outputsOf(redRun('x', 'a', { signal: 'SIGKILL' }), HERE).get('x').cut, true);
assert.deepEqual(outputsOf(redRun('x', 'a', { error_code: 'ENOBUFS' }), HERE).get('x').cut, true);
assert.deepEqual(outputsOf(path.join(parent, 'absent'), HERE).size, 0);

/**
 * Judges a real and quick check, the rule of the quiet grep, red on both sides. The
 * tracked files are said to have moved, so the re-run is no proof of anything.
 */
function verdict(here, base) {
	const id = 'quiet-grep-pipes';
	const onBase = outputsOf(redRun(id, base), BASE).get(id).lines;
	const log = console.log;
	const shown = [];
	console.log = (line) => shown.push(line);
	try {
		const judged = judgeRed(
			'js',
			{},
			{ status: 1, journal: redRun(id, here) },
			{ js: () => ({ [id]: onBase }), changedFiles: () => ['a file'] }
		);
		return { excused: Boolean(judged.preExisting), shown: shown.join('\n') };
	} finally {
		console.log = log;
	}
}
const literal = (root, ...counts) =>
	lines(
		'repo-path literals: new counts:',
		...counts,
		`at x (${root}/${repoPaths.expand('{tools}')}/a.cjs:3:1)`
	);
const known = verdict(
	literal(repoPaths.REPO_ROOT, 'a: slash 0 -> 1'),
	literal(BASE, 'a: slash 0 -> 1')
);
assert.equal(known.excused, true, known.shown);
const added = verdict(
	literal(repoPaths.REPO_ROOT, 'a: slash 0 -> 1', 'b: slash 0 -> 1'),
	literal(BASE, 'a: slash 0 -> 1', 'c: slash 0 -> 1')
);
assert.equal(added.excused, false, 'a count the base does not have blocks');
assert.match(added.shown, /here: b: slash 0 -> 1\n.*base: c: slash 0 -> 1/);

console.log('[OK] A red check is excused only when it says what it says on the base.');
