// tools/test/mutation/tools/ci/key-combination-cohorts-run.test.js

/**
 * ==============================================================================
 * MODULE: Key Combination Cohorts Run Tests
 * DESCRIPTION:
 * Runs the whole of run-windows-key-combination-cohorts.cjs on an invented checkout,
 * with a stand-in for AutoHotkey that writes what the real one writes. The receivers
 * have their own checks in test-windows-key-combination-cohorts.cjs; what is held
 * here is that main asks each of them, and that its evidence says what happened.
 *
 * ROOT CAUSE ENCODED:
 * No check had ever run main. Its receipt decides whether two native runs count as
 * a proof, so a refusal it forgets would let an unproven build pass for a proven one.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import { EventEmitter } from 'node:events';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';

import { REPO, fakeConsole, fakeProcess, load, tool } from '../lib/load-source.js';

const SCRIPT = tool('ci', 'windows', 'run-windows-key-combination-cohorts.cjs');
const TEXT = fs.readFileSync(path.join(REPO, SCRIPT), 'utf8');
/** A path the script names, read from it: this test follows the script when a folder moves. */
const named = (name) => new RegExp(`const ${name} = '([^']+)'`).exec(TEXT)[1];
const VENDOR = named('vendor');
const BUILD = named('build');
const SOURCES = [.../const sourceFiles = \[([^\]]+)\]/.exec(TEXT)[1].matchAll(/'([^']+)'/g)].map(
	(found) => found[1]
);
const EXECUTABLE = `${VENDOR}.exe`;

const HEAD = 'a'.repeat(40);
const ARCHIVE = 'd'.repeat(64);
const COHORTS = [
	{
		id: 'chosen',
		planned: 1,
		expected_names: ['a pair'],
		runner: 'suite.ahk',
		filter: 'pair',
		dry_selection: true
	},
	{
		id: 'whole',
		planned: 1,
		expected_names: ['b pair'],
		runner: 'suite.ahk',
		filter: null,
		dry_selection: false
	}
];
const ENVIRONMENT = {
	GITHUB_ACTIONS: 'true',
	GITHUB_RUN_ID: '12',
	GITHUB_RUN_ATTEMPT: '1',
	GITHUB_REPOSITORY: 'owner/name',
	GITHUB_WORKFLOW: 'workflow',
	GITHUB_REF: 'refs/heads/branch',
	GITHUB_SHA: HEAD,
	ERGOPTI_WINDOWS_NATIVE_PAC_BUILD_OUTCOME: 'success'
};

const sha = (bytes) => crypto.createHash('sha256').update(bytes).digest('hex');

/** What AutoHotkey answers to each run: its plan alone, or its one case. */
const ANSWERS = {
	'chosen-selection': '1..1\n# dry-run - skipping execution.\n',
	'chosen-actual':
		'1..1\nRUNNING 1/1 - a pair\nok 1 - a pair\n# duration_ms 1 2.5\n# 1 passed, 0 failed.\n',
	'whole-actual':
		'1..1\nRUNNING 1/1 - b pair\nok 1 - b pair\n# duration_ms 1 3\n# 1 passed, 0 failed.\n'
};

/** A checkout with a published PAC helper whose receipts agree, and a folder for the evidence. */
function checkout(t) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'cohorts-'));
	t.after(() => fs.rmSync(root, { recursive: true, force: true }));
	const write = (rel, value) => {
		const text = typeof value === 'string' ? value : JSON.stringify(value);
		fs.mkdirSync(path.dirname(path.join(root, rel)), { recursive: true });
		fs.writeFileSync(path.join(root, rel), text);
		return sha(text);
	};
	const pins = Object.fromEntries(SOURCES.map((rel) => [rel, write(rel, rel)]));
	pins[SOURCES[0]] = write(SOURCES[0], {
		network_runtime: { portable: { flatpak_sources: { duktape: { sha256: ARCHIVE } } } }
	});
	const shared = {
		schema_version: 1,
		source_fingerprint: 'f'.repeat(64),
		duktape_archive_sha256: ARCHIVE
	};
	const artifact = {
		...shared,
		exe_sha256: write(EXECUTABLE, 'program'),
		license_sha256: write(`${VENDOR}.LICENSE.txt`, 'license')
	};
	write(`${VENDOR}.json`, artifact);
	write(`${BUILD}artifact_receipt.json`, artifact);
	write(`${BUILD}prepared/source_receipt.json`, { ...shared, inputs: SOURCES });
	write('ahk.exe', 'autohotkey');
	fs.mkdirSync(path.join(root, 'temp'));
	return { root, write, pins, evidence: path.join(root, 'temp', 'windows-key-combination-two') };
}

