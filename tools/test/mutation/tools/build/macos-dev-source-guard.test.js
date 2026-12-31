// tools/test/mutation/tools/build/macos-dev-source-guard.test.js

/**
 * ==============================================================================
 * MODULE: Developer Source Guard Mutation Suite
 * DESCRIPTION:
 * Pins the refusals of macos-dev-source-guard.cjs on real plist
 * bytes, with a replaced identifier registry and python probe where a branch
 * cannot be reached with real ones.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import childProcess from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import { cli, put, refuses, require, source, temporary } from './lib/macos-release.js';

const realRead = fs.readFileSync;
const realSpawn = childProcess.spawnSync;
let identifiers = null;
let probeResult = null;
const probes = [];
fs.readFileSync = (file, ...rest) =>
	identifiers !== null && String(file).endsWith('identifiers.json')
		? identifiers
		: realRead(file, ...rest);
childProcess.spawnSync = (...args) => {
	probes.push(args);
	return probeResult ?? realSpawn(...args);
};

const guard = require(source('macos/macos-dev-source-guard.cjs'));

const KEY = 'ErgoptiDevSourceRoot';
const xml = (body) =>
	`<?xml version="1.0" encoding="UTF-8"?>\n<plist version="1.0"><dict>${body}</dict></plist>\n`;

/** A bundle whose launcher property list holds these bytes. */
function bundle(t, content) {
	const app = path.join(temporary(t), 'App.app');
	put(path.join(app, 'Contents', 'Info.plist'), content);
	return app;
}

test('the key comes from the identifier registry', () => {
	assert.equal(guard.developerSourceKey(), KEY);
});

test('a registry without a plain plist key is refused', (t) => {
	t.after(() => (identifiers = null));
	const message = 'identifiers.json declares no valid dev_source.plist_key.';
	for (const value of [
		{},
		{ dev_source: {} },
		{ dev_source: { plist_key: 4 } },
		{ dev_source: { plist_key: ['Key'] } },
		{ dev_source: { plist_key: '' } },
		{ dev_source: { plist_key: '1Key' } },
		{ dev_source: { plist_key: 'Key-1' } },
		{ dev_source: { plist_key: '-Key' } }
	]) {
		identifiers = JSON.stringify(value);
		refuses(() => guard.developerSourceKey(), message);
	}
	identifiers = JSON.stringify({ dev_source: { plist_key: 'K' } });
	assert.equal(guard.developerSourceKey(), 'K');
	identifiers = JSON.stringify({ dev_source: { plist_key: 'Ab9' } });
	assert.equal(guard.developerSourceKey(), 'Ab9');
});

test('only an absolute application path is inspected', () => {
	for (const value of [undefined, 4, ['/a'], 'relative/App.app', ''])
		refuses(() => guard.refuseDeveloperSource(value), 'An absolute application path is required.');
});

test('a released bundle passes and the probe receives the bytes and the key', (t) => {
	const content = xml('<key>CFBundleName</key><string>App</string>');
	const app = bundle(t, content);
	probes.length = 0;
	assert.equal(guard.refuseDeveloperSource(app), undefined);
	assert.equal(probes.length, 1);
	const [command, args, options] = probes[0];
	assert.equal(command, 'python3');
	assert.equal(args[0], '-c');
	assert.equal(args[2], KEY);
	assert.equal(options.input.toString('utf8'), content);
	assert.equal(options.encoding, 'utf8');
});

test('a developer source build is refused however the key is spelled', (t) => {
	for (const spelled of [KEY, 'Ergopti&#68;evSourceRoot']) {
		const app = bundle(t, xml(`<key>${spelled}</key><string>/clone</string>`));
		refuses(
			() => guard.refuseDeveloperSource(app),
			`${app} is a developer source build (${KEY}); it is never archived, installed or published.`
		);
	}
});

test('a binary or non-plist file is refused before any probe', (t) => {
	probes.length = 0;
	for (const content of ['bplist00<plist >', '<html></html>', '<plistx></plistx>', '']) {
		const app = bundle(t, content);
		refuses(
			() => guard.refuseDeveloperSource(app),
			`${app}: Info.plist is not an XML property list.`
		);
	}
	assert.equal(probes.length, 0);
});

test('the opening tag may close at once or carry attributes, and bplist counts only first', (t) => {
	assert.equal(guard.refuseDeveloperSource(bundle(t, '<plist><dict/></plist>')), undefined);
	assert.equal(
		guard.refuseDeveloperSource(bundle(t, xml('<key>a</key><string>bplist</string>'))),
		undefined
	);
});

test('an XML file python cannot read as a dictionary is refused', (t) => {
	for (const content of ['<plist version="1.0"><dict>', '<plist version="1.0"><array/></plist>']) {
		const app = bundle(t, content);
		refuses(
			() => guard.refuseDeveloperSource(app),
			`${app}: Info.plist is not a readable XML property list.`
		);
	}
});

test('every abnormal probe answer is refused', (t) => {
	t.after(() => (probeResult = null));
	const app = bundle(t, xml(''));
	const message = `${app}: Info.plist is not a readable XML property list.`;
	for (const result of [
		{ error: new Error('x'), status: 0, stdout: 'absent\n' },
		{ status: 2, stdout: 'absent\n' },
		{ status: 0, stdout: 'absent' },
		{ status: 0, stdout: '' }
	]) {
		probeResult = result;
		refuses(() => guard.refuseDeveloperSource(app), message);
	}
});

test('the command line accepts a release bundle and names it', (t) => {
	const app = bundle(t, xml(''));
	const result = cli(t, 'macos/macos-dev-source-guard.cjs', ['App.app'], {
		cwd: path.dirname(app)
	});
	assert.equal(result.status, 0, result.stderr);
	assert.equal(result.stdout, '[OK] not a developer source build: App.app\n');
});

test('the command line fails on a developer build and on a wrong argument count', (t) => {
	const app = bundle(t, xml(`<key>${KEY}</key><string>/x</string>`));
	const refused = cli(t, 'macos/macos-dev-source-guard.cjs', [app]);
	assert.notEqual(refused.status, 0);
	assert.equal(refused.stdout, '');
	assert.match(refused.stderr, /is a developer source build/);
	for (const args of [[], [app, app]]) {
		const result = cli(t, 'macos/macos-dev-source-guard.cjs', args);
		assert.notEqual(result.status, 0);
		assert.match(result.stderr, /^Error: Expected the application bundle path\./m);
	}
});
