// tools/test/mutation/tools/build/check-elf-glibc-ceiling.test.js

/**
 * ==============================================================================
 * MODULE: ELF glibc Ceiling Check Unit Tests
 * DESCRIPTION:
 * check-elf-glibc-ceiling.cjs on temporary trees of fake ELF files and fake
 * readelf output: the parsers, the ceiling boundary, the tree walk and the
 * command line.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';
import test from 'node:test';
import harness from './lib/linux-release-harness.cjs';

const require = createRequire(import.meta.url);
const repoPaths = require('#paths');
const { BUILD, ROOT, load, tmp } = harness;
const elf = require(path.join(BUILD, 'linux/check-elf-glibc-ceiling.cjs'));

const ELF = Buffer.from([0x7f, 0x45, 0x4c, 0x46, 2, 1]);
const LOADER = '/lib64/ld-linux-x86-64.so.2';

const needsOutput = (file, ...names) =>
	[
		"Version needs section '.gnu.version_r' contains 1 entry:",
		' Addr: 0x0  Offset: 0x0  Link: 1 (.dynstr)',
		`  000000: Version: 1  File: ${file}  Cnt: ${names.length}`,
		...names.map((name) => `  0x0010:   Name: ${name}  Flags: none  Version: 2`)
	].join('\n');

test('the published constants', () => {
	assert.equal(elf.GLIBC_CEILING, '2.35');
	assert.equal(elf.OLDEST_LTS_IMAGE, 'ubuntu:22.04');
	assert.equal(elf.STANDARD_INTERPRETER, LOADER);
});

test('the reserved C library and loader names', () => {
	for (const name of [
		'libc.so.6',
		'libm.so.6',
		'ld-linux-x86-64.so.2',
		'libnss_files.so.2',
		'libnss_compat2.so',
		'libnss_a_b.so.2.35',
		'libanl.so',
		'libanl.so.1',
		'libanl.so.12.3',
		'ld-musl-x86_64.so.1'
	])
		assert.equal(elf.isHostLibcFile(name), true, name);
	for (const name of [
		'libcurl.so.4',
		'xlibnss_files.so.2',
		'libnss_files.so.2x',
		'libnss_files.so.',
		'libnss_.so',
		'libnss_Files.so',
		'libnss_files.so.x',
		'xlibanl.so',
		'libanl.so.1x',
		'libanl.so.x',
		'xld-musl-x.so'
	])
		assert.equal(elf.isHostLibcFile(name), false, name);
});

test('versions are read from the needs section only', () => {
	const output = [
		'Version symbols section .gnu.version',
		'  File: ignored.so  Cnt: 1',
		'  Name: GLIBC_9.9  Flags: none',
		"Version needs section '.gnu.version_r' contains 2 entries:",
		'  000000: Version: 1  File: libc.so.6  Cnt: 2',
		'  0x0010:   Name: GLIBC_2.2.5  Flags: none  Version: 3',
		'  0x0020:   Name: GLIBC_2.34  Flags: none  Version: 2',
		'  000030: Version: 1  File: libm.so.6  Cnt: 1',
		'  0x0041:   Name: GLIBC_2.30  Flags: none',
		'see Version needs section later',
		"Version definition section '.gnu.version_d' contains 1 entry:",
		'  File: d.so  Cnt: 1',
		'  Name: LIBX_1  Flags: none',
		'see Version symbols section'
	].join('\n');
	assert.deepEqual(elf.parseVersionNeeds(output), [
		{ file: 'libc.so.6', name: 'GLIBC_2.2.5' },
		{ file: 'libc.so.6', name: 'GLIBC_2.34' },
		{ file: 'libm.so.6', name: 'GLIBC_2.30' }
	]);
	assert.deepEqual(elf.parseVersionNeeds('File: a  Cnt: 1\nName: X  Flags: none'), []);
});

test('a line merely quoting a needs heading keeps the current file', () => {
	const output = needsOutput('a.so', 'V1').replace(
		'\n  0x0010',
		'\nx Version needs section\n  0x0010'
	);
	assert.deepEqual(elf.parseVersionNeeds(output), [{ file: 'a.so', name: 'V1' }]);
});

test('the file of a previous section does not carry over', () => {
	const first = needsOutput('a.so', 'V1');
	const headerless = "Version needs section '.x'\n   0x1: Name: V2  Flags: none  ";
	assert.throws(() => elf.parseVersionNeeds(`${first}\n${headerless}`), {
		message: 'Version need without a file: 0x1: Name: V2  Flags: none'
	});
});

test('a symbols or definition section ends the needs section', () => {
	for (const heading of ['Version symbols section x', 'Version definition section x']) {
		const output = `${needsOutput('a.so', 'V1')}\n${heading}\nName: V2  Flags: none`;
		assert.deepEqual(elf.parseVersionNeeds(output), [{ file: 'a.so', name: 'V1' }], heading);
	}
	const inline = needsOutput('a.so', 'V1').replace('\n Addr', '\nx Version symbols section\n Addr');
	assert.equal(elf.parseVersionNeeds(inline).length, 1);
});

test('the ceiling admits up to 2.35 and refuses what it cannot prove', () => {
	for (const name of ['GLIBC_2.35', 'GLIBC_2.2.5', 'GLIBC_1.99', 'GLIBC_2.35.0', 'GCC_9.9', 'X'])
		assert.equal(elf.exceedsCeiling(name), false, name);
	for (const name of [
		'GLIBC_PRIVATE',
		'GLIBC_2.36',
		'GLIBC_3.0',
		'GLIBC_2.35.1',
		'GLIBC_10.1',
		'GLIBC_ABI_DT_RELR',
		'GLIBC_2.35x',
		'GLIBC_2.'
	])
		assert.equal(elf.exceedsCeiling(name), true, name);
	assert.equal(elf.exceedsCeiling('xGLIBC_9.9'), false);
	assert.equal(elf.exceedsCeiling('GLIBC_2.35.1', '2.35.1'), false);
	assert.equal(elf.exceedsCeiling('GLIBC_2.35.2', '2.35.1'), true);
	assert.equal(elf.exceedsCeiling('GLIBC_2.4', '3'), false);
	assert.equal(elf.exceedsCeiling('GLIBC_11.0', '12'), false);
	assert.equal(elf.exceedsCeiling('GLIBC_2.35.10', '2.35.20'), false);
	assert.equal(elf.exceedsCeiling('GLIBC_3.1', '3'), true);
});

test('only four magic bytes make an ELF file', (t) => {
	const dir = tmp(t, {
		elf: ELF,
		exact: ELF.subarray(0, 4),
		short: ELF.subarray(0, 3),
		text: 'ELF file',
		empty: ''
	});
	assert.equal(elf.isElf(path.join(dir, 'elf')), true);
	assert.equal(elf.isElf(path.join(dir, 'exact')), true);
	for (const name of ['short', 'text', 'empty'])
		assert.equal(elf.isElf(path.join(dir, name)), false, name);
});

test('the descriptor of an inspected file is closed', (t) => {
	const file = path.join(tmp(t, { elf: ELF }), 'elf');
	const open = [];
	const closed = [];
	const got = load('linux/check-elf-glibc-ceiling.cjs', {
		main: false,
		fakes: {
			'node:fs': {
				...fs,
				openSync: (...args) => (open.push(fs.openSync(...args)), open.at(-1)),
				closeSync: (fd) => (closed.push(fd), fs.closeSync(fd))
			}
		}
	});
	got.exports.isElf(file);
	assert.deepEqual(closed, open);
	assert.equal(closed.length, 1);
});

test('files are listed sorted, links only on request and never followed', (t) => {
	const dir = tmp(t, { 'b/z': '', 'b/a': '', c: '', 'a/x': '' });
	fs.symlinkSync(path.join(dir, 'b'), path.join(dir, 'link'));
	const under = (...names) => names.map((name) => path.join(dir, name));
	assert.deepEqual(elf.regularFiles([dir]), under('a/x', 'b/a', 'b/z', 'c'));
	assert.deepEqual(elf.regularFiles([dir], true), under('a/x', 'b/a', 'b/z', 'c', 'link'));
	const roots = under('c', 'a');
	assert.deepEqual(elf.regularFiles(roots), under('a/x', 'c'));
	assert.deepEqual(roots, under('c', 'a'));
});

test('the requested loader is read or refused', () => {
	const line = `      [Requesting program interpreter: ${LOADER}]`;
	assert.equal(elf.parseInterpreter(`Elf\n${line}  \nmore`), LOADER);
	assert.equal(elf.parseInterpreter('[Requesting program interpreter: /a b]'), '/a b');
	assert.equal(elf.parseInterpreter('nothing'), null);
	for (const bad of [
		'x [Requesting program interpreter: /l]',
		'[Requesting program interpreter: /l] x',
		'Requesting program interpreter: /l'
	])
		assert.throws(() => elf.parseInterpreter(bad), {
			message: 'readelf returned an unreadable program interpreter'
		});
});

test('a tree is checked file by file', (t) => {
	const dir = tmp(t, { 'bin/app': ELF, 'lib/libc.so.6': ELF, 'lib/ok.so': ELF, readme: 'text' });
	fs.symlinkSync('nowhere', path.join(dir, 'lib/ld-linux-x.so'));
	fs.symlinkSync('ok.so', path.join(dir, 'lib/alias.so'));
	const app = path.join(dir, 'bin/app');
	const ok = path.join(dir, 'lib/ok.so');
	const libc = path.join(dir, 'lib/libc.so.6');
	const asked = [];
	const result = elf.checkTree(
		[dir],
		(file) => (
			asked.push(file),
			file === app ? needsOutput('libc.so.6', 'GLIBC_2.38', 'GLIBC_2.2.5') : ''
		),
		(file) => (file === app ? '/nix/ld' : file === ok ? LOADER : null)
	);
	assert.deepEqual(result, {
		checked: [app, libc, ok],
		violations: [{ path: app, file: 'libc.so.6', name: 'GLIBC_2.38' }],
		loaders: [{ path: app, interpreter: '/nix/ld' }],
		bundledLibc: [path.join(dir, 'lib/ld-linux-x.so'), libc]
	});
	assert.deepEqual(asked, [app, libc, ok]);
	assert.deepEqual(elf.checkTree([dir], () => '').loaders, []);
});

/**
 * Runs the command line with a fake readelf.
 * @param {string[]} argv
 * @param {{versions?: string, headers?: string, data?: object}} [world]
 */
