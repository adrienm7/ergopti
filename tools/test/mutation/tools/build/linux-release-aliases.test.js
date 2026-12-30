// tools/test/mutation/tools/build/linux-release-aliases.test.js

/**
 * ==============================================================================
 * MODULE: Linux Release Asset Alias Unit Tests
 * DESCRIPTION:
 * The former names, the files an alias publishes, the .zsync rewrite, the files
 * written into a temporary build directory and the command line.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import harness from './lib/linux-release-harness.cjs';
import products from '../../../../lib/product/products.cjs';
import { createRequire } from 'node:module';

const { BUILD, load, tmp } = harness;
const require = createRequire(import.meta.url);

const aliases = require(path.join(BUILD, 'linux/linux-release-aliases.cjs'));

const { current, former } = products.manifest.products.app;
const STEM = current.asset_stem;
const OLD_STEM = former[0].asset_stem;
const APP = `${STEM}-x86_64.AppImage`;
const OLD_APP = `${OLD_STEM}-x86_64.AppImage`;
const TAR = `${current.tarball_stem}-linux.tar.gz`;
const OLD_TAR = `${former[0].tarball_stem}-linux.tar.gz`;
const DEB = `${STEM}-linux-amd64.deb`;
const OLD_DEB = `${OLD_STEM}-linux-amd64.deb`;
const ZSYNC = Buffer.concat([
	Buffer.from(`zsync: 0.6.2\nFilename: ${APP}\nX-É: é\nURL: ${APP}\nLength: 3`, 'latin1'),
	Buffer.from([10, 10, 0, 255, 10, 10, 7])
]);

test('the alias table maps every Linux asset to its 1.1.x name', () => {
	assert.deepEqual(aliases.ALIASES, {
		[TAR]: OLD_TAR,
		[APP]: OLD_APP,
		[DEB]: OLD_DEB,
		[`${STEM}-linux-x86_64.rpm`]: `${OLD_STEM}-linux-x86_64.rpm`,
		[`${STEM}-linux-x86_64.flatpak`]: `${OLD_STEM}-linux-x86_64.flatpak`
	});
	assert.ok(Object.isFrozen(aliases.ALIASES));
	assert.equal(aliases.formerName(TAR), OLD_TAR);
	assert.throws(() => aliases.formerName('other.zip'), {
		message: 'no former name is known for other.zip'
	});
});

test('each asset publishes its own set of files, in order', () => {
	assert.deepEqual(aliases.aliasFiles([TAR, APP, DEB]), [
		OLD_TAR,
		`${OLD_TAR}.sha256`,
		OLD_APP,
		`${OLD_APP}.sha256`,
		`${OLD_APP}.zsync`,
		OLD_DEB
	]);
	assert.deepEqual(aliases.aliasFiles([]), []);
});

test('the .zsync copy renames only Filename and URL and keeps every other byte', () => {
	const got = aliases.renameZsync(ZSYNC, OLD_APP);
	const expected = Buffer.concat([
		Buffer.from(`zsync: 0.6.2\nFilename: ${OLD_APP}\nX-É: é\nURL: ${OLD_APP}\nLength: 3`, 'latin1'),
		Buffer.from([10, 10, 0, 255, 10, 10, 7])
	]);
	assert.deepEqual(got, expected);
});

test('a name that is not plain is refused', () => {
	for (const name of ['', 'a b', '/a', 'a/', 'a\nb'])
		assert.throws(() => aliases.renameZsync(ZSYNC, name), {
			message: `not a plain asset name: ${name}`
		});
	assert.ok(aliases.renameZsync(ZSYNC, 'a.B_9+-').includes('Filename: a.B_9+-'));
});

test('a .zsync without an end or a field is refused', () => {
	assert.throws(() => aliases.renameZsync(Buffer.from('Filename: a\nURL: a\n'), 'b'), {
		message: 'the .zsync header has no terminating blank line'
	});
	assert.throws(() => aliases.renameZsync(Buffer.from('\n\nFilename: a'), 'b'), {
		message: 'the .zsync header has no Filename field'
	});
	assert.throws(() => aliases.renameZsync(Buffer.from('URL: a\n\n'), 'b'), {
		message: 'the .zsync header has no Filename field'
	});
	assert.throws(() => aliases.renameZsync(Buffer.from('Filename: a\n\n'), 'b'), {
		message: 'the .zsync header has no URL field'
	});
});

test('the alias files hold the same bytes, a record naming them and a renamed .zsync', (t) => {
	const dir = tmp(t, { [APP]: 'image', [`${APP}.zsync`]: ZSYNC, [TAR]: 'bundle' });
	const written = aliases.makeAliases(dir, [APP, TAR]);
	assert.deepEqual(
		written,
		[OLD_APP, `${OLD_APP}.sha256`, `${OLD_APP}.zsync`, OLD_TAR, `${OLD_TAR}.sha256`].map((name) =>
			path.join(dir, name)
		)
	);
	const read = (name) => fs.readFileSync(path.join(dir, name));
	assert.equal(read(OLD_APP).toString(), 'image');
	const digest = crypto.createHash('sha256').update('image').digest('hex');
	assert.equal(read(`${OLD_APP}.sha256`).toString(), `${digest}  ${OLD_APP}\n`);
	assert.deepEqual(read(`${OLD_APP}.zsync`), aliases.renameZsync(ZSYNC, OLD_APP));
});

test('an asset without checksum or .zsync is only copied', (t) => {
	const dir = tmp(t, { [DEB]: 'deb' });
	assert.deepEqual(aliases.makeAliases(dir, [DEB]), [path.join(dir, OLD_DEB)]);
	assert.deepEqual(fs.readdirSync(dir).sort(), [OLD_DEB, DEB].sort());
});

test('an empty, linked or directory asset is refused', (t) => {
	const dir = tmp(t, { [TAR]: '', real: 'x' });
	fs.symlinkSync(path.join(dir, 'real'), path.join(dir, APP));
	fs.mkdirSync(path.join(dir, DEB));
	for (const asset of [TAR, APP, DEB])
		assert.throws(() => aliases.makeAliases(dir, [asset]), {
			message: `${path.join(dir, asset)} is not a nonempty file`
		});
});

test('an existing alias file refuses the asset before anything is written', (t) => {
	const dir = tmp(t, { [TAR]: 'bundle', [`${OLD_TAR}.sha256`]: 'old' });
	assert.throws(() => aliases.makeAliases(dir, [TAR]), {
		message: `the alias ${OLD_TAR}.sha256 already exists`
	});
	assert.equal(fs.existsSync(path.join(dir, OLD_TAR)), false);
});

test('every write is exclusive', (t) => {
	const dir = tmp(t, { [APP]: 'image', [`${APP}.zsync`]: ZSYNC });
	const calls = [];
	const loaded = load('linux/linux-release-aliases.cjs', {
		main: false,
		fakes: {
			'node:fs': {
				...fs,
				copyFileSync: (...args) => (calls.push(['copy', args[2]]), fs.copyFileSync(...args)),
				writeFileSync: (...args) => (calls.push(['write', args[2]]), fs.writeFileSync(...args))
			}
		}
	});
	loaded.exports.makeAliases(dir, [APP]);
	assert.deepEqual(calls, [
		['copy', fs.constants.COPYFILE_EXCL],
		['write', { flag: 'wx' }],
		['write', { flag: 'wx' }]
	]);
});

test('requiring the module runs no command', () => {
	const got = load('linux/linux-release-aliases.cjs', { argv: ['names', TAR], main: false });
	assert.equal(got.stdout(), '');
	assert.equal(got.proc.exitCode, undefined);
});

test('names prints every file of the assets', () => {
	const got = load('linux/linux-release-aliases.cjs', { argv: ['names', TAR, APP] });
	assert.equal(got.stdout(), `${aliases.aliasFiles([TAR, APP]).join('\n')}\n`);
	assert.equal(got.proc.exitCode, 0);
	assert.deepEqual(got.err, []);
});

test('make writes the aliases and logs each base name', (t) => {
	const dir = tmp(t, { [TAR]: 'bundle' });
	const got = load('linux/linux-release-aliases.cjs', { argv: ['make', dir, TAR] });
	assert.deepEqual(got.log, [`[linux-aliases] ${OLD_TAR}`, `[linux-aliases] ${OLD_TAR}.sha256`]);
	assert.equal(got.proc.exitCode, 0);
	assert.deepEqual(got.err, []);
});

test('an incomplete command prints the usage and returns 2', () => {
	for (const argv of [[], ['names'], ['make'], ['make', '/x'], ['other', 'a', 'b']]) {
		const got = load('linux/linux-release-aliases.cjs', { argv });
		assert.equal(got.proc.exitCode, 2, JSON.stringify(argv));
		assert.equal(got.stdout(), '');
		assert.deepEqual(got.err, [
			'usage: linux-release-aliases.cjs make <build dir> <asset>... | names <asset>...'
		]);
	}
});

test('a failure is reported with exit code 1', () => {
	const got = load('linux/linux-release-aliases.cjs', { argv: ['names', 'nope'] });
	assert.equal(got.proc.exitCode, 1);
	assert.deepEqual(got.err, ['[linux-aliases] ERROR: no former name is known for nope']);
});
