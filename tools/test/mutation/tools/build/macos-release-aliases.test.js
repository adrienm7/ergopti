// tools/test/mutation/tools/build/macos-release-aliases.test.js

/**
 * ==============================================================================
 * MODULE: macOS Release Aliases Mutation Suite
 * DESCRIPTION:
 * Pins the alias names, the staged former bundle and the command line of
 * macos-release-aliases.cjs. ditto and the archive, signing and
 * feed owners are replaced by recorders.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import childProcess from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import {
	APP,
	cli,
	FORMER,
	refuses,
	require,
	source,
	temporary,
	TOOLS
} from './lib/macos-release.js';

const copies = [];
let dittoResult = { status: 0, stderr: '' };
childProcess.spawnSync = (...args) => {
	copies.push(args);
	return dittoResult;
};
const archives = require(source('macos/release/macos-release-archives.cjs'));
const created = [];
let creation = () => ['made'];
archives.createArchives = (...args) => {
	created.push({
		args,
		stage: path.dirname(args[0]),
		present: fs.existsSync(path.dirname(args[0]))
	});
	return creation(...args);
};

// The registry is frozen: the module under test receives a writable copy.
const identifiersFile = path.join(TOOLS, 'lib', 'product/identifiers.cjs');
const identifiers = { ...require(identifiersFile) };
require.cache[identifiersFile].exports = identifiers;
const aliases = require(source('macos/release/macos-release-aliases.cjs'));

const defaults = () => ({
	release_assets: { one: `${APP}.app.tar.xz`, two: `${APP}.app.zip`, other: 'kept' },
	release_install: {
		macos_archives: [
			{ asset_key: 'one', format: 'tar.xz' },
			{ asset_key: 'two', format: 'zip' }
		]
	}
});

test('only the macOS archive names change, and the input is not modified', () => {
	const input = defaults();
	const copy = aliases.aliasDefaults(input);
	assert.deepEqual(copy.release_assets, {
		one: `${FORMER.file_stem}.app.tar.xz`,
		two: `${FORMER.file_stem}.app.zip`,
		other: 'kept'
	});
	assert.deepEqual(copy.release_install, input.release_install);
	assert.deepEqual(input, defaults());
});

test('the shared defaults are read when none are given', () => {
	assert.deepEqual(aliases.aliasNames(), [
		`${FORMER.file_stem}.app.tar.xz`,
		`${FORMER.file_stem}.app.zip`
	]);
	assert.deepEqual(aliases.aliasNames(defaults()), [
		`${FORMER.file_stem}.app.tar.xz`,
		`${FORMER.file_stem}.app.zip`
	]);
});

test('a format without an alias extension, or an invalid copy, is refused', () => {
	const unknown = defaults();
	unknown.release_install.macos_archives[0].format = 'dmg';
	refuses(() => aliases.aliasDefaults(unknown), 'A declared macOS archive format has no alias.');
	const twice = defaults();
	twice.release_install.macos_archives[1].format = 'tar.xz';
	refuses(() => aliases.aliasDefaults(twice), 'The declared macOS archive binding is invalid.');
});

test('the former bundle name must be a distinct .app name', (t) => {
	const former = identifiers.macos_former;
	t.after(() => (identifiers.macos_former = former));
	const message = 'The former macOS bundle name is not declared apart from the current one.';
	for (const value of [
		undefined,
		{},
		{ bundle: 4 },
		{ bundle: 'Old' },
		{ bundle: identifiers.app.bundle }
	]) {
		identifiers.macos_former = value;
		refuses(() => aliases.aliasDefaults(defaults()), message);
	}
});

test('only the current bundle is an alias source', (t) => {
	copies.length = 0;
	refuses(
		() => aliases.archiveAliases(`/x/${FORMER.file_stem}.app`, temporary(t)),
		'The alias source must be the current application bundle.'
	);
	assert.equal(copies.length, 0);
});

test('the signed bundle is copied under the former name, archived, then unstaged', (t) => {
	copies.length = 0;
	created.length = 0;
	dittoResult = { status: 0, stderr: '' };
	creation = () => ['made'];
	const work = temporary(t);
	const previous = process.cwd();
	process.chdir(work);
	t.after(() => process.chdir(previous));
	assert.deepEqual(aliases.archiveAliases(`in/${APP}.app`, 'deep/out'), ['made']);
	const destination = path.join(work, 'deep', 'out');
	const [app, output, options] = created[0].args;
	assert.equal(path.basename(app), `${FORMER.file_stem}.app`);
	assert.equal(path.dirname(created[0].stage), destination);
	assert.match(path.basename(created[0].stage), /^\.alias-bundle-/);
	assert.equal(created[0].present, true);
	assert.equal(output, destination);
	assert.deepEqual(options, { defaults: aliases.aliasDefaults() });
	assert.deepEqual(copies, [
		['/usr/bin/ditto', [path.join(work, 'in', `${APP}.app`), app], { encoding: 'utf8' }]
	]);
	assert.deepEqual(fs.readdirSync(destination), []);
});

test('a ditto or archive failure propagates and leaves no stage behind', (t) => {
	const destination = temporary(t);
	const call = () => aliases.archiveAliases(`/x/${APP}.app`, destination);
	created.length = 0;
	dittoResult = { status: 1, stderr: 'no space' };
	refuses(call, 'ditto failed: 1\nno space');
	dittoResult = { error: new Error('cannot spawn'), status: 0 };
	refuses(call, 'cannot spawn');
	assert.equal(created.length, 0);
	assert.deepEqual(fs.readdirSync(destination), []);
	dittoResult = { status: 0, stderr: '' };
	creation = () => {
		throw new Error('archive refused');
	};
	refuses(call, 'archive refused');
	assert.deepEqual(fs.readdirSync(destination), []);
});

/** A preload recording the signing and feed calls of the command line. */
const recorder = `
	const publication = require(${JSON.stringify(source('macos/release/macos-release-publication.cjs'))});
	const archives = require(${JSON.stringify(source('macos/release/macos-release-archives.cjs'))});
	require('child_process').spawnSync = () => ({ status: 0 });
	archives.createArchives = (app, out, options) => ({
		app: require('path').basename(app), out, names: options.defaults.release_assets.macos_bundle
	});
	publication.signArchives = (directory, tool, key, options) => ({
		sign: [directory, tool, key, options.defaults.release_assets.macos_bundle]
	});
	publication.generateAppcast = (env, options) => ({
		appcast: [env.ALIAS_PROBE, options.defaults.release_assets.macos_bundle]
	});`;

