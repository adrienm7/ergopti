// tests/reads.test.cjs

/**
 * ==============================================================================
 * TEST MODULE: Files A Check Read
 * DESCRIPTION:
 * A file read by any program reaches the entry of its check, and the entry covers the
 * files that will join its folders.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const Entry = require('../src/coverage.cjs');
const Entries = require('../src/record_entries.cjs');
const { filesRead } = require('../src/strace_reads.cjs');

test('the entries of a record are files, folders with an extension, or names', () => {
	assert.deepEqual(
		['a/*.lua', '**/a.json', 'a/b.lua'].map((entry) => [
			Entry.isPattern(entry),
			Entry.isName(entry)
		]),
		[
			[true, false],
			[false, true],
			[false, false]
		]
	);
	assert.equal(Entry.everywhere('a.json'), '**/a.json');
	assert.equal(Entry.placeOf('a/b/c.lua'), 'a/b/*.lua');
	assert.equal(Entry.placeOf('c.lua'), './*.lua');
	assert.deepEqual(Entry.foldersAbove('a/b/c.lua'), ['a/b', 'a']);
	assert.deepEqual(Entry.foldersAbove('c.lua'), []);
});

test('an entry covers its file, its name anywhere, and every folder below its own', () => {
	const held = new Entry.Coverage((entry) => entry.replace('{code}', 'src'));
	held.add('a/*.lua', 'folder');
	held.add('a/b/c.lua', 'file');
	held.add('a/b/c.lua', 'other');
	held.add('**/module.json', 'name');
	held.add('*.md', 'root');
	held.add('{code}/x.cjs', 'place');
	held.add('a/b/Makefile', 'plain');
	const owners = {
		'a/b/c.lua': ['file', 'other', 'folder'],
		'a/x.lua': ['folder'],
		'a/b/deep/x.lua': ['folder'],
		'x/y/module.json': ['name'],
		'module.json': ['name'],
		'README.md': ['root'],
		'src/x.cjs': ['place'],
		'a/b/Makefile': ['plain']
	};
	for (const [file, expected] of Object.entries(owners))
		assert.deepEqual([...held.ownersOf(file)], expected, file);
	for (const file of ['ab/x.lua', 'a/x.toml', 'd/README.md', 'x.lua', 'c/Makefile'])
		assert.equal(held.ownersOf(file), null, file);
});

test('a file is covered as soon as an entry says so, and has an owner then', () => {
	const held = new Entry.Coverage();
	const files = ['top.lua', 'LICENSE', 'a/LICENSE', 'a/b/x.lua', 'a/b/y.lua', 'a/b/x.toml'];
	const covered = () => {
		const names = files.filter((file) => held.covers(file));
		assert.deepEqual(
			names,
			files.filter((file) => held.ownersOf(file) !== null)
		);
		return names;
	};
	assert.deepEqual(covered(), []);
	const steps = {
		'*.lua': ['top.lua'],
		'**/LICENSE': ['top.lua', 'LICENSE', 'a/LICENSE'],
		'a/b/y.lua': ['top.lua', 'LICENSE', 'a/LICENSE', 'a/b/y.lua'],
		'a/*.lua': ['top.lua', 'LICENSE', 'a/LICENSE', 'a/b/x.lua', 'a/b/y.lua'],
		'a/b/*.toml': files
	};
	for (const [entry, expected] of Object.entries(steps)) {
		held.add(entry, 'reader');
		assert.deepEqual(covered(), expected, entry);
	}
});

test('a folder counts the files of each extension it holds, itself and below', () => {
	assert.deepEqual(
		Object.fromEntries(Entries.census(['a/b/x.lua', 'a/y.lua', 'a/Makefile', 'z.lua'])),
		{
			'a/b/*.lua': 1,
			'a/*.lua': 2
		}
	);
});

const tree = (folder, count) => Array.from({ length: count }, (_, at) => `${folder}/${at}.lua`);

test('three files in four make a folder, and the highest folder says the others', () => {
	const all = Entries.census([...tree('p/a', 4), ...tree('p/b', 4), 'p/b/Makefile']);
	const entries = (read) => Entries.readEntries(read, all);
	assert.deepEqual(entries(tree('p/a', 3)), ['p/a/*.lua']);
	assert.deepEqual(entries(tree('p/a', 2)), ['p/a/0.lua', 'p/a/1.lua']);
	assert.deepEqual(entries([...tree('p/a', 3), ...tree('p/b', 3)]), ['p/*.lua']);
	assert.deepEqual(entries(['p/b/Makefile', ...tree('p/a', 3)]), ['p/a/*.lua', 'p/b/Makefile']);
	assert.deepEqual(entries([]), []);
});

