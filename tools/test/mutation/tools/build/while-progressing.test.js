// tools/test/mutation/tools/build/while-progressing.test.js

/**
 * ==============================================================================
 * MODULE: Run While It Progresses Suite
 * DESCRIPTION:
 * Runs {tools.build}/while-progressing.cjs with turns the test gives: a slow
 * command that still advances ends by itself, one that does nothing any more is
 * ended and named. Real processes prove the exit code and the end of a tree.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { spawn, spawnSync } from 'node:child_process';
import { EventEmitter } from 'node:events';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import process from 'node:process';
import test from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import tool from '../../../../build/while-progressing.cjs';

const TOOL = repoPaths.abs('tools.build', 'while-progressing.cjs');
const { ENDED_STATUS, IDLE_TURNS, printOf, runWhileProgressing } = tool;

/** A stream that keeps what it is given. */
const sink = () => ({
	text: '',
	write(piece) {
		this.text += piece;
	}
});

/** Runs a fake command whose turns, output and folder the test gives. */
function command() {
	const child = Object.assign(new EventEmitter(), {
		pid: 77,
		stdout: new EventEmitter(),
		stderr: new EventEmitter()
	});
	const run = { child, stopped: [], folder: 'empty', prints: 0, out: sink(), err: sink() };
	run.ended = runWhileProgressing(['bash', 'build.sh', '--quick'], '/built', {
		start: (...call) => {
			run.call = call;
			return child;
		},
		stop: (pid) => {
			run.stopped.push(pid);
			child.emit('close', null);
		},
		print: (folder) => {
			assert.equal(folder, '/built');
			run.prints++;
			return run.folder;
		},
		every: (turn, ms) => {
			assert.equal(ms, 1000);
			run.turn = turn;
		},
		out: run.out,
		err: run.err
	});
	run.pass = (turns) => {
		for (let at = 0; at < turns; at++) run.turn();
	};
	return run;
}

test('a slow command that still advances is never ended', async () => {
	const run = command();
	for (let step = 0; step < 5; step++) {
		run.pass(IDLE_TURNS - 1);
		run.child.stdout.emit('data', `file ${step}\n`);
		run.pass(IDLE_TURNS);
		run.folder = `${step} files`;
	}
	assert.deepEqual(run.stopped, []);
	run.child.emit('close', 0);
	assert.equal(await run.ended, 0);
	assert.equal(run.err.text, '');
	assert.equal(run.out.text, 'file 0\nfile 1\nfile 2\nfile 3\nfile 4\n');
	assert.deepEqual(run.call.slice(0, 2), ['bash', ['build.sh', '--quick']]);
});

test('a command that does nothing any more is ended once, and named with its last line', async () => {
	const run = command();
	run.child.stdout.emit('data', 'one\n');
	run.child.stderr.emit('data', '=== assembled ===\n\n');
	run.pass(IDLE_TURNS);
	assert.deepEqual(run.stopped, [], 'the turn that heard it counts for none');
	run.pass(1);
	run.turn();
	assert.deepEqual(run.stopped, [77]);
	assert.equal(await run.ended, ENDED_STATUS);
	assert.ok(
		run.err.text.endsWith(
			'\nERROR: stopped after 60 s without progress; its last line: === assembled ===\n'
		),
		run.err.text
	);
});

test('a command that never said anything is ended too', async () => {
	const run = command();
	run.pass(IDLE_TURNS);
	assert.equal(await run.ended, ENDED_STATUS);
	assert.match(run.err.text, /its last line: none\n$/);
});

test('its own exit code comes back, and an end by a signal is a failure', async () => {
	for (const [status, expected] of [
		[0, 0],
		[3, 3],
		[null, 1]
	]) {
		const run = command();
		run.child.emit('close', status);
		assert.equal(await run.ended, expected);
	}
});

test('a command that does not start is an error', async () => {
	const run = command();
	run.child.emit('error', new Error('no bash'));
	await assert.rejects(run.ended, /no bash/);
});

/** Runs a body with a folder of its own. */
function withFolder(body) {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'while-progressing-'));
	try {
		return body(folder);
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
}

test('the print of a folder changes with a file, its bytes and its date', () => {
	withFolder((folder) => {
		const absent = printOf(path.join(folder, 'absent'));
		assert.equal(absent, printOf(path.join(folder, 'absent')));
		const seen = new Set([printOf(folder)]);
		const file = path.join(folder, 'deep', 'file');
		const change = (work) => {
			work();
			const now = printOf(folder);
			assert.ok(!seen.has(now), now);
			seen.add(now);
			assert.equal(printOf(folder), now, 'and stays while nothing changes');
		};
		change(() => fs.mkdirSync(path.dirname(file)));
		change(() => fs.writeFileSync(file, 'a'));
		change(() => fs.appendFileSync(file, 'b'));
		change(() => fs.utimesSync(file, new Date('2100-01-01'), new Date('2100-01-01')));
		change(() => fs.rmSync(file));
	});
});

/** Runs the tool on a real Node program. */
const real = (...args) => spawnSync(process.execPath, [TOOL, ...args], { encoding: 'utf8' });

test('the command line runs a real command and hands back its code and its output', () => {
	withFolder((folder) => {
		const done = real(
			`--folder=${folder}`,
			'--',
			process.execPath,
			'-e',
			'console.log("built"); console.error("noted"); process.exitCode = 5;'
		);
		assert.deepEqual([done.status, done.stdout, done.stderr], [5, 'built\n', 'noted\n']);
		assert.match(real(`--folder=${folder}`, '--', path.join(folder, 'absent')).stderr, /^ERROR: /);
	});
	for (const args of [[], ['--folder='], ['--folder=/a', '--'], ['--folder=/a', 'bash']]) {
		const refused = real(...args);
		assert.equal(refused.status, 1);
		assert.match(refused.stderr, /usage: while-progressing\.cjs/);
	}
});

test(
	'a real command that hangs is ended with everything it started',
	{ skip: process.platform === 'win32' && 'its processes are listed with ps' },
	async () => {
		const hang = 'setInterval(() => {}, 1000)';
		const parent = `const { spawn } = require('node:child_process');
			const child = spawn(process.execPath, ['-e', ${JSON.stringify(hang)}], { stdio: 'inherit' });
			child.once('spawn', () => console.log('both run')); ${hang}`;
		let turn;
		const said = Promise.withResolvers();
		const ended = runWhileProgressing([process.execPath, '-e', parent], '/absent', {
			start: spawn,
			every: (fn) => (turn = fn),
			out: { write: said.resolve },
			err: sink()
		});
		await said.promise;
		for (let at = 0; at <= IDLE_TURNS; at++) turn();
		// The child holds the output of its parent: the run ends only once both have.
		assert.equal(await ended, ENDED_STATUS);
	}
);
