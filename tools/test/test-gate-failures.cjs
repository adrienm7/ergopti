// tools/test/test-gate-failures.cjs

/**
 * ==============================================================================
 * MODULE: A Red Gate Is Compared Failure By Failure
 * DESCRIPTION:
 * Judges red runs of whole gates against a real base commit, whose own run is
 * given, and reads each output format a gate may have.
 *
 * ROOT CAUSE ENCODED:
 * The Android gate was compared with its base as a whole. The base was red
 * because a Java worker had died (« Out of space in CodeCache »), so a new
 * finding of the lint passed as « pre-existing » and was pushed.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { isolatedGitEnv } = require('./lib/isolated-git-env.cjs');
const { baselineContext } = require('./lib/change-baseline.cjs');
const { READERS, failuresOf, hear, judgeWhole } = require('./lib/gate-failures.cjs');
const { GATE_COMMANDS, judgeRed } = require('./verify-change.cjs');

const lines = (...said) => `${said.join('\n')}\n`;

// ==================================================
// ==================================================
// ======= 1/ What each gate says ===================
// ==================================================
// ==================================================

const LINT = lines(
	'Error: Android lint refuses:',
	'  Panel.java: Missing description [ContentDescription]',
	'  Keys.java: Call requires API level 31 [NewApi]',
	'    at lint (lint-app.cjs:119:9)'
);
const WORKER = lines(
	'FAILED typesAWord(keyboard.PanelTest)',
	'java.lang.VirtualMachineError: Out of space in CodeCache for adapters',
	'PanelTest: 9 tests in 3.1 s',
	'Error: PanelTest: 1 of 9 failed',
	'Worker 2 failed (1)'
);
const COVERAGE = lines(
	'Error: Fewer tested than before: add tests for what this change adds',
	'lines: 90.1 %, at least 92 % before',
	'Panel branches: 40 %, at least 55 % before',
	'    at judge (run-tests.cjs:230:9)'
);
const budget = (...excess) =>
	lines(
		'Error: The keyboard costs more than its budget:',
		...excess.map((line) => `  ${line}`),
		'    at judge (bench.cjs:140:9)',
		'Error: node failed'
	);

const read = (gate, text) => failuresOf(gate, text);

assert.deepEqual(read('android', LINT).names, [
	'Panel.java: Missing description [ContentDescription]',
	'Keys.java: Call requires API level 31 [NewApi]'
]);
assert.match(read('android', LINT).hidden, /suites, coverage and budgets/);
assert.deepEqual(read('android', WORKER).names, ['typesAWord(keyboard.PanelTest)']);
assert.match(read('android', WORKER).hidden, /coverage and budgets/);
assert.deepEqual(read('android', COVERAGE).names, [
	'lines: 90.1 %, at least 92 % before',
	'Panel branches: 40 %, at least 55 % before'
]);
assert.match(read('android', COVERAGE).hidden, /budgets/);
assert.deepEqual(read('android', budget('a key: 9 B, for 8 B at most')), {
	names: ['a key: 9 B, for 8 B at most'],
	hidden: null
});

const python = (...headings) =>
	lines(
		...headings.map((heading) => `${'='.repeat(70)}\n${heading}\n${'-'.repeat(70)}`),
		'Ran 12 tests in 0.1s',
		'',
		`FAILED (failures=${headings.length})`,
		'',
		'1/2 XKB Python suite(s) failed.'
	);
assert.deepEqual(read('xkb-python', python('FAIL: test_a (m.C.test_a)')), {
	names: ['FAIL: test_a (m.C.test_a)'],
	hidden: null
});
assert.match(
	read('xkb-python', python('ERROR: test_m (unittest.loader._FailedTest.test_m)')).hidden,
	/did not load/
);
assert.match(
	read('xkb-python', python('FAIL: test_a (m.C.test_a)').replace('failures=1', 'errors=2')).hidden,
	/count/
);
assert.match(
	read('xkb-python', python('FAIL: test_a (m.C.test_a)').replace('1/2 XKB', '2/2 XKB')).hidden,
	/count/,
	'a suite that died without a count is not read'
);

const scenarios = (count, ...said) =>
	lines(...said.map((line) => `  FAIL  ${line}`), '1..9', `# FAIL ${count} test(s) failed.`);
assert.deepEqual(read('linux-e2e', scenarios(2, 'a: b  expected="1"  got="2"', 'c')), {
	names: ['a: b', 'c'],
	hidden: null
});
assert.deepEqual(
	read('hs-e2e', scenarios(2, 'same', 'same')).names,
	['same', 'same (2)'],
	'one name twice is two failures'
);
assert.match(read('hs-e2e', scenarios(3, 'a')).hidden, /count/);

const tap = (footer, ...tests) =>
	lines(
		...tests.flatMap((name, index) => [
			`RUNNING ${index + 1}/${tests.length} - ${name}`,
			`not ok ${index + 1} - ${name} — expected: <1>, actual: <${index}>`
		]),
		footer
	);
assert.deepEqual(read('ahk-suite', tap('# 0 passed, 2 failed.', 'a', 'b - c')), {
	names: ['a', 'b - c'],
	hidden: null
});
assert.match(read('ahk-e2e', tap('', 'a')).hidden, /end/);

const DIFFERS = 'Formatting differs: run npm run format.';
assert.deepEqual(
	read(
		'format',
		lines(
			'[\u001b[33mwarn\u001b[39m] a.js',
			'[warn] Code style issues found in the above file. Run Prettier with --write to fix.',
			'Would reformat: b.py',
			'1 file would be reformatted',
			'[format] checked 1 Prettier and 1 Ruff file(s) of this change.',
			DIFFERS
		)
	),
	{ names: ['a.js', 'b.py'], hidden: null }
);
assert.match(
	read('format', lines('[warn] a.js', '[error] b.js: SyntaxError', DIFFERS)).hidden,
	/read/
);
assert.match(read('format', lines('[warn] a.js')).hidden, /end/);

for (const gate of Object.keys(READERS)) {
	assert.ok(Object.hasOwn(GATE_COMMANDS, gate), `${gate} is a gate`);
	assert.match(read(gate, 'Segmentation fault\n').hidden, /names no failure/);
}
assert.match(read('linux-runtime-native', 'FAILED a\n').hidden, /names no failure/);

// ==================================================
// ==================================================
// ======= 2/ Against a real base commit ============
// ==================================================
// ==================================================

/**
 * Judges a red gate whose base run said something else.
 * @param {string} gate Gate name.
 * @param {string} said What the change's run said.
 * @param {string|null} onBase What the base's run says; null when it cannot run there.
 * @returns {{blocks: boolean, runs: number, next: (text: string) => boolean, total: () => number}}
 *   The verdict and how many times the base ran for it; then the same for a later push.
 */
