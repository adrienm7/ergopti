// tools/test/fixtures/windows-cohort-runtime.cjs

/**
 * ==============================================================================
 * MODULE: Key Combination Probe Runtime
 * DESCRIPTION:
 * A checkout where run-windows-key-combination-cohorts.cjs runs whole on any POSIX
 * host: a program answers as AutoHotkey would, and a preload says Windows, holds
 * the clock and makes a kill, a close or a print fail on request.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { isolatedGitEnv } = require('../lib/isolated-git-env.cjs');
const { digest, plantPac, plantScript, scratch, writeIn } = require('./windows-cohort-probe.cjs');

const RUNNERS = ['tests/all.ahk', 'tests/loose.ahk'];
const COHORTS = [
	{
		id: 'ordered',
		runner: RUNNERS[0],
		filter: 'pair',
		dry_selection: true,
		planned: 2,
		expected_names: ['alpha', 'beta']
	},
	{
		id: 'loose',
		runner: RUNNERS[1],
		filter: null,
		dry_selection: false,
		planned: 1,
		expected_names: ['gamma']
	}
];

/** The program run as AutoHotkey: it answers its cohort, then does what the case asks. */
const AHK = `#!${process.execPath}
const fs = require('node:fs');
const path = require('node:path');
const { cohorts, log, clock, act } = JSON.parse(process.env.PROBE);
const args = process.argv.slice(2);
const dry = args.includes('--dry-run');
const cohort = cohorts.find(({ runner }) => args[1].endsWith(runner));
const call = fs.readFileSync(log, 'utf8').split('\\n').length;
fs.appendFileSync(log, JSON.stringify({ args, cwd: process.cwd() }) + '\\n');
const total = cohort.expected_names.length;
const rows = cohort.expected_names.map((name, at) =>
	[\`RUNNING \${at + 1}/\${total} - \${name}\`, \`ok \${at + 1} - \${name}\`, \`# duration_ms \${at + 1} 1.5\`].join('\\n'));
const text = ['# [boot] planted', \`1..\${total}\`, ...(dry ? ['# dry-run - skipping execution.'] : [...rows, \`# \${total} passed, 0 failed.\`]), ''].join('\\n');
const tap = process.env.ERGOPTI_AHK_RESULTS_FILE;
const asked = act[call] ?? {};
if (asked.write) for (const [file, bytes] of Object.entries(asked.write)) fs.writeFileSync(path.resolve(path.dirname(tap), file), bytes);
if (asked.clock) fs.writeFileSync(clock, asked.clock);
for (const [file, bytes] of Object.entries(asked.checkout ?? {})) fs.writeFileSync(file, bytes);
if (asked.git) require('node:child_process').execFileSync('git', asked.git, { stdio: 'ignore' });
if (asked.sleep) Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, asked.sleep);
if (!asked.silent) fs.writeFileSync(tap, '\\uFEFF' + text);
process.stdout.write(text);
process.exitCode = asked.exit ?? 0;
`;

/** What the preload changes in the process of the script. */
const PRELOAD = `const child = require('node:child_process');
const fs = require('node:fs');
const { platform, scale, clock, kill, close, print, timers, spawned } = JSON.parse(process.env.PROBE);
Object.defineProperty(process, 'platform', { value: platform });
const start = Date.now();
Date.now = () => start + Number(fs.readFileSync(clock, 'utf8'));
const spawn = child.spawn;
child.spawn = (file, args, options) => {
	const { shell, windowsHide, stdio } = options;
	fs.appendFileSync(spawned, JSON.stringify({ shell, windowsHide, input: stdio[0] }) + '\\n');
	return spawn(file, args, options);
};
const later = global.setTimeout;
global.setTimeout = (action, ms) => {
	fs.appendFileSync(timers, ms + '\\n');
	return later(action, ms * scale);
};
if (kill) child.ChildProcess.prototype.kill = function (signal) {
	if (kill === 'throw') throw new Error('kill refused ' + signal);
	return false;
};
if (close) {
	const { openSync, closeSync } = fs;
	const outputs = new Set();
	fs.openSync = (file, flag, ...more) => {
		const fd = openSync(file, flag, ...more);
		if (flag === 'wx' && /\\.std(?:out|err)\\.txt$/.test(file)) outputs.add(fd);
		return fd;
	};
	fs.closeSync = (fd) => {
		closeSync(fd);
		if (outputs.delete(fd)) throw new Error('close refused');
	};
}
if (print) console.log = () => { throw new Error('print refused'); };
`;

