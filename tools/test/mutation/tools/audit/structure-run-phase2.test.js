// tools/test/mutation/tools/audit/structure-run-phase2.test.js

/**
 * ==============================================================================
 * MODULE: Structure Step Runner, The Command
 * DESCRIPTION:
 * Runs run-phase2.cjs ({tools}/audit/structure) with scripted commands: their order
 * for one step, what is staged and committed, the receipt, and each red answer that
 * must stop the run before a commit.
 *
 * ROOT CAUSE ENCODED:
 * One command moves files and commits step after step without a person. Its test
 * read the order of the source; no run of a step was observed, so a red command
 * whose status is lost would have been committed.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import {
	REPO,
	exitCode,
	fakeConsole,
	fakeFs,
	fakeProcess,
	load,
	tool
} from '../lib/load-source.js';

const SCRIPT = tool('audit', 'structure', 'run-phase2.cjs');
const GO = { ERGOPTI_STRUCTURE_PHASE: '2' };
const RECEIPT = '/work/receipt.json';
const STEPS = ['S01\tcommon\t2 move(s)', 'S02\tcore/net\t1 move(s)', 'S03\tmenu\t1 move(s)'];
const KEYS = ['common', 'core/net', 'menu'];

const status = (code, stdout = '') => ({ status: code, stdout, stderr: '' });

/** The short name of a command: what it does, not how it is spelled. */
function nameOf(program, args) {
	if (program === 'npm') return args.at(-1);
	const has = (word) => args.some((arg) => String(arg).includes(word));
	if (has('apply-step')) return has('--list') ? 'list' : 'apply';
	if (has('repin')) return has('--derive-out') ? 'derive' : 'repin';
	if (has('--fix-banners')) return 'banners';
	if (has('format.cjs')) return has('--write') ? 'format' : 'format check';
	if (has('folder-bounds')) return 'bounds';
	if (has('tree-parity')) return 'parity';
	if (has('literal-inventory')) return 'literals';
	if (has('--fail-on-violations')) return 'lint';
	return program === 'git' ? `git ${args[0]}` : program;
}

/** The answer of a scripted command: its list is used up, then the last one stays. */
function next(answers, name, fallback) {
	const own = answers[name];
	if (!Array.isArray(own)) return own ?? fallback;
	return own.length > 1 ? own.shift() : own[0];
}

/**
 * Runs the command. `spawned` and `git` give the answers by short name: an output,
 * or a result. The re-pin finds one file on its first round and none after it.
 */
function run(args, { spawned = {}, git = {}, files = {}, env = GO } = {}) {
	const calls = [];
	const console = fakeConsole();
	const fs = { ...fakeFs(files), rmSync: (file) => fs.files.delete(file) };
	const answers = {
		list: STEPS.join('\n'),
		apply: 'S0x moved 2 file(s)\nstaged',
		repin: ['[repin] 1 file(s) re-pinned.', '[repin] 0 file(s) re-pinned.'],
		...spawned
	};
	const spawnSync = (program, argv, options) => {
		const name = nameOf(program, argv);
		calls.push({ name, args: argv, options });
		const answer = next(answers, name, '');
		if (typeof answer === 'function') return status(0, answer(argv, fs));
		return typeof answer === 'string' ? status(0, answer) : answer;
	};
	const execFileSync = (program, argv) => {
		const name = nameOf(program, argv);
		if (name === 'git add' || name === 'git commit') calls.push({ name, args: argv });
		if (argv[1] === '--git-path') return `.git/${argv[2]}\n`;
		return next(git, name, name === 'git rev-parse' ? 'abc123\n' : '');
	};
	const code = exitCode(() =>
		load(SCRIPT, {
			main: true,
			console,
			process: fakeProcess({ argv: ['node', SCRIPT, ...args], env }),
			fakes: { fs, child_process: { spawnSync, execFileSync } }
		})
	);
	const receipts = fs.files.has(RECEIPT) ? JSON.parse(fs.files.get(RECEIPT)) : null;
	return {
		code,
		calls,
		names: calls.map((c) => c.name),
		out: console.out,
		err: console.err,
		receipts
	};
}
/** Runs one step; its error is the text the command printed. */
const step = (answers = {}, args = []) =>
	run(['--from', 'common', '--to', 'common', '--receipt', RECEIPT, ...args], answers);

