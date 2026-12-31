// tools/test/mutation/tools/mutation-lanes/go-lane-folders.test.js

/**
 * ==============================================================================
 * MODULE: What The Go Lane Leaves Behind
 * DESCRIPTION:
 * The folders and the limits a run of the tests gets, and what stays of them
 * once the run, or the lane, is over, interrupted or refused.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import { skip } from './lib/fake-go.js';
import { LANE, play } from './lib/go-play.js';

test('each run has temporary files of its own, and none stays', { skip }, () =>
	play(async ({ open, ran, mutants }) => {
		const lane = await open();
		await lane.judgeMutant(0, mutants[0], lane.select([], mutants[0]));
		const folders = ran().map(({ scratch }) => {
			assert.deepEqual(scratch.held, [], 'what a run left is not there for the next');
			return scratch.folder;
		});
		assert.ok(folders.length > 3);
		for (const folder of folders) {
			assert.equal(path.dirname(folder), lane.base, 'it goes with the lane');
			assert.equal(fs.existsSync(folder), false);
		}
	})
);

test('a run that is interrupted leaves nothing of the lane', { skip }, () =>
	play(({ folder }) => {
		const own = path.join(folder, 'interrupted');
		fs.mkdirSync(own);
		const script = `const { listGoMutants, openGoLane } = require(${JSON.stringify(LANE)});
const root = ${JSON.stringify(path.join(folder, 'root'))};
listGoMutants('m/a.go', root);
openGoLane({ tests: () => true, root, each: () => process.exit(130) });`;
		const { status, stderr } = spawnSync(process.execPath, ['-e', script], {
			encoding: 'utf8',
			env: { ...process.env, TMPDIR: own }
		});
		assert.equal(status, 130, stderr);
		assert.deepEqual(fs.readdirSync(own), []);
	})
);

test('a lane that is closed waits for the end of the process no more', { skip }, () =>
	play(async ({ open }) => {
		const waiting = process.listenerCount('exit');
		const lane = await open();
		assert.equal(process.listenerCount('exit'), waiting + 1);
		lane.dispose();
		assert.equal(process.listenerCount('exit'), waiting);
	})
);

test('a lane that cannot be cleared still says why it did not open', { skip }, () =>
	play(async ({ open, replan, folder }) => {
		replan(({ tests }) => (tests.TestFast.red = [1, 2, 3]));
		const [remove, warn, before] = [fs.rmSync, console.warn, process.env.TMPDIR];
		const own = path.join(folder, 'held');
		fs.mkdirSync(own);
		const said = [];
		process.env.TMPDIR = own;
		console.warn = (text) => said.push(text);
		// A child of a test may still write there while it is removed.
		fs.rmSync = (target, options) => {
			if (path.basename(target).startsWith('ergopti-go-mutation-'))
				throw Object.assign(new Error('not empty'), { code: 'ENOTEMPTY' });
			return remove(target, options);
		};
		try {
			await assert.rejects(open(), /^Error: red without any mutant/);
		} finally {
			[fs.rmSync, console.warn] = [remove, warn];
			if (before === undefined) delete process.env.TMPDIR;
			else process.env.TMPDIR = before;
		}
		assert.equal(said.length, 1);
		assert.match(said[0], /^The files of the Go lane stay in .*: not empty$/);
	})
);

test('a test may reserve the addresses the runtime of Go asks for', { skip }, () =>
	play(async ({ open, ran }) => {
		await open();
		for (const { limit } of ran()) assert.equal(limit, String(4 * 1024 * 1024));
	})
);
