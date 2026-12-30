// tools/test/mutation/tools/build/check-elf-needed-closure.test.js

/**
 * ==============================================================================
 * MODULE: ELF Needed-Library Closure Check Unit Tests
 * DESCRIPTION:
 * check-elf-needed-closure.cjs on temporary trees of fake ELF files and fake
 * readelf output: the parsers, the recipient and never-bundled policies, the
 * closure itself and the command line.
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
const { BUILD, load, tmp } = harness;
const closure = require(path.join(BUILD, 'linux/check-elf-needed-closure.cjs'));

const REASON = 'r'.repeat(40);

/** An ELF header of one byte order and type. */
function header({ order = 1, type = 3, length = 18 } = {}) {
	const bytes = Buffer.alloc(18);
	bytes.write('\x7fELF', 'latin1');
	bytes[4] = 2;
	bytes[5] = order;
	if (order === 2) bytes.writeUInt16BE(type, 16);
	else bytes.writeUInt16LE(type, 16);
	return bytes.subarray(0, length);
}

const dynamic = (needed, extra = '') =>
	needed.map((name) => ` 0x1 (NEEDED)   Shared library: [${name}]`).join('\n') + `\n${extra}`;

test('needed libraries and the soname are read from readelf', () => {
	const output = [
		'Dynamic section:',
		' 0x1 (NEEDED)             Shared library: [liba.so.1]  ',
		' 0x1 (NEEDED) Shared library: [libb.so]',
		' 0xe (SONAME)             Library soname: [libme.so.2] '
	].join('\n');
	assert.deepEqual(closure.parseDynamic(output), {
		needed: ['liba.so.1', 'libb.so'],
		soname: 'libme.so.2'
	});
	assert.deepEqual(closure.parseDynamic(' 0xe (SONAME) Library soname: [s]'), {
		needed: [],
		soname: 's'
	});
	assert.deepEqual(closure.parseDynamic(''), { needed: [], soname: null });
});

test('an unreadable needed or soname line is refused', () => {
	for (const line of ['(NEEDED) Shared library: []', '(NEEDED) Shared library: [a] x'])
		assert.throws(() => closure.parseDynamic(line), {
			message: 'unreadable ELF needed library'
		});
	for (const line of ['(SONAME) Library soname: []', '(SONAME) Library soname: [a] x'])
		assert.throws(() => closure.parseDynamic(line), { message: 'unreadable ELF soname' });
});

const data = (groups) => ({ version: 1, groups });
const group = (extra = {}) => ({ id: 'g', reason: REASON, ...extra });

test('recipient libraries are found by name or prefix', () => {
	const recipient = closure.recipientLibraries(
		data([
			group({ sonames: ['libx.so'], prefixes: ['ld-'] }),
			group({ id: 'h', sonames: ['liby.so'] }),
			group({ id: 'i' })
		])
	);
	assert.equal(recipient.groupOf('libx.so'), 'g');
	assert.equal(recipient.groupOf('liby.so'), 'h');
	assert.equal(recipient.groupOf('ld-2.so'), 'g');
	assert.equal(recipient.groupOf('x-ld-'), null);
	assert.equal(recipient.groupOf('libz.so'), null);
	assert.equal(recipient.has('libx.so'), true);
	assert.equal(recipient.has('libz.so'), false);
});

test('a recipient list of another shape is refused', () => {
	const message = 'recipient library list: version 1 and at least one group required';
	for (const bad of [
		null,
		undefined,
		{ version: 2, groups: [group()] },
		{ version: 1 },
		{ version: 1, groups: {} },
		data([])
	])
		assert.throws(() => closure.recipientLibraries(bad), { message });
});

test('a group needs an id and a reason of forty characters', () => {
	for (const extra of [{ id: 5 }, { reason: 5 }, { reason: 'r'.repeat(39) }]) {
		const bad = group(extra);
		assert.throws(() => closure.recipientLibraries(data([bad])), {
			message: `recipient library group ${bad.id}: an id and a reason (40+ characters) are required`
		});
	}
	const arrayReason = group({ reason: Array(40).fill('r') });
	assert.throws(() => closure.recipientLibraries(data([arrayReason])), /are required/);
});

