// tools/test/mutation/tools/build/macos-release-archives.test.js

/**
 * ==============================================================================
 * MODULE: macOS Release Archives Mutation Suite
 * DESCRIPTION:
 * Pins the declared bindings, the native argument lists, the verification
 * refusals and the exclusive publication of createArchives in
 * macos-release-archives.cjs, with fake native tools.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import childProcess from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import { APP, put, refuses, require, source, temporary } from './lib/macos-release.js';

const { fakeTool } = require('./fake-native.cjs');
const spawned = [];
let spawnAnswer = null;
childProcess.spawnSync = (...args) => {
	spawned.push(args);
	return spawnAnswer(...args);
};
const { EXTREME_XZ, resolveArchives, createArchives } = require(
	source('macos/release/macos-release-archives.cjs')
);

const defaults = (names = ['App.app.tar.xz', 'App.app.zip']) => ({
	release_assets: { x: names[0], z: names[1] },
	release_install: {
		macos_archives: [
			{ asset_key: 'x', format: 'tar.xz' },
			{ asset_key: 'z', format: 'zip' }
		]
	}
});

/** A bundle, an empty output folder and a recording fake executor. */
function setup(t, hook = () => undefined) {
	const work = temporary(t);
	const app = path.join(work, 'App.app');
	put(path.join(app, 'Contents', 'b'), 'bee');
	put(path.join(app, 'Contents', 'a'), 'ay');
	fs.symlinkSync('a', path.join(app, 'Contents', 'link'));
	// Fixed modes: the mode changes below must differ under any umask.
	fs.chmodSync(path.join(app, 'Contents'), 0o755);
	fs.chmodSync(path.join(app, 'Contents', 'a'), 0o644);
	const out = path.join(work, 'out');
	fs.mkdirSync(out);
	const calls = [];
	const execute = (executable, args, cwd) => {
		calls.push([executable, args, cwd]);
		const answer = hook(executable, args, 'before');
		if (answer) return answer;
		const result = fakeTool(executable, args);
		return hook(executable, args, 'after') ?? result;
	};
	const build = (options = {}) =>
		createArchives(app, out, { defaults: defaults(), execute, ...options });
	return { work, app, out, calls, execute, build };
}

const isExtract = (args) => args[0] === '-x' || args[0] === '-xJpf';
const isCreate = (args) => args[0] === '-c' || args[0] === '-cf';

// ===== Bindings =====

test('bindings resolve in declared order', () => {
	assert.deepEqual(resolveArchives(defaults()), [
		{ name: 'App.app.tar.xz', format: 'tar.xz' },
		{ name: 'App.app.zip', format: 'zip' }
	]);
	assert.deepEqual(resolveArchives(defaults(['A-b_1.tar.xz', 'z.zip'])), [
		{ name: 'A-b_1.tar.xz', format: 'tar.xz' },
		{ name: 'z.zip', format: 'zip' }
	]);
});

test('anything but a dense nonempty array of bindings is refused', () => {
	const message = 'The macOS producer requires a nonempty declared archive array.';
	const one = { asset_key: 'z', format: 'zip' };
	const holed = [undefined, one];
	delete holed[0];
	holed.extra = one;
	const trailing = [one, undefined];
	delete trailing[1];
	trailing.extra = one;
	for (const macos_archives of [
		undefined,
		{ 0: one, length: 1 },
		[],
		Object.assign([one], { extra: one }),
		new Array(2),
		holed,
		trailing
	])
		refuses(() => resolveArchives({ release_install: { macos_archives } }), message);
	refuses(() => resolveArchives(undefined), message);
	refuses(() => resolveArchives({}), message);
});

test('each invalid binding is refused', () => {
	const message = 'The declared macOS archive binding is invalid.';
	const only = (binding, name) => ({
		release_assets: { k: name },
		release_install: { macos_archives: [binding] }
	});
	const zip = { asset_key: 'k', format: 'zip' };
	for (const value of [
		only(null, 'a.zip'),
		only({ asset_key: 'k', format: 'dmg' }, 'a.dmg'),
		only(zip, undefined),
		only(zip, ['a.zip']),
		only(zip, '!a.zip'),
		only(zip, 'a!.zip'),
		only(zip, 'dir/a.zip'),
		only(zip, 'a.tar.xz'),
		{ release_install: { macos_archives: [zip] } },
		{
			release_assets: { k: 'a.zip', l: 'b.zip' },
			release_install: { macos_archives: [zip, { asset_key: 'l', format: 'zip' }] }
		}
	])
		refuses(() => resolveArchives(value), message);
});

