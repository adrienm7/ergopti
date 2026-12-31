// tools/test/mutation/tools/mutation-in-memory/fresh.test.js

/**
 * ==============================================================================
 * MODULE: Processes of the In-Memory Measure
 * DESCRIPTION:
 * A mutant that loops forever is red, and leaves no process behind: node:test
 * runs each file in a process of its own, which once went on alone.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import { createRequire } from 'node:module';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';

const require = createRequire(import.meta.url);
const { runFresh } = require('../../../../mutation/in-memory/fresh.cjs');

const LIMIT_MS = 3000;
// How long a hang lasts: a killed process always ends.
const HANG_MS = 60000;
const TEST = `const fs = require('node:fs');
const path = require('node:path');
require('node:test')('it ends', () => {
	fs.writeFileSync(path.join(__dirname, 'pid'), String(process.pid));
	new Function(fs.readFileSync(path.join(__dirname, 'page.js'), 'utf8'))();
});
`;

/** Whether a process still runs: one that ended stays listed until it is collected. */
function runs(pid) {
	try {
		if (process.platform === 'linux')
			return !/^\d+ \(.*\) Z/s.test(fs.readFileSync(`/proc/${pid}/stat`, 'utf8'));
		process.kill(pid, 0);
		return true;
	} catch {
		return false;
	}
}

/**
 * Waits for a killed process to end. A kill only asks: the system still frees the
 * memory of the process, which was found running at the moment its runner had ended.
 */
async function ends(pid) {
	const started = performance.now();
	while (runs(pid) && performance.now() - started < HANG_MS)
		await new Promise((resolve) => setTimeout(resolve, 5));
	return !runs(pid);
}

test('a run past its limit is red, and its test process has ended', async () => {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-fresh-'));
	try {
		fs.writeFileSync(path.join(root, 'page.js'), 'let ended = true;');
		fs.writeFileSync(path.join(root, 'page.test.cjs'), TEST);
		const source = { root, file: 'page.js' };
		const green = await runFresh(source, 'let ended = true;', ['page.test.cjs'], LIMIT_MS);
		assert.equal(green.red, false);
		// Else the process of the run above could answer for the endless one.
		fs.rmSync(path.join(root, 'pid'));
		const { red, by } = await runFresh(source, 'for (;;);', ['page.test.cjs'], LIMIT_MS);
		assert.equal(red, true);
		assert.match(by, /^ended by SIGKILL/);
		const pid = Number(fs.readFileSync(path.join(root, 'pid'), 'utf8'));
		assert.ok(pid > 0);
		assert.ok(await ends(pid), `process ${pid} still runs`);
	} finally {
		fs.rmSync(root, { recursive: true, force: true });
	}
});
