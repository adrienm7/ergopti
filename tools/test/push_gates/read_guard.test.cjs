// tools/test/push_gates/read_guard.test.cjs

/**
 * ==============================================================================
 * MODULE: Guard Of The Files The JS Checks Read Units
 * DESCRIPTION:
 * A check that reads a file no selection runs it for is refused. These hold what is
 * watched, what is judged and what the refusal says.
 * ==============================================================================
 */

'use strict';

require('../lib/isolated-git-env.cjs').isolateProcessGitEnv();

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { test } = require('node:test');
const Scans = require('../lib/check-scans.cjs');
const Guard = require('../lib/read-guard.cjs');
const { REPO_ROOT } = require('../../lib/repo-paths.cjs');

const WATCH = path.join(__dirname, '..', 'lib', 'read-watch.cjs');
const PLANNER = require.resolve('../verify-change.cjs');
// Two tracked files that no script of this folder reads.
const HERE = 'package-lock.json';
const OTHER = '.node-version';

/** A folder that goes with its test. */
function folder(t) {
	const own = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'push-gates-guard-')));
	t.after(() => fs.rmSync(own, { recursive: true, force: true }));
	return own;
}

/** A planner whose selection is this one, for the guard that asks it late. */
function planner(t, select) {
	require.cache[PLANNER] = { id: PLANNER, loaded: true, exports: { changeCheckIds: select } };
	t.after(() => delete require.cache[PLANNER]);
}

test('the checkout is this one and the one whose packages it links', (t) => {
	const real = t.mock.method(fs, 'realpathSync', () => path.join('main', 'node_modules'));
	const exists = t.mock.method(fs, 'existsSync', () => true);
	assert.deepEqual(Guard.checkouts(), [REPO_ROOT, 'main']);
	assert.deepEqual(real.mock.calls[0].arguments, [path.join(REPO_ROOT, 'node_modules')]);
	exists.mock.mockImplementation(() => false);
	assert.deepEqual(Guard.checkouts(), [REPO_ROOT]);
});

test('a watched process keeps its own environment and options', () => {
	const posix = WATCH.split(path.sep).join('/');
	const environment = Guard.watchedEnvironment('here', { A: 'a', NODE_OPTIONS: '--no-warnings' });
	assert.deepEqual(environment, {
		A: 'a',
		ERGOPTI_READ_WATCH: 'here',
		ERGOPTI_READ_WATCH_ROOTS: Guard.checkouts().join(path.delimiter),
		NODE_OPTIONS: `--no-warnings --require "${posix}"`
	});
	assert.equal(Guard.watchedEnvironment('here', {}).NODE_OPTIONS, `--require "${posix}"`);
});

test('the lists of every process are read as one, the unfinished ones left out', (t) => {
	const own = folder(t);
	fs.writeFileSync(path.join(own, 'a.json'), '["x","y"]');
	fs.writeFileSync(path.join(own, 'b.json'), '["y","z"]');
	fs.writeFileSync(path.join(own, 'c'), '["half');
	assert.deepEqual(Guard.watchedReads(own).sort(), ['x', 'y', 'z']);
});

test('Git lists the tracked files, and the others when asked', () => {
	assert.ok(Guard.trackedFiles().has('package.json'));
	assert.equal(Guard.trackedFiles().has(''), false);
	assert.ok(Guard.trackedFiles(['--others', '--cached']).has('package.json'));
	assert.equal(Guard.trackedFiles(['--others']).has('package.json'), false);
	assert.equal(Guard.isRead('a/package.json'), false);
	assert.equal(Guard.isRead('a/package.jsonc'), true);
});