const run = (t, args) =>
	cli(t, 'macos/release/macos-release-aliases.cjs', args, {
		preload: recorder,
		env: { ALIAS_PROBE: 'seen' }
	});

test('the command line routes each operation with the alias defaults', (t) => {
	const directory = temporary(t);
	const out = path.join(directory, 'out');
	const expected = [
		[
			['archive', `/x/${APP}.app`, out],
			{ app: `${FORMER.file_stem}.app`, out, names: `${FORMER.file_stem}.app.zip` }
		],
		[['sign', 'd', 't', 'k'], { sign: ['d', 't', 'k', `${FORMER.file_stem}.app.zip`] }],
		[['appcast'], { appcast: ['seen', `${FORMER.file_stem}.app.zip`] }],
		[['names'], [`${FORMER.file_stem}.app.tar.xz`, `${FORMER.file_stem}.app.zip`]]
	];
	for (const [args, result] of expected)
		assert.deepEqual(run(t, args), {
			status: 0,
			stdout: `${JSON.stringify(result)}\n`,
			stderr: ''
		});
});

test('an unknown operation or argument count is refused', (t) => {
	for (const args of [
		[],
		['archive', 'a'],
		['archive', 'a', 'b', 'c'],
		['sign', 'a', 'b'],
		['sign', 'a', 'b', 'c', 'd'],
		['appcast', 'a'],
		['names', 'a'],
		['other']
	]) {
		const result = run(t, args);
		assert.notEqual(result.status, 0, args.join(' '));
		assert.equal(result.stdout, '');
		assert.match(result.stderr, /^Error: Expected archive, sign, appcast or names\./m);
	}
});
