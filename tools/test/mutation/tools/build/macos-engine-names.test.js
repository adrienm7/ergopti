// tools/test/mutation/tools/build/macos-engine-names.test.js

/**
 * ==============================================================================
 * MODULE: Embedded Engine Names Mutation Suite
 * DESCRIPTION:
 * Pins every edit and refusal of macos-engine-names.cjs, then its
 * standard-input command line.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { cli, refuses, require, source } from './lib/macos-release.js';

const { engineNameEdits } = require(source('macos/macos-engine-names.cjs'));

test('both name keys become the application name, in key order', () => {
	assert.deepEqual(
		engineNameEdits({ CFBundleName: 'Hammerspoon', CFBundleDisplayName: 'Other' }, 'App'),
		[
			['CFBundleDisplayName', 'App'],
			['CFBundleName', 'App']
		]
	);
	assert.deepEqual(engineNameEdits({ CFBundleName: 'App', CFBundleDisplayName: 'App' }, 'App'), []);
});

test('only NS…UsageDescription keys have every runtime name replaced', () => {
	assert.deepEqual(
		engineNameEdits({ NSAbUsageDescription: 'Hammerspoon and Hammerspoon.' }, 'App'),
		[['NSAbUsageDescription', 'App and App.']]
	);
	for (const key of [
		'XNSCameraUsageDescription',
		'NSCameraUsageDescriptionX',
		'NSUsageDescription',
		'NS1UsageDescription',
		'NSHumanReadableCopyright'
	])
		assert.deepEqual(engineNameEdits({ [key]: 'Hammerspoon' }, 'App'), [], key);
});

test('a value that is not a string is left alone', () => {
	assert.deepEqual(engineNameEdits({ CFBundleName: 3, NSAUsageDescription: ['x'] }, 'App'), []);
});

test('an application name one argument cannot carry is refused', () => {
	for (const name of ['', '   ', 'a\tb', 'a\rb', 'a\nb', 7, undefined])
		refuses(() => engineNameEdits({}, name), `invalid application name: ${JSON.stringify(name)}`);
});

test('anything but a dictionary is refused', () => {
	for (const plist of [null, 'text', 4, [], undefined])
		refuses(() => engineNameEdits(plist, 'App'), 'the property list is not a dictionary');
});

test('a tab or line break in an edited value or key is refused, not in an unchanged one', () => {
	for (const value of ['Hammerspoon\tx', 'Hammerspoon\rx', 'Hammerspoon\nx'])
		refuses(
			() => engineNameEdits({ NSAUsageDescription: value }, 'App'),
			`NSAUsageDescription cannot be written as one plutil argument: ${JSON.stringify(value.replace('Hammerspoon', 'App'))}`
		);
	assert.deepEqual(engineNameEdits({ NSAUsageDescription: 'keep\nme' }, 'App'), []);
	assert.deepEqual(engineNameEdits({ 'bad\tkey': 'Hammerspoon' }, 'App'), []);
});

test('the command line prints one key<TAB>value line per edit', (t) => {
	const result = cli(t, 'macos/macos-engine-names.cjs', ['Ergé'], {
		input: JSON.stringify({ CFBundleName: 'Hammerspoon', NSAUsageDescription: 'Hammerspoon é' })
	});
	assert.equal(result.status, 0, result.stderr);
	assert.equal(result.stdout, 'CFBundleName\tErgé\nNSAUsageDescription\tErgé é\n');
});

test('the command line refuses a missing or extra argument with its usage', (t) => {
	for (const args of [[], ['a', 'b']]) {
		const result = cli(t, 'macos/macos-engine-names.cjs', args, { input: '{}' });
		assert.equal(result.status, 2);
		assert.equal(result.stdout, '');
		assert.equal(
			result.stderr,
			'Usage: plutil -convert json -o - <plist> | node macos-engine-names.cjs <app name>\n'
		);
	}
});