function cli(argv, { versions = '', headers = '', data, main = true } = {}) {
	const calls = [];
	const got = load('linux/check-elf-glibc-ceiling.cjs', {
		argv,
		main,
		fakes: {
			'node:child_process': {
				execFileSync: (...args) => (
					calls.push(args),
					args[1][0] === '--version-info' ? versions : headers
				)
			},
			'node:fs': data
				? {
						...fs,
						readFileSync: (file, encoding) =>
							String(file).endsWith('.json')
								? JSON.stringify(data)
								: fs.readFileSync(file, encoding)
					}
				: fs
		}
	});
	return { ...got, calls };
}

test('a recipient list without a glibc group stops the load', () => {
	assert.throws(() => cli([], { data: { groups: [{ id: 'other' }] }, main: false }), {
		message: 'the recipient list has no glibc group'
	});
});

test('the glibc group of the recipient list names the reserved files', () => {
	const data = {
		groups: [
			{ id: 'other', sonames: ['no.so'], prefixes: ['no-'] },
			{ id: 'glibc', sonames: ['only.so'], prefixes: ['pre-', 'second-'] }
		]
	};
	const { isHostLibcFile } = cli([], { data, main: false }).exports;
	assert.equal(isHostLibcFile('only.so'), true);
	assert.equal(isHostLibcFile('pre-x'), true);
	assert.equal(isHostLibcFile('second-x'), true);
	assert.equal(isHostLibcFile('x-pre-'), false);
	assert.equal(isHostLibcFile('no.so'), false);
});

