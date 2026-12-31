// tools/test/mutation/tools/diagnostics/lib/fake-guardian.cjs

/**
 * ==============================================================================
 * MODULE: Fake Darwin Guardian World
 * DESCRIPTION: Compiles the release stage receiving script with an in-memory
 * filesystem, clock, process and guardian, then waits for its single outcome.
 * ==============================================================================
 */
'use strict';

const { rel } = require('#paths');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { EventEmitter } = require('node:events');
const { diagnostics, TOOLS } = require('./harness.cjs');
const { isPathReader, readerFor } = require('../../../../lib/planted-paths.cjs');

const SOURCE = diagnostics('macos/launch/macos_release_stage_native_receiving.cjs');
const CODE = fs.readFileSync(SOURCE, 'utf8');
const ROOT = path.resolve(TOOLS, '..');
const sha = (bytes) => crypto.createHash('sha256').update(bytes).digest('hex');
const INPUTS = [
	rel('tools', 'diagnostics', 'macos/processes/macos_owned_process.py'),
	rel('tools', 'diagnostics', 'macos/launch/tests/macos_release_stage_route_test.py'),
	rel('ergoptia.macos', 'updater', 'adapters', 'release_stage.sh'),
	rel('tools.lib', 'host/python.cjs'),
	rel('tools', 'diagnostics', 'macos/launch/macos_release_stage_native_receiving.cjs')
];

/** A producer may write its fields in any order. */
const backwards = (object) =>
	object && typeof object === 'object'
		? Object.fromEntries(Object.entries(object).reverse())
		: object;

const fail = (code) => Object.assign(new Error(code), { code });

/** The recorded state of one run, with the sources already present. */
function newWorld(faults) {
	const files = new Map();
	for (const input of INPUTS)
		files.set(path.join(ROOT, input), { data: Buffer.from('bytes of ' + input) });
	if (faults.existing) files.set(faults.existing, { dir: true });
	return {
		files,
		root: ROOT,
		sha,
		initial: files.size,
		logs: [],
		errors: [],
		spawns: [],
		open: new Set(),
		maxima: {},
		clockCalls: 0
	};
}

/** Returns the stored entry of a path, as a missing file otherwise. */
function entry(files, file) {
	if (!files.has(file)) throw fail('ENOENT');
	return files.get(file);
}

/** The stat of one stored entry, before any injected deviation. */
function statOf(files, file, big) {
	const found = entry(files, file);
	const size = found.data ? Buffer.byteLength(found.data) : 0;
	return {
		file: !found.dir,
		symlink: false,
		size: big ? BigInt(size) : size,
		nlink: 1,
		mode: 0o100600,
		uid: 501,
		dev: big ? 1n : 1,
		ino: big ? BigInt([...files.keys()].indexOf(file)) : 2
	};
}

/** The in-memory filesystem the script sees. */
function fakeFilesystem(world, faults) {
	const { files } = world;
	let nextFd = 10;
	let opened = 0;
	return {
		mkdirSync(directory, options) {
			if (files.has(directory)) throw fail('EEXIST');
			files.set(directory, { dir: true, mode: options.mode });
		},
		writeFileSync(file, data, options) {
			if (files.has(file) && options.flag === 'wx') throw fail('EEXIST');
			files.set(file, { data, flag: options.flag, mode: options.mode });
		},
		readFileSync(file, encoding) {
			const data = Buffer.from(entry(files, file).data);
			return encoding ? data.toString(encoding) : data;
		},
		lstatSync(file, options) {
			let stat = statOf(files, file, options?.bigint);
			if (faults.stat) stat = faults.stat(file, stat);
			return { ...stat, isFile: () => stat.file, isSymbolicLink: () => stat.symlink };
		},
		openSync(file, flag, mode) {
			if (++opened === faults.openFails) throw fail('EMFILE');
			if (files.has(file)) throw fail('EEXIST');
			files.set(file, { data: '', flag, mode });
			world.open.add(nextFd);
			return nextFd++;
		},
		closeSync(fd) {
			if (fd === faults.closeFails) throw fail('EIO');
			assert(world.open.delete(fd));
		},
		realpathSync: (file) => file
	};
}

/** The process the script sees: arguments, signals and a fixed clock. */
function fakeHost(world, faults) {
	const listeners = new EventEmitter();
	const fakeProcess = {
		platform: faults.platform ?? 'darwin',
		argv: faults.argv ?? ['node', SOURCE, '--output', '/evidence/out'],
		env: process.env,
		exitCode: undefined,
		getuid: () => 501,
		on: (name, handler) => listeners.on(name, handler),
		removeListener: (name, handler) => listeners.removeListener(name, handler),
		hrtime: {
			// One second of budget passes per finished stimulus.
			bigint() {
				const call = world.clockCalls++;
				const forced = faults.clock?.[call];
				return forced ?? BigInt(world.spawns.filter((s) => s.closed).length) * 1000000000n;
			}
		}
	};
	world.process = fakeProcess;
	world.signal = (name) => listeners.emit(name);
	world.listeners = () => listeners.eventNames();
	return fakeProcess;
}

