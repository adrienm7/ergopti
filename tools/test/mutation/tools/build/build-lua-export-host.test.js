// tools/test/mutation/tools/build/build-lua-export-host.test.js

/**
 * ==============================================================================
 * MODULE: Lua Export Host Build Tests
 * DESCRIPTION:
 * The POSIX build script with a fake compiler and file system: the licence
 * notice comparison, the fingerprint, every command it runs in order, and every
 * refused argument, input and failed step.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import { createRequire } from 'node:module';
import test from 'node:test';

const require = createRequire(import.meta.url);
const repoPaths = require('#paths');
const { ExitError, fakeConsole, fakeProcess, load } = require('./lib/load-source.cjs');
const { fakeFs } = require('./lib/fake-tree.cjs');

const NAME = 'linux/build-lua-export-host.cjs';
const NATIVE = `/repo/${repoPaths.rel('ergoptia.windows')}/platform/script_native`;
const HOST_C = `${NATIVE}/ergopti_lua_export.c`;
const sha = (text) => crypto.createHash('sha256').update(text).digest('hex');
const ARCHIVE = 'archive bytes';
const FINGERPRINT = sha(`${sha(ARCHIVE)}\n${sha('host source')}\n`);
const WORDS_C = `${NATIVE}/words_host.c`;
const WORDS_FINGERPRINT = sha(`${sha(ARCHIVE)}\n${sha('words source')}\n`);
const WORDS_TEST = repoPaths.abs('tools.test', 'test-word-engine-host.cjs');
const LICENSE = 'Title\n\nCopyright X\n\npermission\n';
const LUA_H = '/*\n* Copyright X\n*\n* permission\n*/\n';
const PIN = {
	schema_version: 1,
	sha256: sha(ARCHIVE),
	lua_release: 'Lua 5.4.0',
	archive_root: 'lua-5.4.0',
	license_file: 'LICENSE',
	sources: ['lapi.c', 'x.c.c']
};

/**
 * Loads the script with a fake machine.
 * @param {object} [over] argv, pin, files, spawn, main.
 */
function host(over = {}) {
	const fs = fakeFs({
		[`${NATIVE}/ergopti_lua_export.pin.json`]: JSON.stringify(over.pin || PIN),
		[HOST_C]: 'host source',
		[WORDS_C]: 'words source',
		'/in/lua.tar.gz': ARCHIVE,
		'/repo/LICENSE': `${LICENSE}\n\n`,
		'/out/lua-5.4.0/src/lua.h': LUA_H,
		...over.files
	});
	// The out folder holds what tar "extracted": the emptiness check must not see it.
	const readdir = fs.readdirSync.bind(fs);
	fs.existsSync = ((exists) => (p) => (p === '/out' ? over.outExists === true : exists(p)))(
		fs.existsSync
	);
	fs.readdirSync = (p) => {
		if (p !== '/out') return readdir(p);
		if (over.outExists !== true) throw new Error('ENOENT /out');
		return over.outEntries || [];
	};
	const calls = [];
	const spawn = (command, args, options) => {
		calls.push([command, args, options]);
		const answer = over.spawn && over.spawn(command, args);
		if (answer) return answer;
		if (args[0] === '--identity') {
			const fingerprint = command === '/out/words_host' ? WORDS_FINGERPRINT : FINGERPRINT;
			return {
				status: 0,
				stdout: JSON.stringify(
					over.identity || { lua_release: PIN.lua_release, source_fingerprint: fingerprint }
				)
			};
		}
		if (command.endsWith('_test')) return { status: 0, stdout: 'self-test ok\n' };
		return { status: 0, stdout: command === '/fake/node' ? 'layout ok\n' : '' };
	};
	const console = fakeConsole();
	const process = fakeProcess({
		argv: over.argv || ['--archive', '/in/lua.tar.gz', '--out', '/out'],
		env: { KEEP: '1' }
	});
	const attempt = () =>
		load(NAME, {
			main: over.main !== false,
			console,
			process,
			modules: {
				'node:fs': fs,
				'node:child_process': { spawnSync: spawn },
				'../../lib/paths.cjs': { REPO_ROOT: '/repo', shared: () => '/repo/shared' }
			}
		});
	return { attempt, fs, calls, console, process };
}

