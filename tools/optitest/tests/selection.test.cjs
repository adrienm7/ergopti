// tests/selection.test.cjs

/**
 * ==============================================================================
 * TEST MODULE: Checks That Read A File
 * DESCRIPTION:
 * A check runs for what its entry covers, and for whatever an entry no longer sound
 * may leave out.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { createHash } = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { test } = require('node:test');
const Selection = require('../src/selection.cjs');
const { temporaryFolder } = require('./helpers/temporary_folder.cjs');

const LISTING = "fs.readdirSync(folder).filter((name) => name.endsWith('.lua'))";
const sourcesOf = (text) => () => [{ depth: 0, source: text }];
const hash = (text) => createHash('sha256').update(text).digest('hex').slice(0, 16);

/** A repository with one folder, src, which its record names {code}. */
function repository(t) {
	const root = temporaryFolder(t, 'selection');
	fs.mkdirSync(path.join(root, 'src'));
	return { root, expand: (entry) => entry.replace('{code}', 'src') };
}

/** The checks a selection over one entry picks for these files. */
function pick(at, entry, files, { known = [], source = LISTING } = {}) {
	const record = { checks: entry ? { one: entry } : {}, known };
	return Selection.createSelection(record, at)([{ id: 'one' }], files, sourcesOf(source));
}

test('an entry is recorded under the scripts of its check alone', () => {
	const own = { depth: 0, source: 'a' };
	assert.equal(Selection.sourceHash([own, { depth: 1, source: 'helper' }]), hash('a'));
	assert.equal(Selection.sourceHash([own, { depth: 0, source: 'b' }]), hash('ab'));
});

test('a source may scan when it lists a folder and names the extension', () => {
	for (const call of [
		'readdirSync(x)',
		'readdir(x)',
		"['ls-files']",
		"'grep'",
		'globSync(x)',
		'opendirSync(x)',
		'os.walk(x)',
		'x.rglob(y)',
		'x.glob(y)'
	])
		assert.equal(Selection.mayScan(`${call} '.lua'`, '.lua'), true, call);
	for (const name of ["'lua'", '"lua"', '`lua`', '(js|lua)', '(lua)', '*.lua', '/\\\\lua/'])
		assert.equal(Selection.mayScan(`readdirSync(x) ${name}`, '.lua'), true, name);
	assert.equal(Selection.mayScan("readFileSync('a.lua')", '.lua'), false);
	assert.equal(Selection.mayScan("readdirSync(x) '.luac' lua", '.lua'), false);
});

test('a recorded check runs for what it reads and for a folder nobody knew', (t) => {
	const at = repository(t);
	const entry = { source: hash(LISTING), scans: ['{code}/*.lua'] };
	const known = ['elsewhere/*.lua', 'elsewhere/*.toml'];
	assert.deepEqual(pick(at, entry, ['src/new.lua'], { known }), ['one']);
	assert.deepEqual(pick(at, entry, ['elsewhere/a.lua'], { known }), []);
	assert.deepEqual(pick(at, entry, ['nowhere/a.lua'], { known }), ['one']);
	assert.deepEqual(pick(at, entry, ['elsewhere/a.toml', 'elsewhere/a.lua'], { known }), []);
	assert.deepEqual(pick(at, entry, ['nowhere/a.toml', 'nowhere/Makefile'], { known }), []);
	assert.deepEqual(pick(at, entry, ['nowhere/a.toml', 'nowhere/a.lua'], { known }), ['one']);
	assert.deepEqual(pick(at, entry, []), []);
	assert.deepEqual(
		pick(at, entry, ['src/a.lua'], { known: ['{code}/*.lua'], source: 'edited' }),
		['one'],
		'what it read before still counts'
	);
});

test('a check without a sound entry is judged by its source', (t) => {
	const at = repository(t);
	const known = ['elsewhere/*.lua', 'elsewhere/*.toml'];
	const file = ['elsewhere/a.lua'];
	const stale = [
		undefined,
		{ source: 'old', scans: [] },
		{ source: hash(LISTING), scans: ['gone/*.lua'] }
	];
	for (const entry of stale) {
		assert.deepEqual(pick(at, entry, file, { known }), ['one']);
		assert.deepEqual(pick(at, entry, ['elsewhere/a.toml'], { known }), []);
		assert.deepEqual(pick(at, entry, file, { known, source: LISTING.replace('readdir', 'x') }), []);
	}
	const plain = { source: hash(LISTING), scans: ['gone/a.lua'] };
	assert.deepEqual(pick(at, plain, file, { known }), [], 'one file gone is no folder moved');
	const isValid = (entry) => Selection.isValid(entry, sourcesOf(LISTING)(), at);
	assert.deepEqual([isValid(plain), isValid(undefined)], [true, false]);
});

test('the sources of a check are read once, all of them together', (t) => {
	let calls = 0;
	const select = Selection.createSelection({ checks: {}, known: [] }, repository(t));
	const split = () => {
		calls += 1;
		return [
			{ depth: 0, source: 'readdirSync(x)' },
			{ depth: 1, source: "'.lua'" }
		];
	};
	assert.deepEqual(select([{ id: 'one' }], ['a.lua'], split), ['one']);
	assert.deepEqual(select([{ id: 'one' }], ['b.lua'], split), ['one']);
	assert.equal(calls, 1);
	const apart = () => [
		{ depth: 0, source: 'x.readdir' },
		{ depth: 1, source: "(x) '.lua'" }
	];
	assert.deepEqual(select([{ id: 'two' }], ['a.lua'], apart), [], 'two sources are two texts');
});
