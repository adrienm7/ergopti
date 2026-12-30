// tools/test/mutation/tools/build/macos-release-ci.test.js

/**
 * ==============================================================================
 * MODULE: macOS CI Archive Receipt Mutation Suite
 * DESCRIPTION:
 * Pins createCIReceipt and installCIArchive of
 * macos-release-archives.cjs: exact receipt bytes, every receipt
 * refusal and every install refusal, with fake native tools.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import { put, refuses, require, source, temporary } from './lib/macos-release.js';

const { fakeTool } = require('./fake-native.cjs');
const { createCIReceipt, installCIArchive } = require(
	source('macos/release/macos-release-archives.cjs')
);

const sha = (value) => crypto.createHash('sha256').update(value).digest('hex');
const defaults = () => ({
	release_assets: { x: 'App.app.tar.xz', z: 'App.app.zip' },
	release_install: {
		macos_archives: [
			{ asset_key: 'x', format: 'tar.xz' },
			{ asset_key: 'z', format: 'zip' }
		]
	}
});
const RECEIPT = 'App.app.ci-receipt.json';

/** A signed bundle, its fake archives in `input` and an empty `output`. */
function setup(t, formats = ['tar.xz', 'zip'], name = 'App.app') {
	const work = temporary(t);
	const app = path.join(work, name);
	put(path.join(app, 'Contents', 'a'), 'ay');
	fs.symlinkSync('a', path.join(app, 'Contents', 'link'));
	fs.chmodSync(app, 0o755);
	fs.chmodSync(path.join(app, 'Contents'), 0o755);
	fs.chmodSync(path.join(app, 'Contents', 'a'), 0o640);
	const input = path.join(work, 'input');
	const output = path.join(work, 'output');
	fs.mkdirSync(input);
	fs.mkdirSync(output);
	const bytes = {};
	for (const format of formats) {
		const tool = format === 'zip' ? 'ditto' : 'tar';
		bytes[format] = `${tool}\n${app}`;
		put(path.join(input, `${name}.${format === 'zip' ? 'zip' : 'tar.xz'}`), bytes[format]);
	}
	const calls = [];
	let hook = () => {};
	const execute = (executable, args, cwd) => {
		calls.push([executable, args, cwd]);
		const result = fakeTool(executable, args);
		hook(executable, args);
		return result;
	};
	const options = { defaults: defaults(), execute };
	return {
		work,
		app,
		input,
		output,
		bytes,
		calls,
		options,
		onCall: (action) => (hook = action),
		receipt: () => createCIReceipt(app, input, options),
		install: (extra = {}) => installCIArchive(input, output, { ...options, ...extra })
	};
}

const snapshotOf = () =>
	JSON.stringify([
		['', 'directory', 0o755],
		['Contents', 'directory', 0o755],
		['Contents/a', 'file', 0o640, sha('ay')],
		['Contents/link', 'symlink', 'a']
	]);

// ===== Receipt =====

test('the receipt binds the snapshot, requirement and each present archive', (t) => {
	const context = setup(t);
	const target = context.receipt();
	assert.equal(target, path.join(context.input, RECEIPT));
	const expected = {
		schema_version: 1,
		bundle: 'App.app',
		snapshot: snapshotOf(),
		requirement: 'anchor test',
		archives: [
			{
				name: 'App.app.tar.xz',
				format: 'tar.xz',
				bytes: context.bytes['tar.xz'].length,
				sha256: sha(context.bytes['tar.xz'])
			},
			{
				name: 'App.app.zip',
				format: 'zip',
				bytes: context.bytes.zip.length,
				sha256: sha(context.bytes.zip)
			}
		]
	};
	assert.equal(fs.readFileSync(target, 'utf8'), `${JSON.stringify(expected)}\n`);
	assert.equal(fs.statSync(target).mode & 0o777, 0o600);
	assert.deepEqual(context.calls[0], [
		'/usr/bin/codesign',
		['--verify', '--deep', '--strict', context.app],
		context.input
	]);
	assert.throws(context.receipt, { code: 'EEXIST' });
});

test('a receipt lists only the archives present, and needs one', (t) => {
	const context = setup(t, ['zip']);
	const receipt = JSON.parse(fs.readFileSync(context.receipt(), 'utf8'));
	assert.deepEqual(
		receipt.archives.map((a) => a.format),
		['zip']
	);
	const none = setup(t, []);
	refuses(none.receipt, 'The CI signed source or archive set is unavailable.');
});

test('a source changed while signing is read gets no receipt', (t) => {
	const context = setup(t);
	context.onCall((tool, args) => {
		if (args[0] === '-d') put(path.join(context.app, 'late'), 'x');
	});
	refuses(context.receipt, 'The CI signed source or archive set is unavailable.');
	assert.equal(fs.existsSync(path.join(context.input, RECEIPT)), false);
});

