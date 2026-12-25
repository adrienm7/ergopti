// tools/test/mutation/tools/deploy/fix-ahk-encoding.test.js

/**
 * ==============================================================================
 * MODULE: AHK Encoding Repair Tests
 * DESCRIPTION:
 * The BOM and line ending repair with a fake Git and file system: arguments,
 * path refusals, exact rewritten bytes, staging batches and messages.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import path from 'node:path';
import test from 'node:test';

import { REPO, load, tool, exitCode, fakeProcess, fakeConsole } from '../lib/load-source.js';

const BOM = '\xef\xbb\xbf';
const bytes = (text) => Buffer.from(text, 'latin1');
const ROOT = '/repo';

/**
 * A fake world.
 * @param {{files?: object, stats?: object, git?: function, platform?: string,
 *   main?: boolean, argv?: string[]}} [options] Files are keyed by path under /repo.
 */
function world({ files = {}, git, platform = 'linux', main = false, argv = [], stats = {} } = {}) {
	const content = new Map(Object.entries(files).map(([n, c]) => [`${ROOT}/${n}`, bytes(c)]));
	const calls = [];
	const writes = [];
	const console_ = fakeConsole();
	const fs = {
		lstatSync: (p) => {
			const kind = stats[p] || (content.has(p) ? 'file' : null);
			if (!kind) throw new Error(`ENOENT ${p}`);
			return { isSymbolicLink: () => kind === 'link', isFile: () => kind === 'file' };
		},
		readFileSync: (p) => content.get(p),
		writeFileSync: (p, data) => {
			writes.push([p, data.toString('latin1')]);
			content.set(p, data);
		}
	};
	const spawnSync = (command, args, options) => {
		calls.push([command, args, options]);
		const answer = git?.(args);
		if (answer) return answer;
		if (args[0] === 'rev-parse') return { status: 0, stdout: `${ROOT}\n` };
		return { status: 0, stdout: '' };
	};
	const load_ = () =>
		load(tool('deploy', 'fix-ahk-encoding.cjs'), {
			main,
			console: console_,
			process: fakeProcess({ platform, argv: ['node', 'f', ...argv] }),
			fakes: { fs, child_process: { spawnSync } }
		});
	return { load_, calls, writes, console_ };
}

const api = () => world().load_().exports;
const run = (argv, options) => {
	const w = world(options);
	const result = w.load_().exports.run(argv);
	return { ...w, result };
};

test('the arguments are parsed, the root defaulting to this checkout', () => {
	const { parseArgs } = api();
	assert.deepEqual(parseArgs(['--staged']), { root: REPO, staged: true, files: [] });
	assert.deepEqual(parseArgs(['a', '--root', 'sub', 'b']), {
		root: path.resolve('sub'),
		staged: false,
		files: ['a', 'b']
	});
	assert.deepEqual(parseArgs(['x', '--', '--staged', '-y']).files, ['x', '--staged', '-y']);
	assert.deepEqual(parseArgs(['-z']).files, ['-z']);
});

test('bad arguments are refused', () => {
	const { parseArgs } = api();
	const usage = 'usage: fix-ahk-encoding.cjs --staged [--root <repo>] | -- <file.ahk> [...]';
	for (const [argv, message] of [
		[['--root'], '--root requires a path'],
		[['--x'], 'unknown option: --x'],
		[['--staged', 'a'], '--staged cannot be combined with explicit files'],
		[[], usage],
		[['--'], usage]
	])
		assert.throws(() => parseArgs(argv), { message }, argv.join(' '));
});

test('a missing BOM and CRLF or CR endings are repaired byte for byte', () => {
	for (const [name, input, output, fixedBom, fixedLf] of [
		['plain', 'a\n', `${BOM}a\n`, true, false],
		['crlf', `${BOM}a\r\nb\rc\xe9\r\n`, `${BOM}a\nb\nc\xe9\n`, false, true],
		['both', 'a\r\n', `${BOM}a\n`, true, true],
		['empty', '', BOM, true, false],
		['short', '\xef\xbb', `${BOM}\xef\xbb`, true, false],
		['first', '\xee\xbb\xbfa', `${BOM}\xee\xbb\xbfa`, true, false],
		['second', '\xef\xba\xbfa', `${BOM}\xef\xba\xbfa`, true, false],
		['third', '\xef\xbb\xbea', `${BOM}\xef\xbb\xbea`, true, false],
		['ok', `${BOM}a\n`, null, false, false],
		['bare', BOM, null, false, false]
	]) {
		const w = world({ files: { f: input } });
		const file = { absolute: `${ROOT}/f`, relative: 'f' };
		const result = w.load_().exports.fixFile(file);
		assert.deepEqual(result, { ...file, fixedBom, fixedLf, changed: fixedBom || fixedLf }, name);
		assert.deepEqual(w.writes, output === null ? [] : [[`${ROOT}/f`, output]], name);
	}
});

