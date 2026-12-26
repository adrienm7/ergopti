// tools/test/tools-codegen/h-l/hotstring-catalogue-loading.test.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Catalogue Codegen, Loading
 * DESCRIPTION:
 * The terminator catalogue is a CommonJS file, whichever of the two export
 * spellings it uses, and requiring the generator writes nothing.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { load } = require('../helpers/memory-sandbox.cjs');
const { shared } = require('../../../lib/paths.cjs');

const SCRIPT = 'hotstrings/codegen-hotstring-catalogue-js.cjs';

test('a terminator catalogue may export through `exports`', () => {
	const file = shared('core', 'text', 'data', 'domain', 'Terminators.spec.js');
	const run = load(SCRIPT, {
		files: { [file]: 'exports.TERMINATOR_DEFS = [{ key: "space" }];' },
		expose: ['terminatorDefs']
	});
	assert.equal(run.internals.terminatorDefs()[0].key, 'space');
});

test('requiring the generator writes nothing', () => {
	assert.equal(load(SCRIPT).writes.size, 0);
});