// ===== Production =====

test('both archives are built, verified and linked with exact native arguments', (t) => {
	const { work, app, out, calls, build } = setup(t);
	const result = build();
	assert.deepEqual(result, [
		{ name: 'App.app.tar.xz', format: 'tar.xz', path: path.join(out, 'App.app.tar.xz') },
		{ name: 'App.app.zip', format: 'zip', path: path.join(out, 'App.app.zip') }
	]);
	const owned = path.dirname(calls[2][1][1]);
	assert.equal(path.dirname(owned), out);
	assert.match(path.basename(owned), /^\.release-archives-/);
	const txz = path.join(owned, 'App.app.tar.xz');
	const zip = path.join(owned, 'App.app.zip');
	const check = (format) => [
		'/usr/bin/codesign',
		[
			'--verify',
			'--deep',
			'--strict',
			'-R',
			'=anchor test',
			path.join(owned, `verify-${format}`, 'App.app')
		],
		out
	];
	assert.deepEqual(calls, [
		['/usr/bin/codesign', ['--verify', '--deep', '--strict', app], out],
		['/usr/bin/codesign', ['-d', '-r-', app], out],
		[
			'/usr/bin/tar',
			['-cf', txz, '--use-compress-program', EXTREME_XZ, '-C', work, '--', 'App.app'],
			out
		],
		['/usr/bin/tar', ['-xJpf', txz, '-C', path.join(owned, 'verify-tar.xz')], out],
		check('tar.xz'),
		[
			'/usr/bin/ditto',
			['-c', '-k', '--sequesterRsrc', '--keepParent', '--zlibCompressionLevel', '9', app, zip],
			out
		],
		['/usr/bin/ditto', ['-x', '-k', zip, path.join(owned, 'verify-zip')], out],
		check('zip')
	]);
	assert.deepEqual(fs.readdirSync(out).sort(), ['App.app.tar.xz', 'App.app.zip']);
	assert.equal(fs.readFileSync(result[1].path, 'utf8'), `ditto\n${app}`);
});

test('the shared defaults are read when none are given', (t) => {
	const work = temporary(t);
	const app = path.join(work, `${APP}.app`);
	put(path.join(app, 'f'), 'x');
	const out = path.join(work, 'out');
	fs.mkdirSync(out);
	const made = createArchives(app, out, { execute: fakeTool });
	assert.deepEqual(
		made.map((archive) => archive.name),
		[`${APP}.app.tar.xz`, `${APP}.app.zip`]
	);
});

test('roots must be absolute physical directories', (t) => {
	const { work, app, out, execute, calls } = setup(t);
	const run = (a, o) => () => createArchives(a, o, { defaults: defaults(), execute });
	const file = put(path.join(work, 'file'), 'x');
	const link = path.join(work, 'link');
	fs.symlinkSync(out, link);
	for (const value of ['relative', 4, ['/a']]) {
		refuses(run(value, out), 'An absolute directory is required.');
		refuses(run(app, value), 'An absolute directory is required.');
	}
	refuses(run(file, out), 'A physical directory is required.');
	refuses(run(app, link), 'A physical directory is required.');
	const stat = fs.lstatSync;
	fs.lstatSync = (target, ...rest) =>
		target === out
			? { isDirectory: () => true, isSymbolicLink: () => true }
			: stat(target, ...rest);
	t.after(() => (fs.lstatSync = stat));
	refuses(run(app, out), 'A physical directory is required.');
	assert.equal(calls.length, 0);
});

test('the bundle must be the declared .app for every archive', (t) => {
	const { work, app, out, execute, calls } = setup(t);
	const message = 'The archive source must match the declared application bundle.';
	const plain = path.join(work, 'Thing');
	fs.mkdirSync(plain);
	refuses(
		() =>
			createArchives(plain, out, {
				defaults: defaults(['Thing.tar.xz', 'Thing.zip']),
				execute
			}),
		message
	);
	refuses(
		() =>
			createArchives(app, out, {
				defaults: defaults(['App.app.tar.xz', 'Other.app.zip']),
				execute
			}),
		message
	);
	assert.equal(calls.length, 0);
});