test('only a regular .ahk file inside the repository is accepted', () => {
	const w = world({
		files: { 'a.ahk': '', 'D.AHK': '', '..b.ahk': '', 'c.txt': '' },
		stats: { [`${ROOT}/l.ahk`]: 'link', [`${ROOT}/d.ahk`]: 'dir' }
	});
	const { resolveSafeAhkFile } = w.load_().exports;
	assert.deepEqual(resolveSafeAhkFile(ROOT, 'a.ahk'), {
		absolute: `${ROOT}/a.ahk`,
		relative: 'a.ahk'
	});
	assert.equal(resolveSafeAhkFile(ROOT, 'D.AHK').relative, 'D.AHK');
	assert.equal(resolveSafeAhkFile(ROOT, '..b.ahk').relative, '..b.ahk');
	for (const out of ['', '.', '..', '../a.ahk', '/elsewhere/a.ahk'])
		assert.throws(() => resolveSafeAhkFile(ROOT, out), {
			message: `AHK path must stay inside the repository: ${out}`
		});
	assert.throws(() => resolveSafeAhkFile(ROOT, 'c.txt'), { message: 'not an AHK file: c.txt' });
	assert.throws(() => resolveSafeAhkFile(ROOT, 'no.ahk'), {
		message: `cannot inspect no.ahk: ENOENT ${ROOT}/no.ahk`
	});
	for (const name of ['l.ahk', 'd.ahk'])
		assert.throws(() => resolveSafeAhkFile(ROOT, name), {
			message: `AHK path must be a regular file: ${name}`
		});
});

test('the staged AHK files are the added, copied, modified or renamed ones', () => {
	const w = world({ git: () => ({ status: 0, stdout: 'a.ahk\0b.txt\0C.AHK\0d.ahk.bak\0' }) });
	assert.deepEqual(w.load_().exports.stagedAhkPaths(ROOT), ['a.ahk', 'C.AHK']);
	assert.deepEqual(w.calls, [
		[
			'git',
			['diff', '--cached', '--name-only', '-z', '--diff-filter=ACMR', '--'],
			{ cwd: ROOT, encoding: 'utf8' }
		]
	]);
});

test('a failing Git command names itself and the best diagnostic', () => {
	for (const [answer, diagnostic] of [
		[{ status: 1, stderr: ' E \n', stdout: 'O' }, 'E'],
		[{ status: 1, stderr: '', stdout: 'O\n' }, 'O'],
		[{ status: null, error: new Error('spawn failed') }, 'spawn failed'],
		[{ status: 0, error: new Error('late'), stdout: '' }, 'late'],
		[{ status: 2 }, 'unknown error']
	]) {
		const w = world({ git: () => answer });
		assert.throws(() => w.load_().exports.stagedAhkPaths(ROOT), {
			message: `git diff --cached --name-only -z --diff-filter=ACMR -- failed: ${diagnostic}`
		});
	}
});

test('partially staged files are refused by name', () => {
	const files = [{ relative: 'a' }, { relative: 'b' }, { relative: 'c' }];
	const w = world({ git: (args) => ({ status: args.at(-1) === 'b' ? 0 : 1 }) });
	assert.throws(() => w.load_().exports.assertNoUnstagedChanges(ROOT, files), {
		message:
			'refusing to rewrite partially staged AHK file(s); stage the remaining changes or ' +
			'unstage the file before retrying: a, c'
	});
	assert.deepEqual(w.calls[0], [
		'git',
		['diff', '--quiet', '--', 'a'],
		{ cwd: ROOT, encoding: 'utf8' }
	]);
	const clean = world();
	assert.doesNotThrow(() => clean.load_().exports.assertNoUnstagedChanges(ROOT, files));
});

test('a status Git cannot give is an error with its diagnostic', () => {
	for (const [answer, diagnostic] of [
		[{ status: 128, stderr: 'E\n', stdout: 'O' }, 'E'],
		[{ status: 128, stdout: ' O ' }, 'O'],
		[{ status: null, error: new Error('gone') }, 'gone'],
		[{ status: 0, error: new Error('late') }, 'late'],
		[{ status: 2 }, 'unknown error']
	]) {
		const w = world({ git: () => answer });
		assert.throws(() => w.load_().exports.assertNoUnstagedChanges(ROOT, [{ relative: 'a' }]), {
			message: `cannot inspect unstaged changes for a: ${diagnostic}`
		});
	}
});