test('names and prefixes are lists of non-empty strings, names unique', () => {
	for (const key of ['sonames', 'prefixes'])
		for (const value of ['abc', [''], [1], ['ok', '']])
			assert.throws(() => closure.recipientLibraries(data([group({ [key]: value })])), {
				message: `recipient library group g: ${key} must contain nonempty strings`
			});
	assert.throws(
		() =>
			closure.recipientLibraries(
				data([group({ sonames: ['a'] }), group({ id: 'h', sonames: ['a'] })])
			),
		{ message: 'recipient library a is listed twice' }
	);
});

const never = (extra = {}) => ({
	never_bundled: { reason: REASON, directories: ['lib/gio'], file_patterns: ['^a$'], ...extra }
});

test('the never-bundled policy is validated and compiled', () => {
	assert.deepEqual(closure.neverBundled(never()), {
		directories: ['lib/gio'],
		patterns: [/^a$/]
	});
	const message = 'recipient library list: a never_bundled policy with a reason is required';
	for (const bad of [
		null,
		{},
		never({ reason: 5 }),
		never({ reason: Array(40).fill('r') }),
		never({ reason: 'r'.repeat(39) }),
		never({ directories: 'x' }),
		never({ file_patterns: 'x' }),
		never({ directories: [] }),
		never({ file_patterns: [] }),
		never({ directories: [''] }),
		never({ file_patterns: [5] }),
		never({ directories: ['ok', 5] })
	])
		assert.throws(() => closure.neverBundled(bad), { message });
});

const NONE = { has: () => false };

test('forbidden directories, recipient names and patterns are listed sorted', (t) => {
	const dir = tmp(t, {
		'lib/gio/x': '',
		'usr/lib/gio/y': '',
		'usr/xlib/gio/keep': '',
		'usr/gschemas.compiled': '',
		'usr/libc.so.6': '',
		'usr/fine': ''
	});
	const found = closure.forbiddenEntries(
		[dir],
		{ directories: ['lib/gio'], patterns: [/never/, /^gschemas\.compiled$/] },
		{ has: (name) => name === 'libc.so.6' }
	);
	assert.deepEqual(
		found,
		['lib/gio', 'usr/gschemas.compiled', 'usr/lib/gio', 'usr/libc.so.6'].map((name) =>
			path.join(dir, name)
		)
	);
});

test('each root is scanned and a forbidden name on a directory does not count', (t) => {
	const one = tmp(t, { bad: '' });
	const two = tmp(t, { 'bad/inside': '', 'sub/bad': '' });
	const found = closure.forbiddenEntries(
		[one, two],
		{ directories: [], patterns: [/^bad$/] },
		NONE
	);
	assert.deepEqual(found, [path.join(one, 'bad'), path.join(two, 'sub/bad')].sort());
});

/**
 * The closure of a tree whose files declare their needs by name.
 * @param {string[]} roots
 * @param {Record<string, string>} outputs readelf output by base name.
 */
const run = (roots, outputs, recipient = NONE) =>
	closure.checkClosure(roots, (file) => outputs[path.basename(file)] ?? '', recipient);

test('a shared object or a link to one provides its name', (t) => {
	const dir = tmp(t, {
		'bin/app': header({ type: 2 }),
		'lib/libreal.so.1.0': header(),
		'lib/libbig.so': header({ order: 2 }),
		'lib/note.txt': 'libtext.so'
	});
	fs.symlinkSync('libreal.so.1.0', path.join(dir, 'lib/libreal.so.1'));
	fs.symlinkSync('note.txt', path.join(dir, 'lib/libtext.so'));
	fs.symlinkSync('missing', path.join(dir, 'lib/libgone.so'));
	fs.symlinkSync('libloop.so', path.join(dir, 'lib/libloop.so'));
	const app = path.join(dir, 'bin/app');
	const needed = [
		'libreal.so.1.0',
		'libreal.so.1',
		'libbig.so',
		'libtext.so',
		'libgone.so',
		'libloop.so',
		'libhost.so',
		'app'
	];
	const got = run([dir], { app: dynamic(needed) }, { has: (name) => name === 'libhost.so' });
	assert.deepEqual(got.checked, [
		app,
		path.join(dir, 'lib/libbig.so'),
		path.join(dir, 'lib/libreal.so.1.0')
	]);
	assert.deepEqual(
		got.violations,
		['libtext.so', 'libgone.so', 'libloop.so', 'app'].map((name) => ({ path: app, needed: name }))
	);
});

