// tools/test/mutation/tools/mutation/unreadable-folders.test.js

/**
 * ==============================================================================
 * MODULE: Folders a Mutant Left Unreadable
 * DESCRIPTION:
 * A mutated test or script can leave a folder its owner may not open. Removing
 * what it left must not throw, or the report of a whole run is lost.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';

import { NodeSandbox } from '../../../../mutation/node-sandbox.cjs';
import { openPythonLane } from '../../../../mutation/python-lane.cjs';
import { copyTree, repository } from '../mutation-lanes/lib/repository.js';

const windows = process.platform === 'win32' && 'Windows ignores folder permissions';
const asRoot = process.getuid?.() === 0 && 'root opens any folder';
const skip = windows || asRoot;

/** Makes a folder holding a file, then closes it to everyone. */
function close(folder) {
	fs.mkdirSync(path.join(folder, 'inside'), { recursive: true });
	fs.writeFileSync(path.join(folder, 'inside', 'kept'), 'x');
	fs.chmodSync(path.join(folder, 'inside'), 0);
	fs.chmodSync(folder, 0);
}

/** Opens what a failed removal left, so that the test cleans after itself. */
function removeAll(folder) {
	execFileSync('chmod', ['-R', 'u+rwx', folder], { stdio: 'ignore' });
	fs.rmSync(folder, { recursive: true, force: true });
}

test('the Node sandbox is cleaned of folders nobody may open', { skip }, () => {
	const { base, source } = repository({ 'kept.txt': 'kept' });
	try {
		const copy = copyTree(source, path.join(base, 'copy'));
		const sandbox = new NodeSandbox(source, copy);
		const left = [path.join(sandbox.temporary, 'left'), path.join(sandbox.home, 'left')];
		left.push(path.join(sandbox.root, 'left'));
		left.forEach(close);
		sandbox.clean();
		assert.deepEqual(
			left.filter((folder) => fs.existsSync(folder)),
			[]
		);
		assert.equal(fs.readFileSync(path.join(copy, 'kept.txt'), 'utf8'), 'kept');
	} finally {
		removeAll(base);
	}
});

test('the Python lane is disposed although a test left a closed folder', { skip }, async () => {
	const told = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-closed-python-'));
	const marker = path.join(told, 'left');
	const check = `import os, tempfile
folder = tempfile.mkdtemp()
with open(${JSON.stringify(marker)}, 'w') as told:
    told.write(folder)
os.mkdir(os.path.join(folder, "inside"))
os.chmod(folder, 0)
`;
	const { base, source } = repository({ 'test_closed.py': check });
	try {
		const copy = copyTree(source, path.join(base, 'copy'));
		const entries = new Map();
		const lane = await openPythonLane({
			files: ['test_closed.py'],
			roots: [copy],
			tree: source,
			tests: () => true,
			cache: {
				get: (key) => entries.get(key),
				set: (key, value) => entries.set(key, value)
			},
			each: async (items, job) => {
				for (const item of items) await job(item, 0);
			}
		});
		const folder = fs.readFileSync(marker, 'utf8');
		lane.dispose();
		assert.equal(fs.existsSync(folder), false);
	} finally {
		removeAll(base);
		removeAll(told);
	}
});
