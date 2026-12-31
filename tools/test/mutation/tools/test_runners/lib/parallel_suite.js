// tools/test/mutation/tools/test_runners/lib/parallel_suite.js

/**
 * ==============================================================================
 * MODULE: A Small Windows Suite For The Parallel Runner
 * DESCRIPTION:
 * Runs ahk-parallel.cjs from its command line on any host, with a stand-in for
 * AutoHotkey that prints what run_all.ahk prints. The runner is told it is on
 * Windows; its own files stay in a folder of the test.
 * ==============================================================================
 */

import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

import repoPaths from '../../../../../lib/repo-paths.cjs';

const RUNNER = repoPaths.abs('tools.test', 'ahk-parallel.cjs');
const TESTS = repoPaths.abs('ergoptia.windows', 'tests');
const LIMIT_MS = 60000;

/** A test file that shares the session, and one that needs it alone. */
export const SHARED_FILE = 'unit/shared.ahk';
export const ALONE_FILE = 'unit/alone.ahk';

/** What the stand-in does: the plan, then each listed test in the plan's order. */
const STAND_IN = `#!${process.execPath}
const fs = require('node:fs');
const { env, argv } = process;
const suite = JSON.parse(fs.readFileSync(env.PARALLEL_SUITE, 'utf8'));
const value = (name) => argv.find((one) => one.startsWith(name))?.slice(name.length);
const say = (line) => fs.appendFileSync(env.ERGOPTI_AHK_RESULTS_FILE, line + '\\n');
const plan = value('--dump-plan=');
if (plan) {
	const rows = suite.tests.map(({ name, file }) => ['core', suite.root + '/' + file, name].join('\\t'));
	fs.writeFileSync(plan, '\\uFEFF' + rows.map((row) => row + '\\r\\n').join(''));
	process.exit(suite.planStatus ?? 0);
}
const mark = (word) => fs.appendFileSync(env.PARALLEL_SUITE + '.marks', word + '\\n');
mark('start');
process.on('exit', () => mark('end'));
const listed = fs.readFileSync(value('--list='), 'utf8').split('\\n').filter(Boolean);
fs.appendFileSync(env.PARALLEL_SUITE + '.runs', JSON.stringify({ listed, temp: env.TEMP }) + '\\n');
const chosen = suite.tests.filter(({ name }) => listed.includes(name));
say('1..' + chosen.length);
chosen.forEach((one, index) => {
	const at = index + 1;
	say('RUNNING ' + at + '/' + chosen.length + ' - ' + one.name);
	const does = one.does ?? 'pass';
	// Long enough for a process started beside this one to say so.
	if (one.lasts) Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, one.lasts);
	if (does === 'die' || (does === 'die once' && !fs.existsSync(env.PARALLEL_SUITE + '.died'))) {
		fs.writeFileSync(env.PARALLEL_SUITE + '.died', '');
		process.exit(7);
	}
	const fails = does === 'fail' || (does === 'fail beside others' && chosen.length > 1);
	say((fails ? 'not ok ' : 'ok ') + at + ' - ' + one.name + (fails ? ' — it broke' : '') + (does === 'skip' ? ' # SKIP NOT EXECUTED: x' : ''));
	say('# duration_ms ' + at + ' ' + (one.ms ?? 10) + '.000');
	if (fails) process.exitCode = 1;
});
if (suite.endStatus !== undefined) process.exitCode = suite.endStatus;
`;

/**
 * A suite of its own, removed when the test ends.
 * @param {object} t The test's context.
 * @param {{tests: object[], planStatus?: number, endStatus?: number}} suite Each test
 *   has a name, a file below windows/tests, and what it does.
 * @returns {{run: Function, ledger: Function, runs: Function, folder: string, change: Function}}
 */
export function parallelSuite(t, suite) {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-parallel-'));
	t.after(() => fs.rmSync(folder, { recursive: true, force: true }));
	const at = (name) => path.join(folder, name);
	const change = (next) =>
		fs.writeFileSync(at('suite.json'), JSON.stringify({ root: TESTS, ...next }));
	change(suite);
	fs.writeFileSync(at('ahk'), STAND_IN, { mode: 0o755 });
	// The lock's name is the machine's: each suite of these tests has its own.
	fs.writeFileSync(
		at('windows.cjs'),
		`Object.defineProperty(process, 'platform', { value: 'win32' });
const lock = require(${JSON.stringify(path.join(path.dirname(RUNNER), 'ahk-machine-lock.cjs'))});
const { acquireMachineLock } = lock;
// Which tests need the session is judged elsewhere, on the real fixtures.
require(${JSON.stringify(path.join(path.dirname(RUNNER), 'ahk-session-resources.cjs'))}).exclusiveTests = (rows) =>
	new Set(rows.filter(({ file }) => file === ${JSON.stringify(ALONE_FILE)}).map(({ name }) => name));
lock.acquireMachineLock = async (holder) => {
	require('node:fs').writeFileSync(${JSON.stringify(at('holder.json'))}, JSON.stringify(holder));
	return acquireMachineLock;
};
`
	);
	const runDir = at('run');
	return {
		folder,
		change,
		run(...args) {
			const { status, stdout, stderr } = spawnSync(
				process.execPath,
				['-r', at('windows.cjs'), RUNNER, `--run-dir=${runDir}`, ...args],
				{
					encoding: 'utf8',
					timeout: LIMIT_MS,
					env: {
						...process.env,
						// Windows names its temporary folder there, and always has it; this host may not.
						TEMP: os.tmpdir(),
						ERGOPTI_AHK_EXE: at('ahk'),
						PARALLEL_SUITE: at('suite.json')
					}
				}
			);
			return { status, stdout, stderr };
		},
		ledger: () => JSON.parse(fs.readFileSync(path.join(runDir, 'ledger.json'), 'utf8')),
		holder: () => JSON.parse(fs.readFileSync(at('holder.json'), 'utf8')),
		ends: () => fs.readFileSync(at('suite.json.marks'), 'utf8').trim().split('\n'),
		runs: () =>
			fs.existsSync(at('suite.json.runs'))
				? fs.readFileSync(at('suite.json.runs'), 'utf8').trim().split('\n').map(JSON.parse)
				: []
	};
}