/** Leaves the corpus result of a well behaved stimulus. */
function writeCorpus(world, faults, args) {
	const { files } = world;
	const script = args.at(-2);
	const result = {
		failures: [],
		kind: 'portable-authored-shell-only',
		no_genuine_native_qualification: true,
		observations: Array.from({ length: 50 }, (_, i) => ({
			actual_calls: ['call'],
			actual_rows: [],
			actual_status: 0,
			errors: [],
			expected_calls: ['call'],
			expected_status: 0,
			name: 'case-' + i,
			stderr_hex: '',
			stdout_hex: ''
		})),
		script,
		script_sha256: sha(entry(files, script).data),
		version: 1
	};
	faults.corpus?.(result);
	world.maxima.corpus = result.observations.length;
	result.observations = result.observations.map(backwards);
	files.set(args.at(-1), { data: JSON.stringify(backwards(result)) });
}

/** Leaves the two cancellation packets of a well behaved stimulus. */
function writePackets(world, faults, { index, stage, pid, worker, directory }) {
	const { files } = world;
	const ready = {
		version: 1,
		signal: stage,
		guardian_pid: pid,
		worker_pid: worker,
		helper_pid: 900 + index,
		group_id: worker
	};
	const sent = {
		version: 1,
		signal: stage,
		guardian_pid: pid,
		helper_pid: 900 + index,
		native_kill_returned: true
	};
	faults.packets?.[stage]?.({ ready, sent });
	files.set(directory + '/ready.json', { data: JSON.stringify(backwards(ready)) });
	files.set(directory + '/sent.json', { data: JSON.stringify(backwards(sent)) });
}

/** Writes what a well behaved guardian and its stimulus would leave. */
function behave(world, faults, { index, stage, args, pid }) {
	const { files } = world;
	const directory = path.dirname(args[3]);
	const status = stage === 'corpus' ? 0 : 124;
	const worker = 700 + index;
	const closed = {
		closed: true,
		exit_status: status,
		group_id: worker,
		guardian_pid: pid,
		schema: 1,
		worker_pid: worker
	};
	faults.closed?.[stage]?.(closed, world);
	files.set(args[3], { data: JSON.stringify(backwards(closed)) });
	if (stage === 'corpus') writeCorpus(world, faults, args);
	else writePackets(world, faults, { index, stage, pid, worker, directory });
}

/** The guardian spawns, each finishing on the next turn. */
function fakeGuardian(world, faults) {
	return {
		spawn(command, args, options) {
			const index = world.spawns.length;
			const stage = ['corpus', 'TERM', 'INT'][index];
			const child = new EventEmitter();
			child.pid = 500 + index;
			child.exitCode = null;
			child.signalCode = null;
			const spawned = { command, args, options, child, kills: [], closed: false };
			child.kill = (signal) => {
				spawned.kills.push(signal);
				if (faults.killThrows) throw fail('ESRCH');
			};
			world.spawns.push(spawned);
			faults.beforeSpawn?.(world);
			setImmediate(() => {
				child.emit('spawn');
				const native = faults.native?.[stage] ?? {};
				behave(world, faults, { index, stage, args, pid: child.pid });
				faults.during?.(world, stage);
				if (native.error) child.emit('error', fail('EIO'));
				spawned.closed = true;
				const status = native.status ?? (stage === 'corpus' ? 0 : 124);
				child.emit('close', status, native.signal ?? null);
			});
			return child;
		}
	};
}

/**
 * Runs the script once.
 * @param {object} faults Optional deviations from the accepted run.
 * @returns {Promise<object>} The observed world.
 */
function load(faults = {}) {
	const world = newWorld(faults);
	const fakeProcess = fakeHost(world, faults);
	const fakeFs = fakeFilesystem(world, faults);
	const childProcess = fakeGuardian(world, faults);
	const modules = {
		'node:assert/strict': assert,
		'node:fs': fakeFs,
		'node:path': path,
		'node:crypto': crypto,
		'node:child_process': childProcess,
		'../../../lib/host/python.cjs': { pythonExecutable: () => '/usr/bin/python-fake' }
	};
	return new Promise((resolve, reject) => {
		const timer = setTimeout(() => reject(new Error('the script never reported')), 300);
		const report = (list) => (line) => {
			list.push(line);
			// Let the finally block and exit status settle.
			setImmediate(() => {
				clearTimeout(timer);
				resolve(world);
			});
		};
		const script = vm.compileFunction(CODE, ['require', 'process', 'console', '__dirname'], {
			filename: SOURCE
		});
		script(
			(name) =>
				isPathReader(name)
					? readerFor(modules[name])
					: (modules[name] ?? assert.fail('unexpected module ' + name)),
			fakeProcess,
			{ log: report(world.logs), error: report(world.errors) },
			path.dirname(SOURCE)
		);
	});
}

module.exports = { load };