/**
 * Stands in for the start of AutoHotkey.
 * @param {(run: object) => void} [act] Replaces what a run does; it may call `end`.
 * @returns {{spawn: Function, modes: string[], commands: string[][]}}
 */
function autoHotkey(act = ({ end }) => end()) {
	const modes = [];
	const commands = [];
	const spawn = (program, args, { env, stdio }) => {
		const tap = env.ERGOPTI_AHK_RESULTS_FILE;
		const mode = path.basename(tap, '.tap.txt');
		modes.push(mode);
		commands.push([path.basename(program), args[0], path.basename(args[1]), ...args.slice(2)]);
		const child = Object.assign(new EventEmitter(), { pid: 7, kill: () => true });
		const end = ({ text = ANSWERS[mode], said = '', code = 0, signal = null } = {}) => {
			const whole = `# [boot] stand-in\n${text}`;
			fs.writeFileSync(tap, `\uFEFF${whole}`);
			fs.writeSync(stdio[1], whole);
			fs.writeSync(stdio[2], said);
			child.emit('close', code, signal);
		};
		setImmediate(() => {
			child.emit('spawn');
			act({ mode, child, end, tap });
		});
		return child;
	};
	return { spawn, modes, commands };
}

/** Runs main and reads its evidence. */
async function run(place, { ahk = autoHotkey(), env = {}, heads = [], ...more } = {}) {
	const console = fakeConsole();
	const { args = [path.join(place.root, 'ahk.exe'), '2.0.0'], platform = 'win32' } = more;
	const answers = [...heads];
	const code = await new Promise((resolve) => {
		load(SCRIPT, {
			console,
			process: fakeProcess({
				argv: ['node', SCRIPT, ...args],
				env: { RUNNER_TEMP: path.join(place.root, 'temp'), ...ENVIRONMENT, ...env },
				platform,
				exit: resolve
			}),
			globals: { __dirname: path.join(place.root, path.dirname(SCRIPT)), ...more.globals },
			fakes: {
				fs: more.fs ?? fs,
				child_process: {
					spawn: ahk.spawn,
					execFileSync: () => `${answers.shift() ?? HEAD}\n`
				},
				'./windows-key-combination-cohort-inputs.json': {
					source_sha256: place.pins,
					cohorts: COHORTS,
					expected_children: 3,
					planned_total: 2,
					...more.inputs
				}
			}
		});
	});
	const file = path.join(place.evidence, 'RESULT.json');
	return {
		code,
		receipt: JSON.parse(console.out.at(-1)),
		kept: fs.existsSync(file) ? JSON.parse(fs.readFileSync(file, 'utf8')) : null,
		err: console.err
	};
}

/** Asserts that a run is refused, for this reason, and that its evidence says so. */
async function refused(place, options, reason) {
	const { code, receipt, kept, err } = await run(place, options);
	const said = [...receipt.errors, ...receipt.cleanup_errors].join('\n');
	assert.match(said, reason);
	assert.deepEqual([code, receipt.status], [1, 'FAIL'], String(reason));
	if (kept) assert.deepEqual(kept, receipt, 'the file holds what was printed');
	return { receipt, kept, err };
}

