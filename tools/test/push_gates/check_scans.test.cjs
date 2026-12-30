// tools/test/push_gates/check_scans.test.cjs

/**
 * ==============================================================================
 * MODULE: Files The JS Checks Read Units
 * DESCRIPTION:
 * Holds which checks a changed file runs though none names it. A check left out
 * here is a red only CI sees.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { createHash } = require('node:crypto');
const fs = require('node:fs');
const { test } = require('node:test');
const repoPaths = require('../../lib/repo-paths.cjs');
const Scans = require('../lib/check-scans.cjs');

const LISTING = "fs.readdirSync(folder).filter((name) => name.endsWith('.lua'))";
const sourcesOf = (text) => () => [{ depth: 0, source: text }];
const hash = (text) => createHash('sha256').update(text).digest('hex').slice(0, 16);

test('an entry is recorded under the scripts of its check alone', () => {
	const own = { depth: 0, source: 'a' };
	assert.equal(Scans.sourceHash([own, { depth: 1, source: 'helper' }]), hash('a'));
	assert.equal(Scans.sourceHash([own, { depth: 0, source: 'b' }]), hash('ab'));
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
		assert.equal(Scans.mayScan(`${call} '.lua'`, '.lua'), true, call);
	for (const name of ["'lua'", '"lua"', '`lua`', '(js|lua)', '(lua)', '*.lua', '/\\\\lua/'])
		assert.equal(Scans.mayScan(`readdirSync(x) ${name}`, '.lua'), true, name);
	assert.equal(Scans.mayScan("readFileSync('a.lua')", '.lua'), false);
	assert.equal(Scans.mayScan("readdirSync(x) '.luac' lua", '.lua'), false);
});

test('the entries of a record are files, folders with an extension, or names', () => {
	assert.deepEqual(
		['a/*.lua', '**/a.json', 'a/b.lua'].map((entry) => [
			Scans.isPattern(entry),
			Scans.isName(entry)
		]),
		[
			[true, false],
			[false, true],
			[false, false]
		]
	);
	assert.equal(Scans.everywhere('a.json'), '**/a.json');
	assert.equal(Scans.placeOf('a/b/c.lua'), 'a/b/*.lua');
	assert.equal(Scans.placeOf('c.lua'), './*.lua');
	assert.deepEqual(Scans.foldersAbove('a/b/c.lua'), ['a/b', 'a']);
	assert.deepEqual(Scans.foldersAbove('c.lua'), []);
});

test('an entry covers its file, its name anywhere, and every folder below its own', () => {
	const held = new Scans.Coverage();
	held.add('a/*.lua', 'folder');
	held.add('a/b/c.lua', 'file');
	held.add('a/b/c.lua', 'other');
	held.add('**/module.json', 'name');
	held.add('*.md', 'root');
	held.add(`{tools.test}/x.cjs`, 'place');
	held.add('a/b/Makefile', 'plain');
	const owners = {
		'a/b/c.lua': ['file', 'other', 'folder'],
		'a/x.lua': ['folder'],
		'a/b/deep/x.lua': ['folder'],
		'packages/x/module.json': ['name'],
		'module.json': ['name'],
		'README.md': ['root'],
		[repoPaths.rel('tools.test', 'x.cjs')]: ['place'],
		'a/b/Makefile': ['plain']
	};
	for (const [file, expected] of Object.entries(owners))
		assert.deepEqual([...held.ownersOf(file)], expected, file);
	for (const file of ['ab/x.lua', 'a/x.toml', 'docs/README.md', 'x.lua', 'c/Makefile'])
		assert.equal(held.ownersOf(file), null, file);
});

/** The checks a selection over one entry picks for these files. */
function pick(entry, files, { known = [], source = LISTING } = {}) {
	const record = { checks: entry ? { one: entry } : {}, known };
	return Scans.createSelection(record)([{ id: 'one' }], files, sourcesOf(source));
}
const TESTS = '{tools.test}';
const inTests = (name) => repoPaths.rel('tools.test', name);