test('explicit files are repaired once each, without any staging', () => {
	const r = run(['--root', ROOT, 'a.ahk', 'a.ahk', 'b.ahk', 'c.ahk'], {
		files: { 'a.ahk': 'x\r\n', 'b.ahk': `${BOM}y\n`, 'c.ahk': 'z\n' }
	});
	assert.equal(r.result.selected, 3);
	assert.deepEqual(
		r.result.results.map((f) => f.changed),
		[true, false, true]
	);
	assert.deepEqual(r.calls, [
		['git', ['rev-parse', '--show-toplevel'], { cwd: ROOT, encoding: 'utf8' }]
	]);
	assert.deepEqual(r.console_.out, [
		'  FIXED [BOM added, LF normalized]: a.ahk',
		'  FIXED [BOM added]: c.ahk',
		'Done. 2 file(s) got BOM, 1 file(s) got LF normalization, 1 already OK.'
	]);
});

test('staged files are checked, repaired and staged again in batches of 100', () => {
	const names = Array.from({ length: 101 }, (_, i) => `f${i}.ahk`);
	const files = Object.fromEntries(names.map((n) => [n, `${BOM}a\r`]));
	const r = run(['--staged', '--root', ROOT], {
		files,
		git: (args) => args[1] === '--cached' && { status: 0, stdout: `${names.join('\0')}\0` }
	});
	assert.equal(r.result.selected, 101);
	assert.equal(r.console_.out[0], '  FIXED [LF normalized]: f0.ahk');
	assert.equal(r.calls.filter((c) => c[1][1] === '--quiet').length, 101);
	assert.deepEqual(
		r.calls.filter((c) => c[1][0] === 'add').map((c) => c[1]),
		[
			['add', '--', ...names.slice(0, 100)],
			['add', '--', 'f100.ahk']
		]
	);
});

test('nothing staged prints nothing and adds nothing', () => {
	const r = run(['--staged', '--root', ROOT]);
	assert.deepEqual(r.result, { selected: 0, results: [] });
	assert.deepEqual(r.console_.lines, []);
	assert.equal(r.calls.length, 2);
});

test('explicit files are not checked for unstaged changes', () => {
	const r = run(['--root', ROOT, 'a.ahk'], {
		files: { 'a.ahk': '' },
		git: (args) => args[1] === '--quiet' && { status: 1 }
	});
	assert.equal(r.result.selected, 1);
});

test('--root must be the top level of the repository', () => {
	assert.throws(() => run(['--root', '/repo/sub', 'a.ahk']), {
		message: '--root must name a repository root: /repo'
	});
	const upper = { git: () => ({ status: 0, stdout: '/REPO\n' }) };
	assert.throws(() => run(['--root', ROOT, '--staged'], upper), /repository root/);
	// Windows paths compare without case.
	const w = world({
		platform: 'win32',
		git: (args) => args[0] === 'rev-parse' && { status: 0, stdout: '/REPO\n' }
	});
	assert.equal(w.load_().exports.run(['--root', ROOT, '--staged']).selected, 0);
	assert.equal(w.calls[1][2].cwd, '/REPO');
});

test('the command line reports an error and exits 1', () => {
	const w = world({ main: true, argv: ['--x'] });
	assert.equal(exitCode(w.load_), 1);
	assert.deepEqual(w.console_.err, ['fix-ahk-encoding: unknown option: --x']);
	const ok = world({ main: true, argv: ['--staged', '--root', ROOT] });
	assert.equal(exitCode(ok.load_), -1);
	assert.equal(ok.calls.length, 2);
	const idle = world({ argv: ['--x'] });
	assert.equal(exitCode(idle.load_), -1);
	assert.deepEqual(idle.console_.lines, []);
});

test('exactly one batch adds once, and reported paths use forward slashes', () => {
	const names = Array.from({ length: 100 }, (_, i) => `f${i}.ahk`);
	const r = run(['--staged', '--root', ROOT], {
		files: Object.fromEntries(names.map((n) => [n, ''])),
		git: (args) => args[1] === '--cached' && { status: 0, stdout: `${names.join('\0')}\0` }
	});
	assert.equal(r.calls.filter((c) => c[1][0] === 'add').length, 1);
	const w = world({ files: { 'a\\b.ahk': '' } });
	assert.equal(w.load_().exports.resolveSafeAhkFile(ROOT, 'a\\b.ahk').relative, 'a/b.ahk');
});
