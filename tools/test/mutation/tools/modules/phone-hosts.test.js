// tools/test/mutation/tools/modules/phone-hosts.test.js

/**
 * ==============================================================================
 * MODULE: Phone Build Hosts Tests
 * DESCRIPTION:
 * What a host lacks to build the phone apps, by android-app.cjs and ios-app.cjs
 * ({tools.lib}), and the packages the first one prints for the runners.
 *
 * ROOT CAUSE ENCODED:
 * The reason decides whether a build is skipped. A host said to lack nothing fails
 * later without a word on what to install.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';
import test from 'node:test';

import Android from '../../../../lib/android-app.cjs';
import Ios from '../../../../lib/ios-app.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';
import { fakeProcess, load } from '../lib/load-source.js';

const { tmpTree } = createRequire(import.meta.url)('../build/lib/tmp-tree.cjs');
const PROGRAMS = [
	...['aapt', 'apksigner', 'dalvik-exchange', 'unzip', 'zip'],
	...['zipalign', 'java', 'javac']
];

test('every program of the Android build must be in one of the folders', (t) => {
	const root = tmpTree(t, 'android-host-', {
		...Object.fromEntries(PROGRAMS.slice(0, 5).map((name) => [`one/${name}`, ''])),
		...Object.fromEntries(PROGRAMS.slice(5).map((name) => [`two/${name}`, '']))
	});
	const search = (...folders) => folders.map((name) => path.join(root, name)).join(path.delimiter);
	const install = `not installed; on Ubuntu: apt-get install ${Android.PACKAGES.join(' ')} openjdk-21-jdk-headless`;
	assert.equal(Android.unavailable(search('one', 'two')), '');
	assert.equal(Android.unavailable(search('one')), `zipalign, java, javac ${install}`);
	assert.equal(Android.unavailable(search('gone')), `${PROGRAMS.join(', ')} ${install}`);
	fs.writeFileSync(path.join(root, 'one', 'swift'), '');
	assert.equal(Ios.unavailable(search('two', 'one')), '');
	const missing = 'swift not installed; see https://www.swift.org/install/linux/';
	assert.equal(Ios.unavailable(search('two')), missing);
});

test('the search of the host is its PATH, and a host without one has nothing', (t) => {
	const root = tmpTree(t, 'host-path-', { swift: '' });
	const before = process.env.PATH;
	t.after(() => (process.env.PATH = before));
	process.env.PATH = root;
	assert.equal(Ios.unavailable(), '');
	assert.match(Android.unavailable(), /^aapt, apksigner/);
	delete process.env.PATH;
	assert.match(Ios.unavailable(), /^swift not installed/);
	assert.match(Android.unavailable(), /^aapt, apksigner/);
});

test('the runners are given the packages by one exact command', () => {
	const run = (...argv) =>
		load(repoPaths.rel('tools.lib', 'android-app.cjs'), {
			main: true,
			fakes: { fs },
			process: fakeProcess({ argv: ['node', 'script', ...argv] })
		}).console.out;
	assert.deepEqual(run('packages'), [Android.PACKAGES.join(' ')]);
	for (const argv of [[], ['package'], ['packages', 'more']])
		assert.throws(() => run(...argv), { message: 'usage: android-app.cjs packages' });
});
