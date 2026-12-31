// tools/test/test-lib-generator.cjs

/**
 * ==============================================================================
 * MODULE: Generator Binding Test
 * DESCRIPTION:
 * Converts a planted layout both ways through a planted converter, and checks the key
 * registry each call receives.
 *
 * ROOT CAUSE ENCODED:
 * The converter reads no file. A registry lost in this binding maps every key of a
 * Windows layout to nothing.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const repoPaths = require('../lib/repo-paths.cjs');
const { shared } = require('../lib/paths.cjs');

const SOURCE = require.resolve(repoPaths.abs('generator.kbd_dll', 'source.cjs'));
class SourceMappingError extends Error {}
const answer = (name) => (input, options) => ({ name, input, options });
const real = require.cache[SOURCE];
require.cache[SOURCE] = {
	id: SOURCE,
	loaded: true,
	exports: { SourceMappingError, toSource: answer('to'), fromSource: answer('from') }
};
try {
	const {
		kbdSource,
		physicalKeys,
		generator,
		kbdDll,
		windowsBuild
	} = require('../lib/layouts/generator.cjs');
	const keys = JSON.parse(
		fs.readFileSync(shared('layouts', 'data', 'keycodes', 'physical_keys.json'), 'utf8')
	);
	assert.deepEqual(physicalKeys(), keys);
	assert.equal(kbdSource.SourceMappingError, SourceMappingError);
	for (const [method, name] of [
		['toSource', 'to'],
		['fromSource', 'from']
	]) {
		assert.deepEqual(kbdSource[method]('in'), {
			name,
			input: 'in',
			options: { physicalKeys: keys }
		});
		assert.deepEqual(kbdSource[method]('in', { a: 1 }).options, { physicalKeys: keys, a: 1 });
		assert.deepEqual(kbdSource[method]('in', { physicalKeys: 'own' }).options, {
			physicalKeys: 'own'
		});
	}
	assert.equal(kbdDll('source.cjs').SourceMappingError, SourceMappingError);
	const build = repoPaths.abs('generator', 'src', 'windows', 'kbd-dll', 'build.cjs');
	assert.equal(windowsBuild('build.cjs'), require(build));
	assert.equal(typeof generator('windows-keyboard-layout.cjs').encodeKlc, 'function');
	assert.throws(() => generator('absent.cjs'), /Cannot find module/);
} finally {
	if (real) require.cache[SOURCE] = real;
	else delete require.cache[SOURCE];
}
console.log('[OK] generator binding: both conversions receive the key registry of the repository.');
