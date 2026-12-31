// tools/test/mutation/tools/build/gen-all-single-missing.test.js

/**
 * ==============================================================================
 * MODULE: Run Every Generator, One Missing Output
 * DESCRIPTION:
 * A single declared output that no generator produced is enough for
 * `npm run gen` (gen-all.cjs) to fail.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import path from 'node:path';
import test from 'node:test';

import { fakeConsole, loadScript } from './lib/load-script.js';

const GENERATOR = { script: 'build/one.cjs', outputs: ['out/one.lua'] };

test('one declared output that does not exist fails the run', () => {
	const exits = [];
	const console = fakeConsole();
	loadScript('generators/gen-all.cjs', {
		modules: {
			fs: { existsSync: (target) => target.endsWith('one.cjs') },
			path,
			'./generators.cjs': {
				GENERATORS: [GENERATOR],
				allOutputs: () => GENERATOR.outputs
			},
			'./run-generator.cjs': { runGenerator() {} },
			'./settle-generators.cjs': { settleGenerators: () => false }
		},
		globals: {
			console,
			process: { argv: ['node', 'gen-all.cjs'], exit: (code) => exits.push(code) }
		}
	});
	assert.deepEqual(exits, [1]);
	assert.ok(console.lines.includes('error:     - out/one.lua'));
});