test('the command without a root prints the usage', () => {
	const got = cli([]);
	assert.equal(got.proc.exitCode, 2);
	assert.deepEqual(got.err, [
		`Usage: node ${repoPaths.rel('tools.build', 'linux/check-elf-glibc-ceiling.cjs')} <file or directory>...`
	]);
	assert.deepEqual(got.calls, []);
});

test('a tree without ELF files fails', (t) => {
	const a = tmp(t);
	const b = tmp(t, { x: 'text' });
	const got = cli([a, b]);
	assert.equal(got.proc.exitCode, 1);
	assert.deepEqual(got.err, [`[ERR] No ELF file under ${a}, ${b}: nothing was checked.`]);
});

test('a clean tree passes, read by readelf in the C locale', (t) => {
	const dir = tmp(t, { app: ELF });
	const app = path.join(dir, 'app');
	const got = cli([dir], {
		versions: needsOutput('libc.so.6', 'GLIBC_2.35'),
		headers: `  [Requesting program interpreter: ${LOADER}]`
	});
	const options = {
		encoding: 'utf8',
		env: { ...process.env, LC_ALL: 'C' },
		maxBuffer: 64 * 1024 * 1024
	};
	assert.deepEqual(got.calls, [
		['readelf', ['--version-info', '--wide', app], options],
		['readelf', ['--program-headers', '--wide', app], options]
	]);
	assert.equal(got.proc.exitCode, 0);
	assert.deepEqual(got.err, []);
	assert.deepEqual(got.log, [
		'[OK] 1 ELF file(s) need at most GLIBC_2.35 (ubuntu:22.04), ask for the standard loader and bundle no libc.'
	]);
});