test('the receipt source must be the declared bundle', (t) => {
	const context = setup(t, [], 'Other.app');
	refuses(context.receipt, 'The CI source is not the declared bundle.');
	assert.equal(context.calls.length, 0);
});

test('bindings must name one application bundle', (t) => {
	const context = setup(t);
	const message = 'CI archives must name one declared application bundle.';
	for (const names of [
		['App.tar.xz', 'App.zip'],
		['App.app.tar.xz', 'Other.app.zip']
	]) {
		const custom = defaults();
		[custom.release_assets.x, custom.release_assets.z] = names;
		refuses(
			() => createCIReceipt(context.app, context.input, { ...context.options, defaults: custom }),
			message
		);
	}
});

test('an empty, non-regular or linked archive is refused', (t) => {
	const message = 'A CI archive must be a nonempty physical regular file.';
	const empty = setup(t);
	fs.writeFileSync(path.join(empty.input, 'App.app.zip'), '');
	refuses(empty.receipt, message);
	const folder = setup(t, []);
	fs.mkdirSync(path.join(folder.input, 'App.app.zip'));
	refuses(folder.receipt, message);
	const linked = setup(t, ['tar.xz']);
	fs.symlinkSync('App.app.tar.xz', path.join(linked.input, 'App.app.zip'));
	assert.throws(linked.receipt, { code: 'ELOOP' });
});

// ===== Receipt validation =====

test('a missing receipt refuses the install', (t) => {
	assert.throws(setup(t).install, { code: 'ENOENT' });
});

test('every malformed receipt is refused', (t) => {
	const context = setup(t);
	const file = context.receipt();
	const good = JSON.parse(fs.readFileSync(file, 'utf8'));
	const without = (key) => Object.fromEntries(Object.entries(good).filter(([k]) => k !== key));
	for (const bad of [
		null,
		{ ...good, extra: 1 },
		without('requirement'),
		{ ...good, schema_version: 2 },
		{ ...good, bundle: 'Other.app' },
		{ ...good, snapshot: 4 },
		{ ...good, requirement: 4 },
		{ ...good, requirement: '  ' },
		{ ...good, requirement: 'a\nb' },
		{ ...good, requirement: 'a\rb' },
		{ ...good, archives: { length: 1 } },
		{ ...good, archives: [] }
	]) {
		fs.writeFileSync(file, JSON.stringify(bad));
		refuses(context.install, 'The CI archive source receipt is invalid.');
	}
	fs.writeFileSync(file, JSON.stringify({ ...good, snapshot: '{' }));
	assert.throws(context.install, SyntaxError);
});

test('every malformed archive record is refused', (t) => {
	const context = setup(t);
	const file = context.receipt();
	const good = JSON.parse(fs.readFileSync(file, 'utf8'));
	const [first, second] = good.archives;
	const { sha256, ...short } = first;
	for (const archives of [
		[null],
		[{ ...first, name: 'x' }],
		[{ ...first, format: 'zip' }],
		[second, first],
		[first, first],
		[short],
		[{ ...first, extra: 1 }],
		[{ ...first, bytes: 1.5 }],
		[{ ...first, bytes: '3' }],
		[{ ...first, bytes: 0 }],
		[{ ...first, bytes: -1 }],
		[{ ...first, sha256: [sha256] }],
		[{ ...first, sha256: sha256.slice(1) }],
		[{ ...first, sha256: `${sha256}0` }],
		[{ ...first, sha256: `x${sha256}` }],
		[{ ...first, sha256: sha256.toUpperCase() }]
	]) {
		fs.writeFileSync(file, JSON.stringify({ ...good, archives }));
		refuses(context.install, 'The CI archive integrity binding is invalid.');
	}
	fs.writeFileSync(file, JSON.stringify({ ...good, archives: [{ ...first, bytes: 1 }] }));
	refuses(context.install, 'The selected CI archive differs from its signed-source receipt.');
});

// ===== Install =====

/** Entries the install leaves in the archive folder beyond its inputs. */
const workspaces = (input) => fs.readdirSync(input).filter((name) => name.startsWith('.'));

test('the preferred archive is installed and its exact payload retained', (t) => {
	const context = setup(t);
	context.receipt();
	context.calls.length = 0;
	const result = context.install();
	const [workspace] = workspaces(context.input);
	assert.match(workspace, /^\.ci-install-/);
	const owned = path.join(context.input, workspace);
	assert.deepEqual(result, {
		archive: path.join(owned, 'App.app.tar.xz'),
		format: 'tar.xz',
		sha256: sha(context.bytes['tar.xz'])
	});
	assert.equal(fs.readFileSync(result.archive, 'utf8'), context.bytes['tar.xz']);
	assert.equal(
		fs.readFileSync(path.join(context.output, 'App.app', 'Contents', 'a'), 'utf8'),
		'ay'
	);
	assert.deepEqual(context.calls, [
		['/usr/bin/tar', ['-xJpf', result.archive, '-C', path.join(owned, 'app')], context.input],
		[
			'/usr/bin/codesign',
			['--verify', '--deep', '--strict', '-R', '=anchor test', path.join(owned, 'app', 'App.app')],
			context.input
		]
	]);
});