test('a PIE, an executable or a foreign header does not provide its name', (t) => {
	const files = {
		'pie.so': header(),
		'exec.so': header({ type: 2 }),
		'bigexec.so': header({ order: 2, type: 2 }),
		'order.so': header({ order: 3 }),
		'short.so': header({ length: 17 }),
		'pieflag.so': header(),
		'named.so': header(),
		app: header({ type: 2 })
	};
	const dir = tmp(t, files);
	const needed = Object.keys(files).filter((name) => name !== 'app');
	const got = run([dir], {
		app: dynamic(needed),
		'pie.so': ' 0x6ffffffb (FLAGS_1)            Flags: NOW PIE',
		'pieflag.so': ' (FLAGS_1) Flags: PIEX\n PIE',
		'named.so': ' (FLAGS_1) Flags: XPIE'
	});
	assert.deepEqual(got.violations.map((violation) => violation.needed).sort(), [
		'bigexec.so',
		'exec.so',
		'order.so',
		'pie.so',
		'short.so'
	]);
});

test('the byte order decides how the type is read', (t) => {
	const swapped = header();
	swapped[5] = 2;
	const dir = tmp(t, { 'swapped.so': swapped, app: header({ type: 2 }) });
	const got = run([dir], { app: dynamic(['swapped.so']) });
	assert.equal(got.violations.length, 1);
});

test('a header of unknown byte order provides nothing, whatever its bytes', (t) => {
	const unknown = header({ order: 2 });
	unknown[5] = 3;
	const dir = tmp(t, { 'unknown.so': unknown, app: header({ type: 2 }) });
	assert.equal(run([dir], { app: dynamic(['unknown.so']) }).violations.length, 1);
});

test('the descriptor of an inspected header is closed', (t) => {
	const dir = tmp(t, { 'a.so': header() });
	const open = [];
	const closed = [];
	const got = load('linux/check-elf-needed-closure.cjs', {
		main: false,
		fakes: {
			'node:fs': {
				...fs,
				openSync: (...args) => (open.push(fs.openSync(...args)), open.at(-1)),
				closeSync: (fd) => (closed.push(fd), fs.closeSync(fd))
			}
		}
	});
	got.exports.checkClosure([dir], () => '', NONE);
	assert.deepEqual(closed, open);
	assert.equal(closed.length, 1);
});

test('a link to a shared object outside the walked roots is followed safely', (t) => {
	const dir = tmp(t, { 'tree/lib.so': header(), 'tree/app': header({ type: 2 }), 'out/x': '' });
	const tree = path.join(dir, 'tree');
	fs.symlinkSync(path.join(dir, 'out/x'), path.join(tree, 'out.so'));
	const got = run([tree], { app: dynamic(['out.so', 'lib.so']) });
	assert.deepEqual(got.violations, [{ path: path.join(tree, 'app'), needed: 'out.so' }]);
});

test('an unexpected link failure is not swallowed', (t) => {
	const dir = tmp(t);
	fs.symlinkSync('x', path.join(dir, 'link'));
	const loaded = load('linux/check-elf-needed-closure.cjs', {
		main: false,
		fakes: {
			'node:fs': {
				...fs,
				realpathSync: () => {
					throw Object.assign(new Error('denied'), { code: 'EACCES' });
				}
			}
		}
	});
	assert.throws(() => loaded.exports.checkClosure([dir], () => '', NONE), { message: 'denied' });
});

const LIST = () => ({
	version: 1,
	groups: [group({ id: 'glibc', sonames: ['libc.so.6'], prefixes: [] })],
	never_bundled: never().never_bundled
});

