// tools/test/tools-codegen/t-z/unicode-case-source.test.cjs

/**
 * ==============================================================================
 * MODULE: Unicode Case Table, Its Vendored Source
 * DESCRIPTION:
 * Gives the generator a case folding file whose sum was accepted but whose lines
 * are wrong: it stops before it writes a table.
 *
 * ROOT CAUSE ENCODED:
 * The sum is updated by hand with each version of Unicode. A file cut short, or in
 * another format, would then give the drivers a table with letters missing.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const test = require('node:test');

const repoPaths = require('#paths');
const { load } = require('../helpers/memory-sandbox.cjs');

const SCRIPT = 'hotstrings/codegen-unicode-case.cjs';
const SOURCE = repoPaths.abs('tools.codegen', 'unicode', 'CaseFolding-17.0.0.txt');
const [, REVIEWED] = /FOLD_SHA256 = '([0-9a-f]{64})'/.exec(
	fs.readFileSync(repoPaths.abs('tools.codegen', SCRIPT), 'utf8')
);

/** Runs the generator on this file, whose sum is the reviewed one. */
const generate = (text) => {
	const hash = { update: () => hash, digest: () => REVIEWED };
	return () =>
		load(SCRIPT, { files: { [SOURCE]: text }, modules: { crypto: { createHash: () => hash } } });
};

test('a simple fold to two letters is refused', () => {
	const line = '0041; C; 0061; # LATIN CAPITAL LETTER A';
	assert.throws(generate(`${line}\n00DF; S; 0073 0073; # LATIN SMALL LETTER SHARP S\n`), {
		message: 'simple case fold must retain one scalar'
	});
});

test('a file cut short is refused, its full and Turkic folds not counted', () => {
	const lines = fs.readFileSync(SOURCE, 'utf8').split('\n');
	const simple = lines.filter((line) => /^[0-9A-F]+; [CS];/.test(line));
	const others = lines.filter((line) => /^[0-9A-F]+; [FT];/.test(line));
	assert.ok(others.length > 100);
	assert.throws(generate([...simple.slice(0, 1399), ...others].join('\n')), {
		message: 'Unicode simple case fold is unexpectedly incomplete'
	});
});