/** The environment of a hosted run that published its PAC helper. */
const hosted = (sha, temp) => ({
	RUNNER_TEMP: temp,
	GITHUB_ACTIONS: 'true',
	GITHUB_RUN_ID: '42',
	GITHUB_RUN_ATTEMPT: '1',
	GITHUB_REPOSITORY: 'o/r',
	GITHUB_WORKFLOW: 'Windows',
	GITHUB_REF: 'refs/heads/x',
	GITHUB_SHA: sha,
	ERGOPTI_WINDOWS_NATIVE_PAC_BUILD_OUTCOME: 'success'
});

/** Plants the checkout, runs the script once in it and gives all it left. */
function runProbe(options = {}) {
	const directory = scratch('windows91-probe-');
	try {
		return runIn(directory, options);
	} finally {
		fs.rmSync(directory, { recursive: true, force: true });
	}
}

function runIn(directory, { act = {}, env = {}, args, inputs = {}, before, ...more }) {
	const checkout = path.join(directory, 'checkout');
	const temp = path.join(directory, 'temp');
	fs.mkdirSync(temp);
	const pac = plantPac(checkout);
	const pins = { ...pac.sourcePins };
	for (const runner of RUNNERS)
		pins[runner] = digest(fs.readFileSync(writeIn(checkout, runner, `; ${runner}\n`)));
	const frame = { source_sha256: pins, cohorts: COHORTS, expected_children: 3, planned_total: 3 };
	const script = plantScript(checkout, { ...frame, ...inputs });
	const git = (...given) => {
		const identity = ['-c', 'user.name=t', '-c', 'user.email=t@t.invalid'];
		const run = spawnSync('git', [...identity, '-c', 'commit.gpgsign=false', ...given], {
			cwd: checkout,
			encoding: 'utf8',
			env: isolatedGitEnv()
		});
		assert.equal(run.status, 0, run.stderr);
		return run.stdout.trim();
	};
	git('init', '-q');
	git('commit', '-q', '--allow-empty', '-m', 'planted');
	const sha = git('rev-parse', 'HEAD');
	const at = (name) => path.join(directory, name);
	for (const [name, text] of [
		['log', ''],
		['timers', ''],
		['spawned', ''],
		['clock', '0'],
		['preload.cjs', PRELOAD],
		['ahk', AHK]
	])
		fs.writeFileSync(at(name), text);
	fs.chmodSync(at('ahk'), 0o755);
	const output = path.join(temp, 'windows-key-combination-two');
	before?.({ output, checkout, at });
	const probe = { platform: 'win32', scale: 1, cohorts: COHORTS, act, ...more };
	for (const name of ['log', 'clock', 'timers', 'spawned']) probe[name] = at(name);
	const done = spawnSync(
		process.execPath,
		['--require', at('preload.cjs'), script, ...(args ?? [at('ahk'), '2.0.19'])],
		{
			encoding: 'utf8',
			cwd: directory,
			env: { ...isolatedGitEnv(), ...hosted(sha, temp), PROBE: JSON.stringify(probe), ...env }
		}
	);
	const lines = (name) => fs.readFileSync(at(name), 'utf8').split('\n').filter(Boolean);
	const files = fs.existsSync(output)
		? Object.fromEntries(
				fs
					.readdirSync(output)
					.map((name) => [name, fs.readFileSync(path.join(output, name), 'utf8')])
			)
		: null;
	return {
		...done,
		...{ sha, checkout, output, files, pac, pins, ahk: at('ahk') },
		ahkSha: digest(Buffer.from(AHK)),
		calls: lines('log').map((line) => JSON.parse(line)),
		timers: lines('timers').map(Number),
		spawned: lines('spawned').map((line) => JSON.parse(line)),
		result: done.stdout ? JSON.parse(done.stdout) : null
	};
}

module.exports = { COHORTS, canRunProbe: os.platform() !== 'win32', runProbe };