test('only the tracked files that would not run the check are omitted, the first five', () => {
	const files = ['own.cjs', 'package.json', 'untracked', 'known', 'a', 'b', 'c', 'd', 'e', 'f'];
	const asked = [];
	const omitted = (names) =>
		Guard.omittedReads({ id: 'x', args: ['own.cjs'] }, names, {
			tracked: new Set(files.filter((file) => file !== 'untracked')),
			selects: (check, file) => {
				asked.push([check.id, file]);
				return file === 'known';
			}
		});
	assert.deepEqual(omitted(files), ['a', 'b', 'c', 'd', 'e']);
	assert.deepEqual(asked[0], ['x', 'known']);
	assert.equal(asked.length, 6, 'the refusal needs no more');
	assert.deepEqual(omitted(['a']), ['a']);
	assert.deepEqual(omitted(['known']), []);
});

test('a guard judges on Linux alone, where the record is made', () => {
	assert.equal(Guard.createReadGuard('x', 'win32'), null);
	assert.equal(Guard.createReadGuard('x', 'darwin'), null);
	assert.equal(Guard.createReadGuard('x') === null, process.platform !== 'linux');
});

test('a check is refused for a read neither its record nor the planner knows', (t) => {
	const own = folder(t);
	t.mock.method(Scans, 'isRecordedRead', (id, file) => id === 'recorded' && file === HERE);
	const asked = [];
	planner(t, (files, changedText) => {
		asked.push([files, changedText()]);
		return new Set(['planned']);
	});
	const guard = Guard.createReadGuard(own, 'linux');
	/** What the guard says of a check that read these files. */
	const refused = (check, ...files) => {
		const environment = guard.environment(check);
		assert.equal(environment.ERGOPTI_READ_WATCH, path.join(own, 'reads', check.id));
		assert.equal(environment.PATH, process.env.PATH);
		fs.writeFileSync(path.join(environment.ERGOPTI_READ_WATCH, '1.json'), JSON.stringify(files));
		return guard.refusalOf(check);
	};
	const check = (id, rest = {}) => ({ id, args: [], ...rest });
	assert.equal(refused(check('recorded'), HERE), null);
	assert.deepEqual(asked, [], 'the record answers first');
	assert.equal(refused(check('planned'), HERE), null);
	assert.equal(
		refused(check('blind'), HERE, 'package.json', 'untracked/file', OTHER),
		[
			'blind read files whose change would not run it:',
			`  ${HERE}`,
			`  ${OTHER}`,
			'Its record of what it reads is incomplete. Run: npm run record:check-scans -- blind'
		].join('\n')
	);
	assert.deepEqual(asked, [
		[[HERE], ''],
		[[OTHER], '']
	]);
	assert.equal(refused(check('always', { always: true }), OTHER), null);
	assert.deepEqual(fs.readdirSync(path.join(own, 'reads')), ['always'], 'a judged list goes');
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
			...process.env,
			ERGOPTI_READ_WATCH: lists,
			ERGOPTI_READ_WATCH_ROOTS: ['/nowhere', root].join(path.delimiter),
			...environment
		}
	});
	assert.equal(done.status, 0, done.stderr);
	return { files: Guard.watchedReads(lists).sort(), lists, said: done.stdout };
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
	const { files } = watched(t, '0', { ERGOPTI_READ_WATCH_ROOTS: REPO_ROOT });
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
		ERGOPTI_READ_WATCH: path.join(os.tmpdir(), 'push-gates-absent', 'deep')
	});
	assert.deepEqual(files, []);
});

test('without a folder the watch changes nothing', (t) => {
	const own = folder(t);
	const environment = { ...process.env, ERGOPTI_READ_WATCH: '' };
	delete environment.ERGOPTI_READ_WATCH_ROOTS;
	const done = spawnSync(
		process.execPath,
		['--require', WATCH, '-e', "console.log(require('node:fs').readFileSync.name)"],
		{ cwd: own, encoding: 'utf8', env: environment }
	);
	assert.deepEqual([done.stdout, done.stderr], ['readFileSync\n', '']);
	assert.deepEqual(fs.readdirSync(own), []);
});
