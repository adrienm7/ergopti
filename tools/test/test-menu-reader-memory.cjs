// tools/test/test-menu-reader-memory.cjs

/**
 * ==============================================================================
 * MODULE: Memory Of The Menu Publication Readers
 * DESCRIPTION:
 * The readers remember 64 MiB of source, the three drivers and a few altered
 * files, and no more: the coverage controls alter a source for every case, so
 * an unbounded memory would grow with the manifest.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { publicationReaders } = require('../lib/menu/menu-publication-readers.cjs');

const BOUND = 64 * 1024 * 1024;
let parsed = 0;
const read = publicationReaders(() => {
	parsed += 1;
	return () => true;
})('.lua');
const ask = (source) => read(source).matches('s');

const large = 'a'.repeat(BOUND - 8);
const small = 'b'.repeat(8);
ask(large);
ask(small);
ask(large);
ask(small);
assert.equal(parsed, 2, 'exactly the bound is remembered');
ask('c');
ask(large);
assert.equal(parsed, 4, 'one character more drops the least recently read source');

console.log('menu reader memory: ok');
