// tests/reads.test.cjs

/**
 * ==============================================================================
 * TEST MODULE: Files A Check Read
 * DESCRIPTION:
 * A file read by any program, through each way Node opens one, reaches the entry of
 * its check, and the entry covers the files that will join its folders.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { test } = require('node:test');
const { Coverage, everywhere } = require('../src/coverage.cjs');
const { temporaryPrefix } = require('../src/identity.cjs');
const Entries = require('../src/record_entries.cjs');
const { filesRead } = require('../src/strace_reads.cjs');
const { watchedEnvironment, watchedReads } = require('../src/watch.cjs');

const TREE = ['a', 'b', 'c', 'd'].flatMap((name) => [`src/one/${name}.py`, `src/two/${name}.py`]);
const owners = (entries, file, expand) => {
	const coverage = new Coverage(expand);
	for (const entry of entries) coverage.add(entry, 'reader');
	return coverage.ownersOf(file) !== null;
};

test('an entry covers a file, a folder with all below it, or a name', () => {
	assert.ok(owners(['src/a.py'], 'src/a.py'));
	assert.ok(!owners(['src/a.py'], 'src/b.py'));
	assert.ok(owners(['src/*.py'], 'src/deep/new.py'));
	assert.ok(!owners(['src/*.py'], 'src/new.txt'));
	assert.ok(owners(['*.md'], 'NEW.md'));
	assert.ok(!owners(['*.md'], 'docs/NEW.md'), 'the root alone');
	assert.ok(owners([everywhere('module.json')], 'any/where/module.json'));
	assert.ok(owners(['{code}/*.py'], 'src/new.py', (entry) => entry.replace('{code}', 'src')));
});

test('a folder read for the most part stands for its files', () => {
	const all = Entries.census(TREE);
	assert.deepEqual(Entries.readEntries(TREE, all), ['src/*.py']);
	assert.deepEqual(Entries.readEntries(TREE.slice(0, 1), all), ['src/one/a.py']);
	const one = TREE.filter((file) => file.includes('/one/'));
	assert.deepEqual(Entries.readEntries(one.slice(0, 3), all), ['src/one/*.py']);
	assert.deepEqual(Entries.readEntries(one.slice(0, 2), all), one.slice(0, 2));
	assert.deepEqual(
		Entries.readEntries(one, all, (entry) => entry.replace('src', '{code}')),
		['{code}/one/*.py']
	);
});

test('the files of one name are said once when nearly all were read', () => {
	const modules = ['a', 'b', 'c', 'd'].map((name) => `${name}/module.json`);
	const named = Entries.byName(modules);
	assert.deepEqual(Entries.withNames(modules.slice(1), named), ['**/module.json']);
	assert.deepEqual(Entries.withNames(modules.slice(2), named), modules.slice(2));
});

test('a folder is new when it holds a file that did not only move', () => {
	const files = ['src/a.py', 'src/new/b.py'];
	assert.deepEqual(Entries.addedPlaces(files, ['src/*.py'], new Set()), ['src/new/*.py']);
	assert.deepEqual(Entries.addedPlaces(files, ['src/*.py'], new Set(['src/new/b.py'])), []);
});

test('the record is JSON with one line for each check', () => {
	const record = { description: 'd', known: ['./*.md'], checks: { a: { scans: [] }, b: {} } };
	const text = Entries.recordText(record);
	assert.deepEqual(JSON.parse(text), record);
	assert.ok(text.split('\n').includes('\t\t"a": {"scans":[]},'));
});

test('a trace gives the reads of any program, never copies, writes or listings', async () => {
	const open = (pid, name, flags = 'O_RDONLY') =>
		`${pid}  openat(AT_FDCWD</r>, "${name}", ${flags}) = 3</r/${name}>`;
	const files = await filesRead(
		[
			'7  execve("/usr/bin/python3", ["python3"], 0x7f) = 0',
			open(7, 'a.py'),
			open(7, 'R\\303\\251.txt'),
			open(7, 'src', 'O_RDONLY|O_DIRECTORY'),
			open(7, 'out.txt', 'O_WRONLY|O_CREAT'),
			'8  execve("/usr/bin/cp", ["cp"], 0x7f) = 0',
			open(8, 'copied.py'),
			'7  openat(AT_FDCWD</r>, "cut.py", O_RDONLY <unfinished ...>',
			'7  <... openat resumed>) = 4</r/cut.py>',
			'7  openat(AT_FDCWD</r>, "/etc/hosts", O_RDONLY) = 4</etc/hosts>'
		],
		['/r']
	);
	assert.deepEqual(files, ['a.py', 'Ré.txt', 'cut.py']);
});

test('a watched run lists what Node and its Node children read, not the tool itself', () => {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), temporaryPrefix('watch')));
	try {
		const lists = path.join(root, 'lists');
		fs.mkdirSync(lists);
		for (const name of ['sync', 'opened', 'promised']) fs.writeFileSync(path.join(root, name), '');
		fs.writeFileSync(path.join(root, 'loaded.cjs'), '');
		const script = `
			const fs = require('node:fs');
			fs.readFileSync('sync');
			fs.closeSync(fs.openSync('opened', 'r'));
			fs.closeSync(fs.openSync('written', 'w'));
			fs.promises.readFile('promised');
			require('node:child_process').spawnSync(process.execPath, ['-e', "require('./loaded.cjs')"]);`;
		// The tool's folder is a root too: its own modules must stay out all the same.
		const tool = path.join(__dirname, '..');
		const child = spawnSync(process.execPath, ['-e', script], {
			cwd: root,
			env: watchedEnvironment(lists, [root, tool]),
			encoding: 'utf8'
		});
		assert.equal(child.status, 0, child.stderr);
		assert.deepEqual(watchedReads(lists).sort(), ['loaded.cjs', 'opened', 'promised', 'sync']);
	} finally {
		fs.rmSync(root, { recursive: true, force: true });
	}
});
