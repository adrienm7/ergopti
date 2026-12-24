// packages/analysis/corpus/tests/common/unit/refusal.test.js

/**
 * ==============================================================================
 * MODULE: Corpus Refusal and Code Folder Tests
 * DESCRIPTION:
 * An unknown language is refused with the languages there are, spelled so a
 * caller can pick one, and the code folder holds exactly the code texts the
 * register licenses, not a folder above them.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const corpus = require('../../../src/common/index.js');

test('the refusal of a language lists the ones the catalog holds', () => {
	assert.throws(() => corpus.languageDir('klingon'), {
		message:
			'@ergopti/corpus: unknown language « klingon » ' +
			'(dutch, english, french, german, italian, portuguese, spanish)'
	});
});

test('the code folder holds exactly the code texts of the register', () => {
	const register = JSON.parse(fs.readFileSync(corpus.REGISTER_PATH, 'utf8')).files;
	const licensed = Object.keys(register)
		.filter((file) => file.startsWith('catalog/common/code/'))
		.map((file) => path.posix.basename(file))
		.sort();
	assert.ok(licensed.length > 0);
	assert.deepEqual(fs.readdirSync(corpus.CODE_DIR).sort(), licensed);
});
