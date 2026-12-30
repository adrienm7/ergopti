// tools/test/push_gates/helpers/recorder_double.cjs

/**
 * Loaded before record-check-scans.cjs: a repository, an inventory and checks that are
 * a scenario (PUSH_GATES_SCENARIO), so that a test reads what the recorder writes
 * without running a check. Each program started is noted in the scenario's log.
 */
'use strict';

const childProcess = require('node:child_process');
const { EventEmitter } = require('node:events');
const fs = require('node:fs');
const path = require('node:path');
const { FOLDER_VARIABLE } = require('../../../optitest/src/watch.cjs');

const scenario = JSON.parse(fs.readFileSync(process.env.PUSH_GATES_SCENARIO, 'utf8'));
const lib = (name) => path.join(__dirname, '..', '..', 'lib', name);
if (scenario.platform) Object.defineProperty(process, 'platform', { value: scenario.platform });

const Scans = require(lib('check-scans.cjs'));
Scans.RECORD = scenario.record;
Scans.readRecord = () => scenario.before;
const Guard = require(lib('read-guard.cjs'));
Guard.trackedFiles = (kinds) => {
	if (kinds.join(' ') !== '--cached --others --exclude-standard') throw new Error('other files');
	return new Set(scenario.tracked);
};
const Modules = require(lib('module-reads.cjs'));
Modules.createAddedModules = () => (file) => scenario.loads?.[file] ?? [];
Modules.addedBeside = () => new Map();
require(lib('check-sources.cjs')).checkSources = ({ id }) => [
	{ depth: 0, source: scenario.sources[id] }
];
require(lib('change-features.cjs')).loadInventory = () => ({ checks: scenario.checks });
const Git = require('../../../lib/host/git-paths.cjs');
Git.gitPaths = (root, args) => {
	if (args.join(' ') !== `diff -M --diff-filter=R --name-only -z ${scenario.since}`)
		throw new Error(`other paths: ${args.join(' ')}`);
	return scenario.moved;
};

const note = (row) => fs.appendFileSync(scenario.log, `${JSON.stringify(row)}\n`);
// The bound of a check that hangs is met at once, and no other delay is one.
const BOUND_MS = 20 * 60 * 1000;
const setTimer = setTimeout;
global.setTimeout = (action, delay) => {
	if (hanging === null) return setTimer(action, delay);
	if (delay !== BOUND_MS) throw new Error(`a check is bound to ${delay} ms`);
	return setTimer(action, 0);
};
let hanging = null;
process.kill = (pid, signal) => {
	note({ stopped: [pid, signal] });
	hanging.emit('exit', null);
};

/** What one started check does: what it reads, and how it ends. */
childProcess.spawn = (program, args, options) => {
	const child = Object.assign(new EventEmitter(), { pid: 4242 });
	child.kill = () => {
		note({ stopped: [child.pid, 'the child alone'] });
		child.emit('exit', null);
	};
	const { env, ...told } = options;
	note([program, args, told]);
	const traced = program === 'strace';
	const id = scenario.checks.find((check) => args.join(' ').endsWith(check.args.join(' '))).id;
	const {
		error,
		code = 0,
		reads = [],
		hangs = false
	} = scenario.runs[id][traced ? 'strace' : 'node'];
	if (traced)
		fs.writeFileSync(
			args[args.indexOf('-o') + 1],
			reads.map((file) => `7 openat(X, "f", O_RDONLY) = 3<${options.cwd}/${file}>`).join('\n')
		);
	else fs.writeFileSync(path.join(env[FOLDER_VARIABLE], '1.json'), JSON.stringify(reads));
	hanging = hangs ? child : null;
	if (hangs) return child;
	setImmediate(() => (error ? child.emit('error', new Error(error)) : child.emit('exit', code)));
	return child;
};
