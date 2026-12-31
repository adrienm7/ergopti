// tools/test/coverage/worker.cjs

/**
 * ==============================================================================
 * MODULE: Coverage Worker
 * DESCRIPTION:
 * One place where checks are measured one after another: runs a check with the
 * recorders on, reads what it executed, and gives it back as plain data.
 * ==============================================================================
 */

'use strict';

const { spawn } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const { parentPort, workerData } = require('node:worker_threads');
const { spawnPlan } = require('../lib/js-suite-spawn.cjs');
const { PythonRecorder } = require('./python-recorder.cjs');
const { ScriptReader } = require('./script-reports.cjs');

const HOOK = path.join(__dirname, 'hook.cjs');
const { root, folder, python, scripts, pythonSources, running } = workerData;
const TAIL_BYTES = 4000;
const ATTEMPTS = [
	{ python: true, node: true, unseen: null },
	{ python: false, node: true, unseen: 'Python' },
	{ python: true, node: false, unseen: 'JavaScript' },
	{ python: false, node: false, unseen: 'anything' }
];

const reader = new ScriptReader(root, scripts);
const recorder = new PythonRecorder(python, path.join(folder, 'python'), pythonSources);

/** Runs a check to its end, or to the time it may take. */
function run(check, environment) {
	return new Promise((resolve, reject) => {
		const plan = spawnPlan(check, process.execPath);
		const child = spawn(plan.command, plan.args, {
			cwd: root,
			env: { ...process.env, ...environment },
			shell: plan.shell,
			detached: true,
			stdio: ['ignore', 'pipe', 'pipe']
		});
		Atomics.store(running, 0, child.pid ?? 0);
		let tail = '';
		for (const stream of [child.stdout, child.stderr])
			stream.on('data', (part) => (tail = (tail + part).slice(-TAIL_BYTES)));
		let timedOut = false;
		const timer = setTimeout(() => {
			timedOut = true;
			process.kill(-child.pid, 'SIGKILL');
		}, check.limitMs);
		child.on('error', reject);
		child.on('close', (status) => {
			clearTimeout(timer);
			Atomics.store(running, 0, 0);
			resolve({ passed: status === 0 && !timedOut, timedOut, tail });
		});
	});
}

/** Runs a check once with some of the recorders, and reads what it executed. */
async function attempt(check, { python: withPython, node: withNode }) {
	const reports = path.join(folder, 'reports');
	const lines = path.join(folder, 'python-lines');
	for (const old of [reports, lines]) fs.rmSync(old, { recursive: true, force: true });
	// Made here, with the rights a check that changes its umask would not give.
	fs.mkdirSync(path.join(reports, 'texts'), { recursive: true });
	const started = Date.now();
	const result = await run(check, {
		...(withPython && recorder.begin(lines)),
		...(withNode && {
			NODE_V8_COVERAGE: reports,
			NODE_OPTIONS: `${process.env.NODE_OPTIONS || ''} --require ${JSON.stringify(HOOK)}`.trim()
		}),
		PYTHONDONTWRITEBYTECODE: '1'
	});
	const seconds = (Date.now() - started) / 1000;
	// Without that browser the check stops there: what it did before still counts.
	const absent = path.join(reports, 'absent-browser');
	const browser = !result.passed && !result.timedOut && fs.existsSync(absent);
	const { ran, cut } = reader.read(reports);
	recorder.read(lines, ran);
	return {
		...result,
		passed: result.passed || browser,
		seconds,
		cut,
		ran,
		unseen: browser ? fs.readFileSync(absent, 'utf8') : null
	};
}

/** Adds what one run executed to what those before it did. */
function join(ran, more) {
	for (const [file, units] of more) {
		if (!ran.has(file)) ran.set(file, units);
		else
			for (const [kind, found] of Object.entries(units))
				for (const index of found) ran.get(file)[kind].add(index);
	}
}

/**
 * Measures one check. One that forbids what a recorder does (opening a file, an
 * unknown variable) is red with it: it is run again with one recorder less until
 * it is green. What the red runs executed was executed, so it counts as well, and
 * the recorder the check refuses is said.
 */
async function measure(check) {
	let result;
	const ran = new Map();
	// Recording can make a long computation ten times longer: it is then only judged.
	let tooSlow = false;
	for (const recorders of ATTEMPTS) {
		if (tooSlow && (recorders.python || recorders.node)) continue;
		result = await attempt(check, recorders);
		join(ran, result.ran);
		result.unseen = [recorders.unseen, result.unseen].filter(Boolean).join(', ') || null;
		if (result.passed) break;
		tooSlow ||= result.timedOut;
	}
	const plain = [...ran].map(([file, units]) => [
		file,
		Object.fromEntries(Object.entries(units).map(([kind, found]) => [kind, [...found]]))
	]);
	return { ...result, ran: Object.fromEntries(plain) };
}

parentPort.on('message', (check) => {
	measure(check).then(
		(result) => parentPort.postMessage({ result }),
		(error) => parentPort.postMessage({ error: error.stack })
	);
});
parentPort.postMessage({ ready: true });