test('two cohorts that ran whole are a proof, with every run accounted for', async (t) => {
	const place = checkout(t);
	const ahk = autoHotkey();
	const { code, receipt, kept, err } = await run(place, { ahk });
	assert.deepEqual([code, err, receipt.errors, receipt.cleanup_errors], [0, [], [], []]);
	assert.deepEqual(kept, receipt);
	assert.equal(receipt.status, 'PASS');
	assert.deepEqual(ahk.modes, ['chosen-selection', 'chosen-actual', 'whole-actual']);
	assert.deepEqual(ahk.commands, [
		['ahk.exe', '/ErrorStdOut', 'suite.ahk', '--only=pair', '--dry-run'],
		['ahk.exe', '/ErrorStdOut', 'suite.ahk', '--only=pair'],
		['ahk.exe', '/ErrorStdOut', 'suite.ahk']
	]);
	assert.equal(receipt.full_suite_qualified, false, 'two cohorts never stand for the suite');
	assert.equal(receipt.native_children_retired, true);
	assert.deepEqual(receipt.pac_after, receipt.pac_before);
	assert.equal(receipt.ahk.sha256, sha('autohotkey'));
	for (const { id, planned } of COHORTS) {
		const file = path.join(place.evidence, `${id}-execution-manifest.json`);
		assert.equal(JSON.parse(fs.readFileSync(file, 'utf8')).executed_count, planned);
	}
});

test('nothing starts on a host, a call or a checkout that proves nothing', async (t) => {
	const cases = [
		[{ env: { RUNNER_TEMP: 'temp' } }, /RUNNER_TEMP must be absolute/],
		[{ env: { RUNNER_TEMP: undefined } }, /RUNNER_TEMP must be absolute/],
		[{ platform: 'linux' }, /requires the genuine Windows/],
		[{ args: [] }, /Usage: node/],
		[{ args: [import.meta.filename, ' '] }, /FileVersion is unavailable/],
		[{ env: { GITHUB_ACTIONS: undefined } }, /hosted CI metadata/],
		[{ env: { GITHUB_RUN_ID: undefined } }, /run ID is missing/],
		[{ env: { GITHUB_RUN_ATTEMPT: undefined } }, /attempt is missing/],
		[{ env: { GITHUB_REF: undefined } }, /source\/workflow metadata/],
		[{ heads: ['b'.repeat(40)] }, /Checkout HEAD differs/],
		[{ inputs: { source_sha256: { 'ahk.exe': 'e' } } }, /Original source pins changed/],
		[{ env: { ERGOPTI_WINDOWS_NATIVE_PAC_BUILD_OUTCOME: 'failure' } }, /publisher did not succeed/]
	];
	for (const [options, reason] of cases) {
		const ahk = autoHotkey();
		const { receipt } = await refused(checkout(t), { ahk, ...options }, reason);
		assert.deepEqual([ahk.modes, receipt.children], [[], []], String(reason));
	}
});

test('the evidence of an earlier run is never written over', async (t) => {
	const place = checkout(t);
	fs.mkdirSync(place.evidence);
	const { kept } = await refused(place, {}, /Refusing to reuse prior cohort evidence/);
	assert.equal(kept, null);
	assert.deepEqual(fs.readdirSync(place.evidence), []);
});

test('a cohort that fails is named, and the next one still runs', async (t) => {
	const bad = (wanted, over) =>
		autoHotkey(({ mode, end }) => end(mode === wanted ? over : undefined));
	const cases = [
		[bad('chosen-selection', { code: 1 }), /chosen: native dry selection failed/],
		[bad('chosen-actual', { said: 'warning' }), /chosen-actual: stderr is not empty/],
		[bad('chosen-actual', { code: 1 }), /chosen: native process failed/]
	];
	for (const [ahk, reason] of cases) {
		const { receipt, err } = await refused(checkout(t), { ahk }, reason);
		assert.deepEqual(
			receipt.cohorts.map(({ status }) => status),
			['FAIL', 'PASS']
		);
		assert.match(receipt.errors.at(-1), /Not every genuine supplemental cohort passed/);
		assert.match(err[0], reason, 'the first reason is the one shown');
	}
});

test('a run without its output, or that never started, is no proof', async (t) => {
	const silent = autoHotkey(({ child }) => child.emit('close', 0, null));
	const missing = await refused(checkout(t), { ahk: silent }, /missing complete output receipts/);
	assert.equal(missing.receipt.children[0].tap_present, false);

	const absent = {
		...autoHotkey(),
		spawn: () => {
			const child = new EventEmitter();
			setImmediate(() => child.emit('error', new Error('no such program')));
			return child;
		}
	};
	const { receipt } = await refused(checkout(t), { ahk: absent }, /no such program/);
	assert.equal(receipt.native_children_retired, true, 'what never started is not waited for');
});