/** Asserts the run exits 1 with exactly this reason. */
function refuses(over, reason) {
	const h = host(over);
	assert.throws(h.attempt, (error) => error instanceof ExitError && error.code === 1);
	assert.deepEqual(h.console.errors, [`build-lua-export-host: ${reason}`]);
	return h;
}

test('the notice must appear line by line in the header', () => {
	const { noticeMatches } = host({ main: false }).attempt().exports;
	assert.equal(noticeMatches(LUA_H, LICENSE.trimEnd()), true);
	assert.equal(noticeMatches('x\n*Copyright X  \n*\n*  \n', 'T\n\nCopyright X\n'), true);
	// A title line before the first blank one is not part of the notice.
	assert.equal(noticeMatches('* a\n* b', 'Heading\n\na\nb'), true);
	// Without a blank line the whole licence is the notice.
	assert.equal(noticeMatches('* a\n* b', 'a\nb'), true);
	assert.equal(noticeMatches('* b', 'a\nb'), false);
	assert.equal(noticeMatches('* a\n* c', 'T\n\na\nb'), false);
	assert.equal(noticeMatches('* a', 'T\n\na\nb'), false);
	assert.equal(noticeMatches('* a\n* x\n* b', 'T\n\na\n\nb'), false);
	assert.equal(noticeMatches('* a\n*\n* b', 'T\n\na\n\nb'), true);
	assert.equal(noticeMatches('* a\n* b', 'T\n\na\n\nb'), false);
	assert.equal(noticeMatches('* z', 'T\n\na'), false);
	// Only the comment star at the start of a line is stripped.
	assert.equal(noticeMatches('2 * 3', 'T\n\n2 3'), false);
	assert.equal(noticeMatches('2 * 3', 'T\n\n2 * 3'), true);
	assert.equal(noticeMatches('  a', 'T\n\na'), false);
});

test('the fingerprint covers the archive and host source hashes', () => {
	const { sourceFingerprint } = host({ main: false }).attempt().exports;
	assert.equal(sourceFingerprint({ sha256: sha(ARCHIVE) }), FINGERPRINT);
	assert.notEqual(sourceFingerprint({ sha256: sha('other') }), FINGERPRINT);
});

test('loading the script builds nothing', () => {
	const h = host({ main: false });
	h.attempt();
	assert.deepEqual(h.calls, []);
	assert.deepEqual(h.fs.ops, []);
});

test('the build runs tar, the compiler, both programs and the export test in order', () => {
	const h = host();
	h.attempt();
	const src = '/out/lua-5.4.0/src';
	const objects = ['/out/objects/lapi.o', '/out/objects/x.c.o'];
	const strict = ['-std=c99', '-O2', '-Wall', '-Wextra', '-Werror'];
	const define = `-DERGOPTI_LUA_EXPORT_FINGERPRINT=${FINGERPRINT}`;
	const compile = (source, object) => [
		'gcc',
		['-std=c99', '-O2', '-w', '-DLUA_USE_POSIX', '-c', `${src}/${source}`, '-o', object]
	];
	assert.deepEqual(
		h.calls.map(([command, args]) => [command, args]),
		[
			['tar', ['-xzf', '/in/lua.tar.gz', '-C', '/out']],
			compile('lapi.c', objects[0]),
			compile('x.c.c', objects[1]),
			[
				'gcc',
				[...strict, define, `-I${src}`, HOST_C, ...objects, '-lm', '-o', '/out/ergopti_lua_export']
			],
			[
				'gcc',
				[
					...strict,
					define,
					`-I${src}`,
					`-I${NATIVE}`,
					`${NATIVE}/ergopti_lua_export_test.c`,
					...objects,
					'-lm',
					'-o',
					'/out/ergopti_lua_export_test'
				]
			],
			['/out/ergopti_lua_export_test', ['/repo/shared', '/out/scratch']],
			['/out/ergopti_lua_export', ['--identity']],
			[
				'/fake/node',
				[repoPaths.expand('/repo/{tools.test}/test-layout-editor-target-exports.cjs')]
			],
			[
				'gcc',
				[
					...strict,
					`-DWORDS_HOST_FINGERPRINT=${WORDS_FINGERPRINT}`,
					`-I${src}`,
					WORDS_C,
					...objects,
					'-lm',
					'-o',
					'/out/words_host'
				]
			],
			['/out/words_host', ['--identity']],
			['/fake/node', [WORDS_TEST, '--host', '/out/words_host']]
		]
	);
	const exports = h.calls.findIndex(([command]) => command === '/fake/node');
	for (const [at, [, , options]] of h.calls.entries())
		if (at !== exports) assert.deepEqual(options, { encoding: 'utf8' });
	assert.deepEqual(h.calls[exports][2], {
		encoding: 'utf8',
		env: { KEEP: '1', ERGOPTI_LUA_EXPORT_HOST: '/out/ergopti_lua_export' }
	});
	assert.deepEqual(h.fs.ops, [
		['mkdir', '/out/objects', { recursive: true }],
		['mkdir', '/out/scratch', undefined]
	]);
	assert.deepEqual(h.process.out, ['self-test ok\n', 'layout ok\n', 'layout ok\n']);
	assert.deepEqual(h.console.logs, [
		`build-lua-export-host: /out/ergopti_lua_export (Lua 5.4.0, fingerprint ${FINGERPRINT})`,
		`build-lua-export-host: /out/words_host (Lua 5.4.0, fingerprint ${WORDS_FINGERPRINT})`
	]);
});