/** Runs the command line with a fake readelf and recipient list. */
function cli(argv, output = '', main = true) {
	const calls = [];
	const got = load('linux/check-elf-needed-closure.cjs', {
		argv,
		main,
		fakes: {
			'node:child_process': { execFileSync: (...args) => (calls.push(args), output) },
			'node:fs': {
				...fs,
				readFileSync: (file, encoding) =>
					file === closure.RECIPIENT_LIBRARIES
						? JSON.stringify(LIST())
						: fs.readFileSync(file, encoding)
			}
		}
	});
	return { ...got, calls };
}

test('the recipient list is the shared one', () => {
	assert.equal(
		path.basename(closure.RECIPIENT_LIBRARIES),
		'linux_appimage_recipient_libraries.json'
	);
	const list = JSON.parse(fs.readFileSync(closure.RECIPIENT_LIBRARIES, 'utf8'));
	assert.ok(closure.recipientLibraries(list).has('libc.so.6'));
});

test('the command without a root prints the usage', () => {
	const got = cli([]);
	assert.equal(got.proc.exitCode, 2);
	assert.deepEqual(got.err, [
		`Usage: node ${repoPaths.rel('tools.build', 'linux/check-elf-needed-closure.cjs')} <file or directory>...`
	]);
});

test('a resolved tree passes, read by readelf in the C locale', (t) => {
	const dir = tmp(t, { app: header({ type: 2 }) });
	const got = cli([dir], dynamic(['libc.so.6']));
	assert.deepEqual(got.calls, [
		[
			'readelf',
			['--dynamic', '--wide', path.join(dir, 'app')],
			{ encoding: 'utf8', env: { ...process.env, LC_ALL: 'C' }, maxBuffer: 64 * 1024 * 1024 }
		]
	]);
	assert.equal(got.proc.exitCode, 0);
	assert.deepEqual(got.err, []);
	assert.deepEqual(got.log, [
		'[OK] 1 ELF file(s) resolve every needed library inside the image or on the recipient list.'
	]);
});

test('forbidden entries fail before any readelf', (t) => {
	const dir = tmp(t, { app: header(), a: '', 'libc.so.6': '' });
	const got = cli([dir]);
	assert.equal(got.proc.exitCode, 1);
	assert.deepEqual(
		got.err,
		['a', 'libc.so.6'].map(
			(name) =>
				`[ERR] ${path.join(dir, name)} loads into, or must match, the recipient's GLib and GTK: the image must not carry it.`
		)
	);
	assert.deepEqual(got.calls, []);
	assert.deepEqual(got.log, []);
});

test('a tree without ELF files fails', (t) => {
	const one = tmp(t);
	const two = tmp(t);
	const got = cli([one, two]);
	assert.equal(got.proc.exitCode, 1);
	assert.deepEqual(got.err, [`[ERR] No ELF file under ${one}, ${two}: nothing was checked.`]);
	assert.deepEqual(got.log, []);
});

test('each unbundled dependency is printed with a counted summary', (t) => {
	const dir = tmp(t, { app: header({ type: 2 }) });
	const app = path.join(dir, 'app');
	const listed = path.relative(process.cwd(), closure.RECIPIENT_LIBRARIES);
	for (const [needed, summary] of [
		[['libq.so'], '1 unbundled dependency'],
		[['libq.so', 'libr.so'], '2 unbundled dependencies']
	]) {
		const got = cli([dir], dynamic(needed));
		assert.equal(got.proc.exitCode, 1);
		assert.deepEqual(got.log, []);
		assert.deepEqual(got.err, [
			...needed.map(
				(name) =>
					`[ERR] ${app} needs ${name}, which the image does not carry and the recipient list does not document.`
			),
			`[ERR] ${summary}: stage the library, or document it in ${listed} with a reason.`
		]);
	}
});

test('requiring the module runs no command', () => {
	assert.equal(cli([], '', false).proc.exitCode, undefined);
});

test('a group without names or prefixes claims no library', () => {
	const recipient = closure.recipientLibraries(data([group()]));
	for (const name of ['SDL2.so', 'libx.so', 't.so']) assert.equal(recipient.has(name), false);
});
