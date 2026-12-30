// tools/test/mutation/tools/build/macos-release-archives-cli.test.js

/**
 * ==============================================================================
 * MODULE: macOS Release Archives Command Line Mutation Suite
 * DESCRIPTION:
 * Pins the command line of macos-release-archives.cjs: its three
 * forms, the developer-source refusals and the argument counts, with fake
 * native tools.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import { APP, cli, put, require, source, temporary } from './lib/macos-release.js';

const { fakeTool } = require('./fake-native.cjs');
const { createCIReceipt } = require(source('macos/release/macos-release-archives.cjs'));

const sha = (value) => crypto.createHash('sha256').update(value).digest('hex');

/** A bundle, its fake zip in `input` and an empty `output`. */
function setup(t) {
	const work = temporary(t);
	const app = path.join(work, `${APP}.app`);
	const input = path.join(work, 'input');
	const output = path.join(work, 'output');
	const bytes = `ditto\n${app}`;
	put(path.join(app, 'Contents', 'a'), 'ay');
	put(path.join(input, `${APP}.app.zip`), bytes);
	fs.mkdirSync(output);
	return { work, app, input, output, bytes };
}

const fake = `
	const childProcess = require('child_process');
	const { fakeTool } = require(${JSON.stringify(require.resolve('./fake-native.cjs'))});
	const real = childProcess.spawnSync;
	childProcess.spawnSync = (executable, args, options) =>
		executable === 'python3'
			? real(executable, args, options)
			: { status: 0, ...fakeTool(executable, args) };`;

const run = (t, args, cwd) =>
	cli(t, 'macos/release/macos-release-archives.cjs', args, { preload: fake, cwd });

/** A bundle under the repository's declared name, with a launcher plist. */
function released(t, body = '') {
	const context = setup(t);
	put(path.join(context.app, 'Contents', 'Info.plist'), `<plist><dict>${body}</dict></plist>`);
	return context;
}
const DEVELOPER = '<key>ErgoptiDevSourceRoot</key><string>/x</string>';

test('the plain invocation creates and names both archives', (t) => {
	const context = released(t);
	const out = path.join(context.work, 'output');
	const result = run(
		t,
		[`${APP}.app`, out].map((a) => path.resolve(context.work, a))
	);
	assert.deepEqual(result, {
		status: 0,
		stdout: `Created ${APP}.app.tar.xz\nCreated ${APP}.app.zip\n`,
		stderr: ''
	});
});

test('--ci-receipt then --ci-install, with relative paths and quarantine', (t) => {
	const context = released(t);
	const receipt = run(t, ['--ci-receipt', `${APP}.app`, 'input'], context.work);
	assert.deepEqual(receipt, { status: 0, stdout: '', stderr: '' });
	assert.equal(fs.existsSync(path.join(context.input, `${APP}.app.ci-receipt.json`)), true);
	for (const extra of [[], ['stamp']]) {
		fs.rmSync(path.join(context.output, `${APP}.app`), { recursive: true, force: true });
		const result = run(t, ['--ci-install', 'input', 'output', ...extra], context.work);
		assert.equal(result.status, 0, result.stderr);
		const printed = JSON.parse(result.stdout);
		assert.equal(result.stdout, `${JSON.stringify(printed)}\n`);
		assert.equal(printed.format, 'zip');
		assert.equal(printed.sha256, sha(context.bytes));
	}
	fs.rmSync(path.join(context.output, `${APP}.app`), { recursive: true, force: true });
	const bad = run(t, ['--ci-install', 'input', 'output', ''], context.work);
	assert.match(bad.stderr, /The CI quarantine stamp is invalid\./);
});

test('a developer source build is never archived, receipted or left installed', (t) => {
	const context = released(t, DEVELOPER);
	for (const args of [
		['--ci-receipt', `${APP}.app`, 'input'],
		[`${APP}.app`, 'output']
	]) {
		const result = run(t, args, context.work);
		assert.notEqual(result.status, 0);
		assert.match(result.stderr, /is a developer source build/);
	}
	assert.deepEqual(fs.readdirSync(context.output), []);
	createCIReceipt(context.app, context.input, { execute: fakeTool });
	const installed = run(t, ['--ci-install', 'input', 'output'], context.work);
	assert.notEqual(installed.status, 0);
	assert.equal(installed.stdout, '');
	assert.match(installed.stderr, /is a developer source build/);
});

test('any other argument count is refused', (t) => {
	const context = released(t);
	for (const args of [
		[],
		['a'],
		['a', 'b', 'c'],
		['--ci-receipt', 'a', 'b', 'c'],
		['--ci-install'],
		['--ci-install', 'a', 'b', 'c', 'd']
	]) {
		const result = run(t, args, context.work);
		assert.notEqual(result.status, 0, args.join(' '));
		assert.match(result.stderr, /^Error: Expected the signed application and output directory\./m);
	}
});