test('three files of one name, nearly all there are, are said once', () => {
	const named = Entries.byName([
		...tree('a', 1),
		...'abcd'.split('').map((at) => `${at}/m.json`),
		'a/n.json',
		'b/n.json'
	]);
	assert.deepEqual(named.get('m.json'), ['a/m.json', 'b/m.json', 'c/m.json', 'd/m.json']);
	const of = (...scans) => Entries.withNames(scans, named);
	assert.deepEqual(of('a/m.json', 'b/m.json', 'c/m.json', 'z.lua'), ['**/m.json', 'z.lua']);
	assert.deepEqual(of('a/m.json', 'b/m.json'), ['a/m.json', 'b/m.json']);
	assert.deepEqual(of('b/n.json', 'a/n.json'), ['a/n.json', 'b/n.json']);
	assert.deepEqual(of('a/m.json', 'b/m.json', 'c/*.json', 'd/*.json'), [
		'a/m.json',
		'b/m.json',
		'c/*.json',
		'd/*.json'
	]);
	assert.deepEqual(of('a/*.lua', 'b/*.lua', 'c/*.lua'), ['a/*.lua', 'b/*.lua', 'c/*.lua']);
	assert.deepEqual(of('x/gone.md', 'y/gone.md', 'z/gone.md'), ['**/gone.md']);
	const half = Entries.byName('abcdefgh'.split('').map((at) => `${at}/m.json`));
	const three = ['a/m.json', 'b/m.json', 'c/m.json'];
	assert.deepEqual(Entries.withNames(three, half), three);
});

test('a place is new when no file it holds was only moved there', () => {
	const tracked = ['a/x.lua', 'b/x.lua', 'b/y.lua', 'Makefile', 'c/x.toml'];
	assert.deepEqual(Entries.knownPlaces(tracked), ['a/*.lua', 'b/*.lua', 'c/*.toml']);
	const added = (...moved) => Entries.addedPlaces(tracked, ['a/*.lua'], new Set(moved));
	assert.deepEqual(added(), ['b/*.lua', 'c/*.toml']);
	assert.deepEqual(added('b/x.lua', 'c/x.toml'), ['b/*.lua']);
	assert.deepEqual(added('b/x.lua', 'b/y.lua', 'c/x.toml'), []);
});

test('a trace says the files a program read, and none it copied, wrote or listed', async () => {
	const program = (pid, name, args = `"${name}"`) =>
		`${pid} execve("/bin/${name}", [${args}], 0) = 0`;
	const open = (pid, file, flags = 'O_RDONLY') =>
		`${pid} openat(AT_FDCWD</r>, "f", ${flags}) = 3<${file}>`;
	const trace = [
		open(1, '/r/first.lua'),
		'+++ exited with 0 +++',
		program(1, 'node'),
		open(1, '/r/a.lua'),
		open(1, '/r/a.lua'),
		open(1, '/r/listed', 'O_RDONLY|O_DIRECTORY'),
		open(1, '/r/written', 'O_WRONLY'),
		open(1, '/rest/x.lua'),
		open(1, '/m/linked.lua'),
		'1 openat(AT_FDCWD</r>, "f", O_RDONLY) = -1 ENOENT',
		...['cp', 'tar', 'rsync', 'install', 'git'].flatMap((name, at) => [
			program(10 + at, name),
			open(10 + at, `/r/${name}.lua`)
		]),
		program(20, 'git', '"git", "grep", "x"'),
		open(20, '/r/grep.lua'),
		'1 openat(AT_FDCWD</r>, "cut", O_RDONLY <unfinished ...>',
		program(2, 'cat'),
		'4 execve("/bin/cp", ["cp"] <unfinished ...>',
		'4 <... execve resumed>, 0) = 0',
		open(4, '/r/copied.lua'),
		'1 <... openat resumed>) = 4</r/cut.lua>',
		'3 <... openat resumed>) = 4</r/lost.lua>',
		open(1, '/r/\\303\\251t\\303\\251.lua')
	];
	assert.deepEqual(await filesRead(trace, ['/r', '/m']), [
		'first.lua',
		'a.lua',
		'linked.lua',
		'grep.lua',
		'cut.lua',
		'été.lua'
	]);
});

test('the record has a line for each place and each check', () => {
	assert.equal(
		Entries.recordText({ description: 'd', known: ['a', 'b'], checks: { x: { s: 1 }, y: 2 } }),
		'{\n\t"description": "d",\n\t"known": [\n\t\t"a",\n\t\t"b"\n\t],\n\t"checks": {\n\t\t"x": {"s":1},\n\t\t"y": 2\n\t}\n}\n'
	);
});

test('a folder is said by its identifier where the repository gives one', () => {
	const read = ['src/one/a.py', 'src/one/b.py'];
	const shorten = (entry) => entry.replace('src', '{code}');
	const expand = (entry) => entry.replace('{code}', 'src');
	assert.deepEqual(Entries.readEntries(read, Entries.census(read), shorten), ['{code}/*.py']);
	assert.deepEqual(Entries.knownPlaces(read, shorten), ['{code}/one/*.py']);
	assert.deepEqual(Entries.addedPlaces(read, ['{code}/one/*.py'], new Set(), shorten), []);
	const files = ['src/a/m.json', 'src/b/m.json', 'src/c/m.json'];
	assert.deepEqual(Entries.withNames(files.map(shorten), Entries.byName(files), expand), [
		'**/m.json'
	]);
});

test('without identifiers an entry is its own path', () => {
	const held = new Entry.Coverage();
	held.add('src/*.py', 'reader');
	assert.deepEqual([...held.ownersOf('src/a.py')], ['reader']);
});