function against(gate, said, onBase) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'gate-failures-'));
	const git = (...args) => {
		const result = spawnSync('git', args, { cwd: root, encoding: 'utf8', env: isolatedGitEnv() });
		assert.equal(result.status, 0, result.stderr);
	};
	process.once('exit', () => fs.rmSync(root, { recursive: true, force: true }));
	git('init', '--quiet');
	const scripts = { [GATE_COMMANDS[gate].npm]: 'true' };
	fs.writeFileSync(path.join(root, 'package.json'), JSON.stringify({ scripts }));
	git('add', 'package.json');
	git('-c', 'user.name=t', '-c', 'user.email=t@t', 'commit', '--quiet', '-m', 'base');
	let runs = 0;
	const push = (text) => {
		const baseline = baselineContext({
			root,
			baseRef: 'HEAD',
			ids: {},
			driverOfGate: {},
			npmScriptOf: (name) => GATE_COMMANDS[name].npm,
			runGateIn: (folder, name) => {
				assert.notEqual(folder, root, 'the base runs in a checkout of its own');
				runs += 1;
				return onBase === null ? null : failuresOf(name, onBase);
			}
		});
		try {
			return !judgeRed(gate, {}, { status: 1, said: text }, baseline).preExisting;
		} finally {
			baseline.dispose();
		}
	};
	const blocks = push(said);
	return { blocks, runs, next: push, total: () => runs };
}

const log = console.log;
console.log = () => {};
const old = 'a key: 9 B, for 8 B at most';
const lintOverWorker = against('android', LINT, WORKER);
const sameLint = against('android', LINT, LINT);
const sameBudget = against('android', budget(old), budget(old));
const secondPush = sameBudget.next(budget(old));
const oneMore = against('android', budget(old, 'a word: 3, for 2 at most'), budget(old));
const worse = against('android', budget('a key: 12 B, for 8 B at most'), budget(old));
const newPython = against(
	'xkb-python',
	python('FAIL: test_a (m.C.test_a)', 'FAIL: test_b (m.C.test_b)'),
	python('FAIL: test_a (m.C.test_a)')
);
const noBase = against('android', budget(old), null);
const partBase = against('hs-e2e', scenarios(1, 'a'), scenarios(4, 'a'));
const partBaseOther = against('hs-e2e', scenarios(1, 'b'), scenarios(4, 'a'));
console.log = log;

assert.equal(lintOverWorker.blocks, true, 'a new lint finding is not the dead worker of the base');
assert.equal(sameLint.blocks, true, 'what a stopped run left out is not verified');
assert.equal(sameLint.runs, 0, 'the base is not run for a red it cannot excuse');
assert.equal(sameBudget.blocks, false, 'the same failure on the base does not block');
assert.equal(secondPush, false);
assert.equal(sameBudget.total(), 1, 'what the base said is kept for the next push');
assert.equal(oneMore.blocks, true, 'an old failure does not excuse a new one beside it');
assert.equal(worse.blocks, true, 'a known excess that got worse is new');
assert.equal(newPython.blocks, true);
assert.equal(noBase.blocks, true, 'a base that cannot run excuses nothing');
assert.equal(partBase.blocks, false, 'a failure the base names is known, even in a part of a run');
assert.equal(partBaseOther.blocks, true, 'a part of a run does not tell that a failure is known');
assert.deepEqual(judgeWhole('android', budget(old), () => []).blocking, [old]);

// ==================================================
// ==================================================
// ======= 3/ Hearing a gate ========================
// ==================================================
// ==================================================

const script = 'console.log("out"); console.error("err"); process.exit(3)';
const silent = process.stdout.write;
let shown = '';
let heard;
try {
	process.stdout.write = (text) => ((shown += text), true);
	heard = hear('format', (stdio) => spawnSync(process.execPath, ['-e', script], { stdio }));
} finally {
	process.stdout.write = silent;
}
assert.equal(heard.status, 3, 'the exit code of the gate is kept');
assert.equal(heard.said, 'out\nerr\n');
assert.ok(shown.endsWith('out\nerr\n'), 'what the gate said is shown');
assert.deepEqual(
	hear('linux-runtime-native', (stdio) => ({ status: 0, stdio })),
	{ status: 0, stdio: 'inherit' },
	'a gate no reader reads keeps the terminal'
);

console.log('[OK] A red gate is excused failure by failure, and never when it names none.');