test('another compiler and an existing empty folder are accepted', () => {
	const h = host({
		argv: ['--cc', 'clang', '--out', '/out', '--archive', '/in/lua.tar.gz'],
		outExists: true
	});
	h.attempt();
	assert.equal(h.calls[1][0], 'clang');
});

test('arguments are required and need values', () => {
	refuses({ argv: ['--out', '/out'] }, '--archive is required');
	refuses({ argv: ['--archive', '/in/lua.tar.gz'] }, '--out is required');
	refuses({ argv: ['--archive'] }, '--archive needs a value');
	refuses({ argv: ['--archive', '--out', '/out'] }, '--archive needs a value');
	refuses({ argv: ['--archive', '/in/lua.tar.gz', '--out', '/out', '--cc'] }, '--cc needs a value');
});

test('a malformed pin, a wrong archive and a used folder are refused', () => {
	const good = PIN.sha256;
	for (const bad of [
		{ schema_version: 2 },
		{ sha256: good.slice(1) },
		{ sha256: `${good}0` },
		{ sha256: `0${good}` },
		{ sha256: 'A'.repeat(64) }
	])
		refuses({ pin: { ...PIN, ...bad } }, 'the pin is refused');
	refuses(
		{ files: { '/in/lua.tar.gz': 'tampered' } },
		'/in/lua.tar.gz is not the pinned Lua 5.4.0 archive'
	);
	const used = refuses({ outExists: true, outEntries: ['x'] }, '/out is not empty');
	assert.deepEqual(used.calls, []);
});

test('an archive without the committed notice stops before compiling', () => {
	const h = refuses(
		{ files: { '/out/lua-5.4.0/src/lua.h': '* other' } },
		'the archive lua.h does not carry the committed licence notice'
	);
	assert.equal(h.calls.length, 1);
});

test('a failed command reports its output', () => {
	refuses({ spawn: () => ({ error: new Error('ENOENT'), status: null }) }, 'tar: ENOENT');
	refuses(
		{ spawn: () => ({ status: 2, stdout: 'out;', stderr: 'err' }) },
		'tar -xzf /in/lua.tar.gz -C /out exited 2\nout;err'
	);
});

test('a built identity that differs is refused', () => {
	for (const identity of [
		{ lua_release: 'Lua 5.3', source_fingerprint: FINGERPRINT },
		{ lua_release: PIN.lua_release, source_fingerprint: 'no' }
	])
		refuses({ identity }, `the built identity is refused: ${JSON.stringify(identity)}`);
});

test('a built words host identity that differs is refused', () => {
	const other = { lua_release: PIN.lua_release, source_fingerprint: FINGERPRINT };
	refuses(
		{
			spawn: (command, args) =>
				command === '/out/words_host' && args[0] === '--identity'
					? { status: 0, stdout: JSON.stringify(other) }
					: null
		},
		`the built words host identity is refused: ${JSON.stringify(other)}`
	);
});