/** The value the re-pin receives after one of its options. */
function optionOf(calls, option) {
	const { args } = calls.find((call) => call.name === 'repin');
	return args[args.indexOf(option) + 1];
}

const FOLLOW_UPS = [
	...['list', 'list', 'gen', 'codegen', 'derive', 'apply', 'banners', 'format'],
	...['repin', 'gen', 'codegen', 'repin', 'bounds', 'parity', 'literals', 'format check', 'lint']
];

test('a step runs its follow-ups in order, then its gates, then one commit', () => {
	const { code, calls, names, out, receipts } = step({}, ['--gate', 'npm test']);
	assert.equal(code, -1);
	assert.deepEqual(names, [...FOLLOW_UPS, 'npm test', 'git commit']);
	const by = (name) => calls.find((call) => call.name === name);
	assert.equal(by('apply').options.env.ERGOPTI_STRUCTURE_PHASE, '2');
	assert.equal(by('npm test').options.shell, true);
	const moves = by('apply').args.at(-1).split('=')[1];
	assert.equal(optionOf(calls, '--moves'), moves, 'the re-pin reads the moves of the step');
	assert.equal(optionOf(calls, '--derived-before'), by('derive').args.at(-1));
	assert.equal(
		by('git commit').args.at(-1),
		'refactor(structure): move common into its feature folder\n\nS0x moved 2 file(s)'
	);
	assert.deepEqual(out, [
		'[phase2] common …',
		'[phase2] common: abc123 — S0x moved 2 file(s)',
		'[phase2] 1 step(s) done.'
	]);
	const [receipt] = receipts;
	assert.deepEqual([receipt.key, receipt.commit, receipt.boundsRaised], ['common', 'abc123', []]);
	assert.deepEqual(
		receipt.gates.map((gate) => [gate.label, gate.status]),
		[
			['format check', 0],
			['convention lint', 0],
			['npm test', 0]
		]
	);
});

test('the changed files are staged, and the commit names each raised bound and new pin', () => {
	const record = { file: 'frame.json', from: 'a', to: 'b', oldPath: 'x', newPath: 'y' };
	const requalify = optionOf(step().calls, '--requalify-out');
	const rounds = ['[repin] 1 file(s)', '[repin] 0 file(s)'];
	const { calls, receipts } = step({
		spawned: {
			bounds: '[RISE] linux/core: 3 to 4\nother',
			repin: (_args, fs) => {
				if (rounds.length === 2) assert.ok(!fs.existsSync(requalify), 'an earlier step wrote it');
				fs.writeFileSync(requalify, JSON.stringify([record]));
				return rounds.shift();
			}
		},
		git: { 'git diff': ['a.lua\0b.lua\0', 'baseline.json\0'] },
		files: { [requalify]: '[]' }
	});
	const added = calls.filter((call) => call.name === 'git add').map((call) => call.args.slice(2));
	assert.deepEqual(added, [['a.lua', 'b.lua'], ['baseline.json']]);
	assert.deepEqual(receipts[0].requalified, [record]);
	const [, , raised, pins] = calls.at(-1).args.at(-1).split('\n\n');
	assert.match(raised, /^Bounds raised by this step [^]*:\n- linux\/core: 3 to 4$/);
	assert.match(pins, /^Requalification [^]*:\n- frame\.json: a -> b \(x -> y\)$/);
});

test('without a commit the step stays applied and staged', () => {
	const { names, out, receipts } = step({}, ['--no-commit']);
	assert.ok(!names.includes('git commit'));
	assert.equal(out[1], '[phase2] common: applied — S0x moved 2 file(s)');
	assert.equal(receipts[0].commit, undefined);
});

test('each red command stops the run before the commit, and the receipt keeps the reason', () => {
	const red = status(1, 'why\n');
	const cases = {
		derive: /^common: derived pins:\nwhy/,
		apply: /^common: apply failed:\nwhy/,
		banners: /^common: banners failed:/,
		format: /^common: format failed:/,
		repin: /^common: repin failed:/,
		bounds: /^common: folder bounds failed:/,
		parity: /^common: tree parity failed:/,
		literals: /^common: shared literals failed:/,
		'format check': /^common: 1 gate\(s\) red: format check$/,
		lint: /^common: 1 gate\(s\) red: convention lint$/
	};
	for (const [name, reason] of Object.entries(cases)) {
		const { code, names, err, receipts } = step({ spawned: { [name]: red } });
		assert.equal(code, 1, name);
		assert.ok(!names.includes('git commit'), name);
		assert.match(receipts[0].error, reason);
		assert.equal(err[0], `[phase2] stopped at common:\n${receipts[0].error}`);
	}
	const killed = step({ spawned: { 'npm test': { status: null } } }, ['--gate', 'npm test']);
	assert.equal(killed.receipts[0].error, 'common: 1 gate(s) red: npm test', 'killed is not green');
	assert.equal(killed.receipts[0].gates.at(-1).status, -1);
});