test('every kind of violation is printed with the summary', (t) => {
	const dir = tmp(t, { 'libm.so.6': ELF });
	const file = path.join(dir, 'libm.so.6');
	const got = cli([dir], {
		versions: needsOutput('libc.so.6', 'GLIBC_2.38'),
		headers: '[Requesting program interpreter: /ld]'
	});
	assert.equal(got.proc.exitCode, 1);
	assert.deepEqual(got.log, []);
	assert.deepEqual(got.err, [
		`[ERR] ${file} needs GLIBC_2.38 from libc.so.6 (ceiling GLIBC_2.35, ubuntu:22.04).`,
		`[ERR] ${file} requests the program loader /ld, not ${LOADER}: no glibc host (and no musl host, which cannot run this image) could start it.`,
		`[ERR] ${file} uses a reserved C library or loader name: the image uses the recipient's own, because a second glibc breaks the host GTK, GL and NSS modules.`,
		'[ERR] 1 glibc requirement(s) above 2.35, 1 foreign loader(s), 1 bundled libc file(s).'
	]);
});

test('each kind of violation alone fails the tree', (t) => {
	const app = tmp(t, { app: ELF });
	const libc = tmp(t, { 'libc.so.6': ELF });
	for (const [dir, world] of [
		[app, { versions: needsOutput('libc.so.6', 'GLIBC_2.36') }],
		[app, { headers: '[Requesting program interpreter: /ld]' }],
		[libc, {}]
	]) {
		const got = cli([dir], world);
		assert.equal(got.proc.exitCode, 1);
		assert.equal(got.err.length, 2);
	}
});

test('requiring the module runs no command', () => {
	assert.equal(cli([], { main: false }).proc.exitCode, undefined);
});
