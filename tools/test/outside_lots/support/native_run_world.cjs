// tools/test/outside_lots/support/native_run_world.cjs

/**
 * ==============================================================================
 * MODULE: World Of The Native Updater Runs
 * DESCRIPTION:
 * Lets a native updater runner go through its whole run on a computer that has
 * neither the pinned curl nor the time to build the driver: its files are real,
 * in a folder of their own, and each program it starts is answered by a double
 * that lays down what the program would.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const repoPaths = require('../../../lib/repo-paths.cjs');
const { sha256 } = require('./evidence_records.cjs');

const ROOT = repoPaths.REPO_ROOT;
const ELF = Buffer.from([127, 69, 76, 70]);
const PHASES = require.resolve('../../run-linux-managed-http-native.cjs');

/** A program of this name that only looks like one. */
function program(folder, name, content = 'x') {
	const file = path.join(folder, name);
	fs.mkdirSync(folder, { recursive: true });
	fs.writeFileSync(file, Buffer.concat([ELF, Buffer.from(content)]), { mode: 0o755 });
	return file;
}

/** Copies files of the repository below another root. */
function copyInputs(files, to) {
	for (const file of files) {
		const target = path.join(to, file);
		fs.mkdirSync(path.dirname(target), { recursive: true });
		fs.copyFileSync(path.join(ROOT, file), target);
	}
}

/**
 * Runs a case with the phase owner replaced and a temporary folder of its own.
 * @param {string} runner The runner's path, loaded anew.
 * @param {(phase: object) => object|void} answer What a started program does: the
 *     fields of its result that differ from a silent success.
 * @param {(world: object) => Promise<void>} act
 */
async function inWorld(runner, answer, act) {
	const temporary = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-native-world-'));
	const real = require(PHASES);
	const before = { ...real };
	const tmpdir = os.tmpdir;
	const listeners = ['SIGTERM', 'SIGINT'].map((name) => [name, process.listeners(name)]);
	const world = { temporary, started: [], stopped: 0, retained: false, said: [], failed: [] };
	Object.assign(real, {
		ownPhase: async (phase) => {
			world.started.push(phase);
			const result = { status: 0, signal: null, error: null, stdout: '', stderr: '' };
			return { ...result, ...((await answer(phase, world)) ?? {}) };
		},
		requestActiveCancellation: () => (world.stopped += 1),
		hasRetainedPhases: () => world.retained
	});
	os.tmpdir = () => temporary;
	const ours = [runner, require.resolve('../../lib/updater-run-end.cjs')];
	for (const file of ours) delete require.cache[file];
	try {
		world.runner = require(runner);
		/** The folder the run made for itself. */
		world.work = () =>
			path.join(
				temporary,
				fs.readdirSync(temporary).find((name) => name.startsWith('ergopti-'))
			);
		await act(world);
	} finally {
		os.tmpdir = tmpdir;
		Object.assign(real, before);
		for (const file of ours) delete require.cache[file];
		for (const [name, kept] of listeners)
			for (const listener of process.listeners(name))
				if (!kept.includes(listener)) process.removeListener(name, listener);
		fs.rmSync(temporary, { recursive: true, force: true });
	}
}

/**
 * Answers for absolute places of the system with files of the case, whatever the
 * computer has there. Returns the way back.
 * @param {(place: string) => string} moved
 */
function movedPlaces(moved) {
	const names = ['lstatSync', 'realpathSync', 'openSync', 'accessSync', 'readFileSync'];
	const real = Object.fromEntries(names.map((name) => [name, fs[name]]));
	for (const name of names)
		fs[name] = Object.assign(
			(place, ...rest) => real[name](typeof place === 'string' ? moved(place) : place, ...rest),
			real[name]
		);
	return () => Object.assign(fs, real);
}

module.exports = { ELF, ROOT, copyInputs, inWorld, movedPlaces, program, sha256 };
