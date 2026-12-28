// tools/test/mutation/tools/mutation/node-lane-served.test.js

/**
 * ==============================================================================
 * MODULE: Mutant Served to Evaluated Scripts
 * DESCRIPTION:
 * A check that reads a script and runs its text with vm never asks the module
 * loader for it. It must still be judged on the mutant, whatever else it does
 * with the same file and however it rewrites the text first.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import { openNodeLane } from '../../../../mutation/node-lane.cjs';
import { listNodeMutants } from '../../../../mutation/node-mutants.cjs';
import { copyTree, repository } from '../mutation-lanes/lib/repository.js';

const EVALUATE = `const vm = require('node:vm');
const file = require('node:path').resolve('sample/limit.cjs');
const text = require('node:fs').readFileSync(file, 'utf8');
const box = { module: { exports: 0 } };
`;

const SCRIPT = `#!/usr/bin/env node
module.exports = 4 + 1;
`;

/** The verdict of each mutant of the sample script, judged by one check. */
async function verdicts(check, file = 'sample/limit.cjs', script = SCRIPT) {
	const files = { [file]: script, 'test-limit.cjs': check };
	const { base, source, dispose } = repository(files);
	const copy = copyTree(source, path.join(base, 'copy'));
	try {
		const entries = new Map();
		const lane = await openNodeLane({
			source,
			files: Object.keys(files),
			roots: [copy],
			checks: [{ name: 'limit', args: ['test-limit.cjs'], script: 'test-limit.cjs', seconds: 0 }],
			tests: () => true,
			mutated: [file],
			coverage: { get: (key) => entries.get(key), set: (key, value) => entries.set(key, value) },
			each: async (items, job) => {
				for (const item of items) await job(item, 0);
			}
		});
		const found = {};
		for (const listed of listNodeMutants(script)) {
			const mutant = { ...listed, file, source: script };
			mutant.paths = [mutant.file];
			const names = lane.select(mutant.paths, mutant);
			const { state, diskOnly } = names.length
				? await lane.judgeMutant(0, mutant, names)
				: { state: 'uncovered' };
			found[`${mutant.original} -> ${mutant.replacement}`] = diskOnly
				? `${state} on disk only`
				: state;
		}
		assert.equal(fs.readFileSync(path.join(copy, file), 'utf8'), script);
		return found;
	} finally {
		dispose();
	}
}

/** The same state for each of the sample's mutants. */
const each = (state) => ({ '4 -> 5': state, '+ -> -': state, '1 -> 2': state });

test('a script both required and evaluated by one check receives the mutant', async () => {
	const check = `require('./sample/limit.cjs');
${EVALUATE}vm.runInNewContext(text.replace(/^#!.*/, '//'.padEnd(19, '/')), box, { filename: file });
if (box.module.exports !== 5) process.exit(1);
`;
	// The same check loads the file: it could as well only be reading it.
	assert.deepEqual(await verdicts(check), each('killed on disk only'));
});

test('a script a check loads and evaluates with the same text receives the mutant', async () => {
	const check = `require('./sample/limit.cjs');
${EVALUATE}const names = ['exports', 'require', 'module', '__filename', '__dirname'];
vm.compileFunction(text.replace(/^#!.*/, ''), names, { filename: file })({}, require, box.module);
if (box.module.exports !== 5) process.exit(1);
`;
	assert.deepEqual(await verdicts(check), each('killed on disk only'));
});

test('a check reading the text of a script it loads kills nothing its run misses', async () => {
	const check = `require('./sample/limit.cjs');
const text = require('node:fs').readFileSync('sample/limit.cjs', 'utf8');
if (!text.includes('4 + 1')) process.exit(1);
`;
	assert.deepEqual(await verdicts(check), each('survived'));
});

test('a mutant the loaded script shows is killed without the disk', async () => {
	const check = `if (require('./sample/limit.cjs') !== 5) process.exit(1);
`;
	assert.deepEqual(await verdicts(check), each('killed'));
});

test('a script a check reloads through the loader keeps its disk text', async () => {
	const check = `require('./sample/limit.cjs');
delete require.cache[require.resolve('./sample/limit.cjs')];
require('./sample/limit.cjs');
const text = require('node:fs').readFileSync('sample/limit.cjs', 'utf8');
if (!text.includes('4 + 1')) process.exit(1);
`;
	assert.deepEqual(await verdicts(check), each('survived'));
});

test('a script evaluated without its first line receives the mutant', async () => {
	const check = `${EVALUATE}vm.runInNewContext(text.replace(/^#!.*/, ''), box, { filename: file });
if (box.module.exports !== 5) process.exit(1);
`;
	assert.deepEqual(await verdicts(check), each('killed'));
});

test('a script evaluated under a name that is a plain absolute path receives the mutant', async () => {
	// V8 reports such a name as it is, not as a file URL.
	const check = `${EVALUATE}vm.runInNewContext(text.replace(/^#!.*/, '') + '//# sourceURL=' + file, box);
if (box.module.exports !== 5) process.exit(1);
`;
	assert.deepEqual(await verdicts(check), each('killed'));
});

test('a script evaluated under its path from the repository receives the mutant', async () => {
	const check = `${EVALUATE}vm.runInNewContext(text.replace(/^#!.*/, ''), box, { filename: 'sample/limit.cjs' });
if (box.module.exports !== 5) process.exit(1);
`;
	assert.deepEqual(await verdicts(check), each('killed'));
});

test('each instance a check imports under its own query receives the mutant', async () => {
	// The site's loaders import a module again as « ?instance= », to load it anew.
	const check = `(async () => {
	for (const instance of [1, 2]) {
		const loaded = await import('./sample/limit.mjs?instance=' + instance);
		if (loaded.default !== 5) process.exit(1);
	}
})();
`;
	const module = 'export default 4 + 1;\n';
	assert.deepEqual(await verdicts(check, 'sample/limit.mjs', module), each('killed'));
});