test('the zip is used when the preferred archive is absent', (t) => {
	const context = setup(t, ['zip']);
	context.receipt();
	assert.equal(context.install().format, 'zip');
});

test('the installed archive is matched with its own record, not the first one', (t) => {
	const context = setup(t);
	context.receipt();
	fs.rmSync(path.join(context.input, 'App.app.tar.xz'));
	assert.equal(context.install().sha256, sha(context.bytes.zip));
});

test('the receipt must describe the archive that is installed', (t) => {
	const message = 'The selected CI archive differs from its signed-source receipt.';
	const appeared = setup(t, ['zip']);
	appeared.receipt();
	put(path.join(appeared.input, 'App.app.tar.xz'), 'late');
	refuses(appeared.install, message);
	const resized = setup(t);
	resized.receipt();
	fs.appendFileSync(path.join(resized.input, 'App.app.tar.xz'), 'x');
	refuses(resized.install, message);
	const rewritten = setup(t);
	rewritten.receipt();
	const file = path.join(rewritten.input, 'App.app.tar.xz');
	fs.writeFileSync(file, 'X' + rewritten.bytes['tar.xz'].slice(1));
	refuses(rewritten.install, message);
	const gone = setup(t);
	gone.receipt();
	fs.rmSync(path.join(gone.input, 'App.app.tar.xz'));
	fs.rmSync(path.join(gone.input, 'App.app.zip'));
	refuses(gone.install, 'No declared CI archive is present.');
});

test('an existing application is never replaced, even one appearing late', (t) => {
	const context = setup(t);
	context.receipt();
	const installed = path.join(context.output, 'App.app');
	fs.mkdirSync(installed);
	refuses(context.install, 'A release archive output already exists.');
	assert.equal(context.calls.filter(([tool]) => tool === '/usr/bin/tar').length, 0);
	fs.rmdirSync(installed);
	context.onCall((tool, args) => {
		if (args.includes('-R')) fs.mkdirSync(installed);
	});
	refuses(context.install, 'A release archive output already exists.');
	assert.deepEqual(fs.readdirSync(installed), []);
	assert.deepEqual(workspaces(context.input), []);
});

test('a quarantine stamp is applied to the payload before extraction', (t) => {
	const context = setup(t);
	context.receipt();
	context.calls.length = 0;
	const result = context.install({ quarantine: '0081;x;y' });
	assert.deepEqual(context.calls[0], [
		'/usr/bin/xattr',
		['-w', 'com.apple.quarantine', '0081;x;y', result.archive],
		context.input
	]);
});

test('an invalid quarantine stamp is refused and the workspace removed', (t) => {
	const context = setup(t);
	context.receipt();
	context.calls.length = 0;
	for (const quarantine of [4, '', 'a\nb', 'a\rb'])
		refuses(() => context.install({ quarantine }), 'The CI quarantine stamp is invalid.');
	assert.deepEqual(context.calls, []);
	assert.deepEqual(workspaces(context.input), []);
});

test('a bundle or payload changed by verification is refused', (t) => {
	const bundle = setup(t);
	bundle.receipt();
	bundle.onCall((tool, args) => {
		if (args.includes('-R')) put(path.join(args.at(-1), 'late'), 'x');
	});
	refuses(bundle.install, 'The CI bundle changed during native signature verification.');
	const payload = setup(t);
	payload.receipt();
	payload.onCall((tool, args) => {
		if (args[0] === '-xJpf') fs.appendFileSync(args[1], 'x');
	});
	refuses(payload.install, 'The installed CI payload changed during native extraction.');
	for (const context of [bundle, payload]) {
		assert.deepEqual(fs.readdirSync(context.output), []);
		assert.deepEqual(workspaces(context.input), []);
	}
});

test('every archive descriptor is closed once it is read', (t) => {
	const context = setup(t);
	const open = fs.openSync;
	const close = fs.closeSync;
	const left = new Set();
	const read = [];
	t.mock.method(fs, 'openSync', (target, ...rest) => {
		const descriptor = open(target, ...rest);
		if (/App\.app\.(tar\.xz|zip)$/.test(String(target))) {
			left.add(descriptor);
			read.push(path.basename(target));
		}
		return descriptor;
	});
	t.mock.method(fs, 'closeSync', (descriptor) => {
		close(descriptor);
		left.delete(descriptor);
	});
	context.receipt();
	assert.deepEqual(read.sort(), ['App.app.tar.xz', 'App.app.zip']);
	assert.deepEqual([...left], []);
});
