// tools/test/tools-codegen/h-l/kbd-dll-details.test.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard Layout DLL Error Details
 * DESCRIPTION:
 * The read-back differences are printed as two-space JSON, twenty at most.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { load } = require('../helpers/memory-sandbox.cjs');

test('a failed build prints the first twenty differences, indented by two', () => {
	const details = Array.from({ length: 25 }, (_, index) => ({ index }));
	const failing = () => {
		throw Object.assign(new Error('differs'), { details });
	};
	// Every module of the toolchain, of which only the .klc reader is reached.
	const generator = {
		kbdSource: {},
		kbdDll: () => ({ fromKlc: failing }),
		windowsBuild: () => ({})
	};
	const run = load('../kbd-dll.cjs', {
		main: true,
		argv: ['build', 'in.klc', 'out'],
		files: { 'in.klc': '' },
		modules: { './lib/layouts/generator.cjs': generator }
	});
	assert.deepEqual(run.errors, ['kbd-dll: differs', JSON.stringify(details.slice(0, 20), null, 2)]);
	assert.equal(run.writes.size, 0);
});