test('an existing output, even a dangling link, is refused before any tool runs', (t) => {
	const { out, calls, build } = setup(t);
	const target = path.join(out, 'App.app.zip');
	fs.symlinkSync('/nonexistent-target', target);
	refuses(build, 'A release archive output already exists.');
	fs.unlinkSync(target);
	fs.writeFileSync(target, 'x');
	refuses(build, 'A release archive output already exists.');
	assert.equal(calls.length, 0);
	const stat = fs.lstatSync;
	fs.lstatSync = (file, ...rest) => {
		if (file === target) throw Object.assign(new Error('denied'), { code: 'EACCES' });
		return stat(file, ...rest);
	};
	t.after(() => (fs.lstatSync = stat));
	refuses(build, 'denied');
});

test('one unique, nonempty designated requirement is required', (t) => {
	const message = 'The signed source has no unique designated requirement.';
	const answer = (stdout, stderr) =>
		setup(t, (tool, args) => (args[0] === '-d' ? { stdout, stderr } : null));
	for (const [stdout, stderr] of [
		['', ''],
		['designated => a\n', 'designated => a\n'],
		['designated =>    \n', ''],
		['  designated => a\n', ''],
		['x designated => a\n', '']
	]) {
		const context = answer(stdout, stderr);
		refuses(context.build, message);
		assert.deepEqual(fs.readdirSync(context.out), []);
	}
});

test('the requirement is read from either stream, commented or with CRLF', (t) => {
	for (const [stdout, stderr] of [
		['noise', 'designated => id "a b"'],
		['# designated => id "a b"\r\nother\r\n', ''],
		['designated => id "a b"\r\n', 'z']
	]) {
		const context = setup(t, (tool, args) => (args[0] === '-d' ? { stdout, stderr } : null));
		context.build();
		assert.equal(context.calls[4][1][4], '=id "a b"');
	}
});

test('an extraction with another top-level entry is refused and nothing is left', (t) => {
	const { out, build } = setup(t, (tool, args, when) => {
		if (when === 'after' && isExtract(args)) fs.mkdirSync(path.join(args[3], 'extra'));
	});
	refuses(build, 'A release archive has an unexpected top-level entry.');
	assert.deepEqual(fs.readdirSync(out), []);
});

test('changed bytes, modes or link targets are refused per format', (t) => {
	for (const change of [
		(app) => fs.writeFileSync(path.join(app, 'Contents', 'a'), 'AY'),
		(app) => fs.chmodSync(path.join(app, 'Contents', 'a'), 0o755),
		(app) => fs.chmodSync(path.join(app, 'Contents'), 0o700),
		(app) => {
			fs.unlinkSync(path.join(app, 'Contents', 'link'));
			fs.symlinkSync('b', path.join(app, 'Contents', 'link'));
		}
	])
		for (const [first, format] of [
			['-xJpf', 'tar.xz'],
			['-x', 'zip']
		]) {
			const { build } = setup(t, (tool, args, when) => {
				if (when === 'after' && args[0] === first) change(path.join(args[3], 'App.app'));
			});
			refuses(build, `A ${format} release archive changed bundle bytes, modes or symlinks.`);
		}
});

test('a special file in the bundle is refused', (t) => {
	const { app, build } = setup(t);
	const target = path.join(app, 'Contents', 'a');
	const stat = fs.lstatSync;
	fs.lstatSync = (file, ...rest) =>
		file === target
			? { isSymbolicLink: () => false, isDirectory: () => false, isFile: () => false }
			: stat(file, ...rest);
	t.after(() => (fs.lstatSync = stat));
	refuses(build, 'A release bundle contains an unsupported native file type.');
});

test('a source changed while archiving publishes nothing', (t) => {
	let app;
	const context = setup(t, (tool, args, when) => {
		if (when === 'after' && args[0] === '-x') put(path.join(app, 'late'), 'x');
	});
	app = context.app;
	refuses(context.build, 'The signed source changed during native archiving.');
	assert.deepEqual(fs.readdirSync(context.out), []);
});

