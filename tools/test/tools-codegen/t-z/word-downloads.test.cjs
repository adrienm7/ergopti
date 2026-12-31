// tools/test/tools-codegen/t-z/word-downloads.test.cjs

/**
 * ==============================================================================
 * MODULE: Published Words List Codegen
 * DESCRIPTION:
 * The list of codegen-word-downloads.cjs is the committed one, written in a tree
 * that has no output folder too; apart from the others, for it packs every word.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const { load } = require('../helpers/memory-sandbox.cjs');
const { freshOutputFs } = require('../helpers/fresh-output-fs.cjs');

const SCRIPT = 'dictionary/codegen-word-downloads.cjs';

test('the list of the published words is the committed one', () => {
	const fresh = freshOutputFs();
	load(SCRIPT, { main: true, modules: fresh.modules });
	assert.equal(fresh.writes.size, 1);
	for (const [file, text] of fresh.writes) assert.equal(text, fs.readFileSync(file, 'utf8'));
	assert.equal(load(SCRIPT).writes.size, 0, 'a module that loads it writes nothing');
});