test('a generator the step broke, or an old path it still writes, stops the step', () => {
	const failed = status(1, 'FAILED host.cjs\n');
	const host = step({ spawned: { gen: failed } });
	assert.equal(host.code, -1, 'the host failed it before the step too');
	assert.deepEqual(host.receipts[0].baseGenerators, ['host.cjs']);
	const broken = step({ spawned: { gen: ['', status(1, 'FAILED a.cjs\n')] } });
	assert.match(broken.receipts[0].error, /^common: the step broke generator\(s\) a\.cjs/);
	const lost = step({ git: { 'git ls-files': 'old/x.lua\0' } });
	assert.match(lost.receipts[0].error, /^common: the step left 1 new untracked file.*old\/x\.lua/);
	const aborted = status(1, 'Pipeline aborted after failed step: linux\n');
	const known = step({ spawned: { codegen: aborted } });
	assert.deepEqual([known.code, known.receipts[0].baseCodegenAborted], [-1, 'linux']);
	const drift = step({
		spawned: { codegen: ['', status(1), ''] },
		git: { 'git diff': ['a.lua\0', 'b.lua\0'] }
	});
	assert.match(drift.receipts[0].error, /^common: codegen does not settle/);
});

test('a generator that changes the tree before the step stops it there', () => {
	for (const [answers, name] of [
		[['', ' M a.lua\n'], 'gen'],
		[['', '', ' M a.lua\n'], 'codegen']
	]) {
		const { code, names, receipts } = step({ git: { 'git status': answers } });
		assert.equal(code, 1);
		assert.equal(receipts[0].error, `common: npm run ${name} changes the tree before the step`);
		assert.ok(!names.includes('apply'));
	}
});

test('pins that keep changing stop the step', () => {
	const { receipts, names } = step({ spawned: { repin: '[repin] 1 file(s) re-pinned.' } });
	assert.equal(receipts[0].error, 'common: pins and generators do not settle');
	assert.equal(names.filter((name) => name === 'repin').length, 4);
});

test('the range is honored, and a step with nothing left to move is skipped', () => {
	const all = run(['--no-commit', '--receipt', RECEIPT]);
	assert.deepEqual(
		all.receipts.map((receipt) => receipt.key),
		KEYS
	);
	const without = STEPS.filter((line) => !line.includes('core/net')).join('\n');
	const lists = [STEPS.join('\n'), without];
	const { receipts, out } = run(['--from', 'core/net', '--receipt', RECEIPT], {
		spawned: { list: lists, repin: '[repin] 0 file(s) re-pinned.' }
	});
	assert.deepEqual(receipts[0], { key: 'core/net', skipped: 'no moves left' });
	assert.deepEqual([receipts.length, receipts[1].key], [2, 'menu']);
	assert.equal(out.at(-1), '[phase2] 2 step(s) done.');
});

test('nothing starts without the go, on a changed tree or for an unknown step', () => {
	const refused = (args, options, message) => assert.throws(() => run(args, options), { message });
	assert.throws(() => run([], { env: {} }), /needs ERGOPTI_STRUCTURE_PHASE=2/);
	refused([], { git: { 'git status': ' M a\n' } }, /^refusing: the tree has local changes/);
	for (const flag of ['--from', '--to'])
		refused([flag, 'none'], {}, 'unknown step: none; run apply-step.cjs --list');
	refused([], { spawned: { list: status(1, 'broken') } }, 'apply-step --list failed:\nbroken');
});

test('a stopped run without a receipt file still names the step', () => {
	const { code, err, receipts } = run([], { spawned: { apply: status(1, 'why') } });
	assert.deepEqual([code, receipts], [1, null]);
	assert.match(err[0], /^\[phase2\] stopped at common:/);
});