test('an empty or non-regular native output is refused', (t) => {
	const message = 'The native archive output is not a nonempty regular file.';
	for (const spoil of [
		(payload) => fs.writeFileSync(payload, ''),
		(payload) => {
			fs.rmSync(payload);
			fs.mkdirSync(payload);
		},
		(payload) => {
			fs.renameSync(payload, `${payload}.real`);
			fs.symlinkSync(`${payload}.real`, payload);
		}
	]) {
		const context = setup(t, (tool, args, when) => {
			if (when === 'after' && args[0] === '-cf') spoil(args[1]);
		});
		refuses(context.build, message);
		assert.equal(context.calls.filter(([, args]) => isExtract(args)).length, 0);
		assert.equal(context.calls.filter(([, args]) => isCreate(args)).length, 1);
		assert.deepEqual(fs.readdirSync(context.out), []);
	}
});

// ===== Exclusive publication =====

/** Lets the first link succeed, then runs `interfere` and refuses the second. */
function failSecondLink(t, interfere) {
	const link = fs.linkSync;
	let first = null;
	fs.linkSync = (from, to) => {
		if (first === null) {
			link(from, to);
			first = to;
			return;
		}
		interfere(first);
		throw new Error('second link refused');
	};
	t.after(() => (fs.linkSync = link));
}

test('a refused second link retires the first one', (t) => {
	const { out, build } = setup(t);
	failSecondLink(t, () => {});
	refuses(build, 'second link refused');
	assert.deepEqual(fs.readdirSync(out), []);
});

test('a first output already gone or replaced is left alone', (t) => {
	const gone = setup(t);
	failSecondLink(t, (first) => fs.unlinkSync(first));
	refuses(gone.build, 'second link refused');
	assert.deepEqual(fs.readdirSync(gone.out), []);
});

test('a replacement with another inode survives the cleanup', (t) => {
	const { out, build } = setup(t);
	failSecondLink(t, (first) => {
		put(`${first}.new`, 'theirs');
		fs.renameSync(`${first}.new`, first);
	});
	refuses(build, 'second link refused');
	assert.equal(fs.readFileSync(path.join(out, 'App.app.tar.xz'), 'utf8'), 'theirs');
});

test('the same inode number on another device is not this invocation file', (t) => {
	const { out, build } = setup(t);
	const stat = fs.lstatSync;
	t.after(() => (fs.lstatSync = stat));
	failSecondLink(t, (first) => {
		const real = stat(first);
		fs.lstatSync = (file, ...rest) =>
			file === first ? { dev: real.dev + 1, ino: real.ino } : stat(file, ...rest);
	});
	refuses(build, 'second link refused');
	assert.deepEqual(fs.readdirSync(out), ['App.app.tar.xz']);
});

test('an unreadable first output reports both failures and still drops the workspace', (t) => {
	const { out, build } = setup(t);
	const stat = fs.lstatSync;
	t.after(() => (fs.lstatSync = stat));
	failSecondLink(t, (first) => {
		fs.lstatSync = (file, ...rest) => {
			if (file === first) throw Object.assign(new Error('denied'), { code: 'EACCES' });
			return stat(file, ...rest);
		};
	});
	assert.throws(build, (error) => {
		assert.deepEqual(
			error.errors.map((e) => e.message),
			['second link refused', 'denied']
		);
		return true;
	});
	assert.deepEqual(fs.readdirSync(out), ['App.app.tar.xz']);
});

// ===== Native executor =====

test('without an executor the native tools run in the output folder', (t) => {
	const { app, out } = setup(t);
	spawned.length = 0;
	spawnAnswer = (executable, args) => ({ status: 0, ...fakeTool(executable, args) });
	createArchives(app, out, { defaults: defaults() });
	assert.equal(spawned.length, 8);
	assert.deepEqual(spawned[0], [
		'/usr/bin/codesign',
		['--verify', '--deep', '--strict', app],
		{ cwd: out, encoding: 'utf8', maxBuffer: 4194304 }
	]);
});

test('a native failure or spawn error stops the producer', (t) => {
	const { app, out } = setup(t);
	const make = () => createArchives(app, out, { defaults: defaults() });
	spawnAnswer = () => ({ status: 2, stdout: 'out ', stderr: 'err' });
	refuses(make, 'codesign failed: 2\nout err');
	spawnAnswer = () => ({ error: new Error('no codesign'), status: 0, stdout: '', stderr: '' });
	refuses(make, 'no codesign');
});
