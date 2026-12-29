// tools/test/mutation/tools/maintainer-live/main-context.test.js

/**
 * ==============================================================================
 * MODULE: Live Checks Context and Times
 * DESCRIPTION:
 * A check gets back the session it opens, and the report gives each check's
 * duration in seconds.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';

import loader from '../lib/load.cjs';

const { fakeProcess, load } = loader;

/** Runs the entry point over one check and returns the report it wrote. */
async function report(run, globals) {
	const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'live-context-'));
	const loaded = load('maintainer/windows-live-checks.cjs', {
		process: fakeProcess({ argv: ['node', 'live'], platform: 'win32', env: {} }),
		globals,
		stubs: {
			fs: { ...fs, existsSync: () => true, realpathSync: { native: (file) => file } },
			os: { ...os, tmpdir: () => tmp },
			child_process: { spawnSync: () => ({ status: 0, stdout: '' }) },
			'./windows-live-checks-session.cjs': {
				LiveSession: class {
					constructor(ahk, scratch, name) {
						this.name = name;
					}
					async stop() {}
					release() {}
				},
				otherDriverPids: () => [],
				removeScratch: (folder) => fs.rmSync(folder, { recursive: true, force: true })
			},
			'./windows-live-checks-list.cjs': { CHECKS: [{ id: 'c', title: 't', run }] }
		}
	});
	try {
		await loaded.main();
		return JSON.parse(fs.readFileSync(path.join(tmp, 'ergopti-live-checks-report.json'), 'utf8'));
	} finally {
		fs.rmSync(tmp, { recursive: true, force: true });
	}
}

test('a check receives the session it opened', async () => {
	const { results } = await report(async (context) => ({
		state: 'PASS',
		detail: context.newSession('first').name
	}));
	assert.equal(results[0].detail, 'c-first');
});

test('the duration of a check is reported in seconds', async () => {
	let now = 0;
	const { results } = await report(
		async () => {
			now = 100_000;
			return { state: 'PASS', detail: 'ok' };
		},
		{ Date: { now: () => now } }
	);
	assert.equal(results[0].seconds, '100.0');
});