test('a recorded check runs for what it reads and for a folder nobody knew', () => {
	const entry = { source: hash(LISTING), scans: [`${TESTS}/*.lua`] };
	const known = ['elsewhere/*.lua', 'elsewhere/*.toml'];
	assert.deepEqual(pick(entry, [inTests('new.lua')], { known }), ['one']);
	assert.deepEqual(pick(entry, ['elsewhere/a.lua'], { known }), []);
	assert.deepEqual(pick(entry, ['nowhere/a.lua'], { known }), ['one']);
	assert.deepEqual(pick(entry, ['elsewhere/a.toml', 'elsewhere/a.lua'], { known }), []);
	assert.deepEqual(pick(entry, ['nowhere/a.toml', 'nowhere/Makefile'], { known }), []);
	assert.deepEqual(pick(entry, ['nowhere/a.toml', 'nowhere/a.lua'], { known }), ['one']);
	assert.deepEqual(pick(entry, []), []);
	assert.deepEqual(
		pick(entry, [inTests('a.lua')], { known: [`${TESTS}/*.lua`], source: 'edited' }),
		['one'],
		'what it read before still counts'
	);
});

test('a check without a sound entry is judged by its source', () => {
	const known = ['elsewhere/*.lua', 'elsewhere/*.toml'];
	const file = ['elsewhere/a.lua'];
	const stale = [
		undefined,
		{ source: 'old', scans: [] },
		{ source: hash(LISTING), scans: ['gone/*.lua'] }
	];
	for (const entry of stale) {
		assert.deepEqual(pick(entry, file, { known }), ['one']);
		assert.deepEqual(pick(entry, ['elsewhere/a.toml'], { known }), []);
		assert.deepEqual(pick(entry, file, { known, source: LISTING.replace('readdir', 'x') }), []);
	}
	const plain = { source: hash(LISTING), scans: ['gone/a.lua'] };
	assert.deepEqual(pick(plain, file, { known }), [], 'one file gone is no folder moved');
	assert.equal(
		Scans.isRecorded({ id: 'one' }, sourcesOf(LISTING), { checks: { one: plain } }),
		true
	);
	assert.equal(
		Scans.isRecorded({ id: 'two' }, sourcesOf(LISTING), { checks: { one: plain } }),
		false
	);
});

test('the sources of a check are read once, all of them together', () => {
	let calls = 0;
	const select = Scans.createSelection({ checks: {}, known: [] });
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

test('the record of the repository answers for the guard and the planner, read once', (t) => {
	const text = JSON.stringify({
		known: [`${TESTS}/*.lua`],
		checks: { one: { source: hash(LISTING), scans: [`${TESTS}/*.lua`] } }
	});
	const read = t.mock.method(fs, 'readFileSync', () => text);
	const file = inTests('new.lua');
	assert.equal(Scans.isRecordedRead('one', file), true);
	assert.equal(Scans.isRecordedRead('two', file), false);
	assert.equal(Scans.isRecordedRead('one', 'elsewhere/a.lua'), false);
	const checks = [{ id: 'one' }];
	assert.deepEqual(Scans.checksScanning(checks, [file], sourcesOf(LISTING)), ['one']);
	assert.deepEqual(Scans.checksScanning(checks, [], sourcesOf(LISTING)), []);
	assert.equal(read.mock.callCount(), 2, 'once for each question');
	assert.deepEqual(read.mock.calls[0].arguments, [Scans.RECORD, 'utf8']);
	assert.equal(Scans.isRecorded({ id: 'one' }, sourcesOf(LISTING)), true);
});

test('a copy of the tools without a record knows nothing', (t) => {
	assert.equal(Scans.RECORD, repoPaths.abs('tools', 'data', 'check-scans.json'));
	assert.ok(Object.keys(Scans.readRecord().checks).length > 100);
	t.mock.method(fs, 'existsSync', () => false);
	assert.deepEqual(Scans.readRecord(), { checks: {}, known: [] });
});
