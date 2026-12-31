// tests/kept_reads.test.cjs

/** Holds what the reads of a commit give back, and when they give nothing. */
'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { test } = require('node:test');
const { keepReads, openReads } = require('../src/kept_reads.cjs');
const { temporaryFolder } = require('./helpers/temporary_folder.cjs');

const KEY = { commit: 'c1', host: 'h1' };

test('each unit has back what it opened, the last time it is kept', (t) => {
	const folder = temporaryFolder(t, 'kept-reads');
	const file = path.join(folder, 'c1.reads');
	const reads = (gate, unit) => {
		const found = openReads(file, KEY)(gate, unit);
		return found && [...found];
	};
	assert.equal(reads('lua', 'one'), null, 'no file yet');
	keepReads(
		file,
		KEY,
		'lua',
		new Map([
			['one', ['a', 'b']],
			['two', new Set(['b', 'c'])]
		])
	);
	keepReads(file, KEY, 'web', new Map([['one', ['d', 'a']]]));
	keepReads(
		file,
		KEY,
		'lua',
		new Map([
			['two', ['e']],
			['none', []]
		])
	);
	assert.deepEqual(reads('lua', 'one'), ['a', 'b']);
	assert.deepEqual(reads('lua', 'two'), ['e']);
	assert.deepEqual(reads('lua', 'none'), []);
	assert.deepEqual(reads('web', 'one'), ['d', 'a']);
	assert.equal(reads('web', 'two'), null);
	assert.equal(reads('other', 'one'), null);
	assert.deepEqual(JSON.parse(fs.readFileSync(file)).paths, ['a', 'b', 'c', 'd', 'e']);
	assert.deepEqual(fs.readdirSync(folder), ['c1.reads']);
});

test('the reads of another host, and a broken file, say nothing', (t) => {
	const file = path.join(temporaryFolder(t, 'kept-reads'), 'c1.reads');
	keepReads(file, KEY, 'lua', new Map([['one', ['a']]]));
	const other = { ...KEY, host: 'h2' };
	assert.equal(openReads(file, other)('lua', 'one'), null);
	keepReads(file, other, 'lua', new Map([['two', ['b']]]));
	assert.equal(openReads(file, other)('lua', 'one'), null);
	assert.deepEqual([...openReads(file, other)('lua', 'two')], ['b']);
	for (const text of ['{', 'null']) {
		fs.writeFileSync(file, text);
		assert.equal(openReads(file, KEY)('lua', 'one'), null, text);
	}
	assert.throws(() => openReads(path.dirname(file), KEY), /EISDIR/);
});