test('a run past its time is killed, and one that survives stops the rest', async (t) => {
	// A killed program answers in its own time: only the first wait is cut short for it.
	const DISPOSAL_MS = 30000;
	const soon = { globals: { setTimeout: (act) => setTimeout(act, 5) } };
	const patient = {
		globals: { setTimeout: (act, ms) => setTimeout(act, ms === DISPOSAL_MS ? ms : 5) }
	};
	const stuck = (kill) =>
		autoHotkey(({ child }) => {
			child.kill = kill(child);
		});
	const killed = await refused(
		checkout(t),
		{
			...patient,
			ahk: stuck((child) => (signal) => {
				setImmediate(() => child.emit('close', null, signal));
				return true;
			})
		},
		/missing complete output receipts/
	);
	const [first] = killed.receipt.children;
	assert.deepEqual([first.timeout, first.kill_acknowledged, first.signal], [true, true, 'SIGKILL']);

	const alive = stuck(() => () => {
		throw new Error('access denied');
	});
	const { receipt } = await refused(
		checkout(t),
		{ ...soon, ahk: alive },
		/native exit not acknowledged after timeout/
	);
	assert.deepEqual(alive.modes, ['chosen-selection'], 'no second run beside a living one');
	assert.match(receipt.cohorts[1].errors[0], /refusing overlap/);
	assert.match(receipt.children[0].kill_error, /access denied/);
	assert.equal(receipt.native_children_retired, false);
});

test('no run starts once the time is spent', async (t) => {
	/** A clock that jumps past the budget after some readings. */
	const clock = (readings) => {
		let left = readings;
		return class extends Date {
			static now() {
				return left-- > 0 ? 0 : Number.MAX_SAFE_INTEGER;
			}
		};
	};
	for (const [readings, modes, reason] of [
		[1, [], /budget exhausted before allocation/],
		[3, ['chosen-selection'], /budget exhausted after dry selection/]
	]) {
		const ahk = autoHotkey();
		await refused(checkout(t), { ahk, globals: { Date: clock(readings) } }, reason);
		assert.deepEqual(ahk.modes, modes);
	}
});

test('a checkout that changed during the runs takes the proof back', async (t) => {
	const changing = (place, rel) =>
		autoHotkey(({ mode, end }) => {
			if (mode === 'whole-actual') place.write(rel, 'changed');
			end();
		});
	const source = checkout(t);
	await refused(source, { ahk: changing(source, SOURCES[1]) }, /Final source pins changed/);
	const helper = checkout(t);
	await refused(
		helper,
		{ ahk: changing(helper, EXECUTABLE) },
		/executable differs from original artifact receipt/
	);
	await refused(checkout(t), { heads: [HEAD, 'b'.repeat(40)] }, /Final Git source identity/);
});

test('evidence that cannot be written, or a file left open, is a failure', async (t) => {
	const full = {
		...fs,
		writeFileSync: (file, ...rest) => {
			if (path.basename(file) === 'RESULT.json') throw new Error('disk full');
			return fs.writeFileSync(file, ...rest);
		}
	};
	const alone = await run(checkout(t), { fs: full });
	assert.deepEqual([alone.code, alone.kept], [1, null]);
	assert.match(alone.err[0], /disk full/);
	const both = await run(checkout(t), { fs: full, heads: ['b'.repeat(40)] });
	assert.match(both.err[0], /Checkout HEAD differs/);
	assert.match(both.err[1], /Receipt failure: Error: disk full/);

	const closed = [];
	const noStderr = {
		...fs,
		openSync: (file, flags) => {
			if (file.endsWith('.stderr.txt')) throw new Error('no space left');
			return fs.openSync(file, flags);
		},
		closeSync: (fd) => (closed.push(fd), fs.closeSync(fd))
	};
	const ahk = autoHotkey();
	const { receipt } = await refused(checkout(t), { ahk, fs: noStderr }, /no space left/);
	assert.deepEqual([ahk.modes, receipt.children[0].attempted], [[], false]);
	assert.deepEqual(receipt.cleanup_errors, [], 'only the file that opened is closed');
	assert.equal(closed.length, COHORTS.length);

	const leaking = {
		...fs,
		closeSync: (fd) => {
			fs.closeSync(fd);
			throw new Error('still open');
		}
	};
	await refused(checkout(t), { fs: leaking }, /still open/);
});
