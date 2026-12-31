// tests/read_watch.test.cjs

/**
 * ==============================================================================
 * TEST MODULE: Files The Node Processes Of A Check Read
 * DESCRIPTION:
 * A file read through any way Node opens one is noted, and the watch changes nothing
 * for the process it watches.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { test } = require('node:test');
const { temporaryPrefix } = require('../src/identity.cjs');
const {
	FOLDER_VARIABLE,
	ROOTS_VARIABLE,
	watchedEnvironment,
	watchedReads
} = require('../src/watch.cjs');
const { temporaryFolder } = require('./helpers/temporary_folder.cjs');

const TOOL = path.join(__dirname, '..');
const WATCH = path.join(TOOL, 'src', 'read_watch.cjs');

const folder = (t) => temporaryFolder(t, 'watch');

/**
 * This process's environment without the watch of a suite that runs this test. Two watches
 * in one process write two lists, or one when they end in the same millisecond.
 */
function unwatched() {
	const { NODE_OPTIONS: _outer, ...environment } = process.env;
	return environment;
}

test('a watched process keeps its own environment and options', () => {
	const posix = WATCH.split(path.sep).join('/');
	const environment = watchedEnvironment('here', ['one', 'two'], {
		A: 'a',
		NODE_OPTIONS: '--no-warnings'
	});
	assert.deepEqual(environment, {
		A: 'a',
		[FOLDER_VARIABLE]: 'here',
		[ROOTS_VARIABLE]: ['one', 'two'].join(path.delimiter),
		NODE_OPTIONS: `--no-warnings --require "${posix}"`
	});
	assert.equal(watchedEnvironment('here', ['one', 'two'], {}).NODE_OPTIONS, `--require "${posix}"`);
});

test('the lists of every process are read as one, the unfinished ones left out', (t) => {
	const own = folder(t);
	fs.writeFileSync(path.join(own, 'a.json'), '["x","y"]');
	fs.writeFileSync(path.join(own, 'b.json'), '["y","z"]');
	fs.writeFileSync(path.join(own, 'c'), '["half');
	assert.deepEqual(watchedReads(own).sort(), ['x', 'y', 'z']);
});

/** Runs a script under the watch and answers what it noted. */
function watched(t, script, environment = {}) {
	const own = folder(t);
	const lists = path.join(own, 'lists');
	fs.mkdirSync(lists);
	const root = path.join(own, 'repository');
	const names = [...'abcdefh', 'text', 'written', 'deep/g', 'own.cjs', 'cached.cjs'];
	fs.mkdirSync(path.join(root, 'deep'), { recursive: true });
	for (const name of names) fs.writeFileSync(path.join(root, name), 'module.exports = 1;');
	fs.writeFileSync(path.join(own, 'outside'), '');
	const done = spawnSync(process.execPath, ['--require', WATCH, '-e', script], {
		cwd: root,
		encoding: 'utf8',
		env: {
			...unwatched(),
			[FOLDER_VARIABLE]: lists,
			[ROOTS_VARIABLE]: ['/nowhere', root].join(path.delimiter),
			...environment
		}
	});
	assert.equal(done.status, 0, done.stderr);
	return { files: watchedReads(lists).sort(), lists, said: done.stdout };
}

test('every way Node reads a file is noted, by its path in the repository', (t) => {
	const { files, lists, said } = watched(
		t,
		`const fs = require('node:fs'); const { pathToFileURL } = require('node:url');
		console.log(String(fs.readFileSync('a')));
		fs.readFileSync('text', 'utf8');
		fs.readFile('b', () => {});
		fs.open('h', (error, file) => fs.closeSync(file));
		fs.promises.open('made', 'w').then((file) => file.close());
		require.cache[require('node:path').resolve('cached.cjs')] = { loaded: true };
		fs.createReadStream('c').resume();
		fs.closeSync(fs.openSync('d'));
		fs.open('e', 'r', (error, file) => fs.closeSync(file));
		fs.promises.readFile(pathToFileURL('deep/g'));
		fs.promises.open('f', fs.constants.O_RDONLY).then((file) => file.close());
		require('./own.cjs');
		fs.readFileSync('../outside');
		fs.closeSync(fs.openSync('written', 'a'));
		const bytes = fs.openSync('/dev/null' && 'written', 'r+'); fs.readFileSync(bytes); fs.closeSync(bytes);
		try { fs.readFileSync(new URL('https://example.invalid/a')); } catch (error) { console.log(error.code); }`
	);
	assert.deepEqual(files, [
		...['a', 'b', 'c', 'cached.cjs', 'd', 'deep/g', 'e', 'f', 'h', 'own.cjs', 'text']
	]);
	assert.match(said, /^module\.exports = 1;\nERR_INVALID_URL_SCHEME\n$/, 'no call is changed');
	const [name, ...more] = fs.readdirSync(lists);
	assert.deepEqual(more, []);
	assert.match(name, /^\d+-\d+\.json$/);
	if (process.platform !== 'win32')
		assert.equal(fs.statSync(path.join(lists, name)).mode & 0o777, 0o600);
});

test('the watch does not count itself', (t) => {
	const { files } = watched(t, '0', { [ROOTS_VARIABLE]: TOOL });
	assert.deepEqual(files, []);
});

test('a check that closes its umask or moves to another folder is still noted', (t) => {
	const { files } = watched(
		t,
		`process.umask(0o777); process.chdir('deep'); require('node:fs').readFileSync('g');`
	);
	assert.deepEqual(files, ['deep/g']);
});

test('a list that cannot be written changes nothing for the process', (t) => {
	const { files } = watched(t, `require('node:fs').readFileSync('a');`, {
		[FOLDER_VARIABLE]: path.join(os.tmpdir(), temporaryPrefix('absent'), 'deep')
	});
	assert.deepEqual(files, []);
});

test('without a folder the watch changes nothing', (t) => {
	const own = folder(t);
	const environment = { ...process.env, [FOLDER_VARIABLE]: '' };
	delete environment[ROOTS_VARIABLE];
	const done = spawnSync(
		process.execPath,
		['--require', WATCH, '-e', "console.log(require('node:fs').readFileSync.name)"],
		{ cwd: own, encoding: 'utf8', env: environment }
	);
	assert.deepEqual([done.stdout, done.stderr], ['readFileSync\n', '']);
	assert.deepEqual(fs.readdirSync(own), []);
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
		const child = spawnSync(process.execPath, ['-e', script], {
			cwd: root,
			env: watchedEnvironment(lists, [root, TOOL], unwatched()),
			encoding: 'utf8'
		});
		assert.equal(child.status, 0, child.stderr);
		assert.deepEqual(watchedReads(lists).sort(), ['loaded.cjs', 'opened', 'promised', 'sync']);
	} finally {
		fs.rmSync(root, { recursive: true, force: true });
	}
});
