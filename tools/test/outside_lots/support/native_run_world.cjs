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

const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { test } = require('node:test');
const repoPaths = require('../../../lib/repo-paths.cjs');
const { sha256 } = require('./evidence_records.cjs');

const ROOT = repoPaths.REPO_ROOT;
/** A path of the repository, its folders named by the manifest: `{tools.test}/x`. */
const repo = repoPaths.expand;
const ELF = Buffer.from([127, 69, 76, 70]);
const PHASES = require.resolve('../../run-linux-managed-http-native.cjs');

/** A test of what only Linux has. */
const linux = (name, act) => test(name, { skip: process.platform !== 'linux' }, act);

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

/** Replaces a file or a folder by a link to the same content. */
function linked(place) {
	fs.renameSync(place, `${place}-real`);
	fs.symlinkSync(`${place}-real`, place);
}

/**
 * Runs a case while a file of the repository is answered by the one the case
 * names in `other.file`, once it does.
 */
async function moving(file, act) {
	const place = path.join(ROOT, file);
	const other = {};
	const back = movedPlaces((name) => (name === place && other.file ? other.file : name));
	try {
		await act(other);
	} finally {
		back();
	}
}

/** A copy of a file of the repository, with one more line, in the case's folder. */
function altered(file, { temporary }) {
	const place = path.join(temporary, 'altered');
	fs.writeFileSync(place, `${fs.readFileSync(path.join(ROOT, file), 'utf8')}\n`);
	return place;
}

/** Runs a case while a file reads as it is the first time only. */
async function changingOnce(file, act) {
	const { readFileSync } = fs;
	const wanted = path.join(ROOT, file);
	let reads = 0;
	fs.readFileSync = (place, ...rest) =>
		place === wanted && ++reads > 1 ? Buffer.from('other') : readFileSync(place, ...rest);
	try {
		await act();
	} finally {
		fs.readFileSync = readFileSync;
	}
}

/** A pipe that nobody writes to: a program that opens it waits for ever. */
const pipe = (file, mode = 0o600) => {
	execFileSync('mkfifo', ['-m', mode.toString(8), file]);
	return file;
};

/** Runs a case while something happens each time a file is written, or read. */
async function whenTouched(how, matches, happens, act) {
	const real = fs[how];
	let times = 0;
	fs[how] = (place, ...rest) => {
		const answer = real(place, ...rest);
		if (typeof place === 'string' && matches(place)) happens((times += 1));
		return answer;
	};
	try {
		await act();
	} finally {
		fs[how] = real;
	}
}

/**
 * Runs a case while a file of somebody else takes a name just before the run writes it.
 * @param {(place: string) => boolean} matches The name; only its first writing is preceded.
 */
async function planting(matches, act) {
	const { writeFileSync } = fs;
	let planted = false;
	fs.writeFileSync = (place, ...rest) => {
		if (!planted && typeof place === 'string' && matches(place)) {
			planted = true;
			writeFileSync(place, 'planted');
		}
		return writeFileSync(place, ...rest);
	};
	try {
		await act();
	} finally {
		fs.writeFileSync = writeFileSync;
	}
	if (!planted) throw new Error('nothing was planted');
}

/** Runs a case at the start of time; `late(end)` brings its very last instant. */
async function atTheEnd(act) {
	const { bigint } = process.hrtime;
	process.hrtime.bigint = () => 0n;
	try {
		await act((end) => (process.hrtime.bigint = () => end));
	} finally {
		process.hrtime.bigint = bigint;
	}
}

/** What the shell of the build may wrongly be: `[how to get it, its refusal]`. */
const WRONG_SHELLS = [
	[() => undefined],
	[() => 'bash'],
	[
		(folder) => {
			const file = program(folder, 'linked-shell');
			linked(file);
			return file;
		}
	],
	[
		(folder) => {
			fs.writeFileSync(path.join(folder, 'text'), '#!/bin/sh', { mode: 0o755 });
			return path.join(folder, 'text');
		}
	],
	[
		(folder) => {
			const file = program(folder, 'still');
			fs.chmodSync(file, 0o644);
			return file;
		},
		/^EACCES/
	]
];

module.exports = {
	ELF,
	ROOT,
	WRONG_SHELLS,
	altered,
	atTheEnd,
	changingOnce,
	copyInputs,
	inWorld,
	linked,
	linux,
	movedPlaces,
	moving,
	pipe,
	planting,
	program,
	repo,
	sha256,
	whenTouched
};
