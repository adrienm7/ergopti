// tools/test/svelte-site/lib/site-lib-versions.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Library — File Versions
 * DESCRIPTION:
 * getVersions.js reads the versions out of the file names Vite's
 * import.meta.glob lists. The glob is given by the test, which also pins the
 * folder each name lists.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import path from 'node:path';

import { load, run, test } from '../support/site-lib-loader.mjs';
import repoPaths from '../../../lib/repo-paths.cjs';
import aliases from '../../../lib/path-aliases.cjs';

const versions = await load('js/getVersions.js');

/** Lists `files` for every pattern, recording what was asked. */
function glob(files) {
	const calls = [];
	globalThis.__siteGlob = (...args) => {
		calls.push(args);
		// A search that never ends must fail here, not fill the memory.
		assert.ok(calls.length <= 20, 'the glob is asked a bounded number of times');
		return Object.fromEntries(files.map((file) => [`/somewhere/${file}`, () => {}]));
	};
	return calls;
}

const URLS = { query: '?url', import: 'default' };
// Written by path id, which Vite resolves through the aliases of vite.config.js.
const PATTERNS = {
	kbdedit_exe: ['{layouts.windows_installers}/*.exe', URLS],
	kbdedit_kbe: ['{layouts.windows_installers}/*.kbe', URLS],
	macos_keylayout: ['{layouts.macos_bundles}/zipped_bundles/*.zip', URLS],
	autohotkey: ['{ergoptia.windows}/*.ahk', URLS],
	autohotkey_exe: ['{ergoptia.windows}/compiled/*.exe', URLS],
	kla_iso: ['{layouts.web}/kla_iso/*.json'],
	kla_iso_plus: ['{layouts.web}/kla_iso/*+.json'],
	kla_ergodox: ['{layouts.web}/kla_ergodox/*.json'],
	kalamine_1dk: ['{layouts.kalamine}/1dk/*.toml'],
	kalamine_analyse: ['{layouts.kalamine}/standard/*_analyse.toml'],
	kalamine_standard: ['{layouts.kalamine}/standard/*.toml', URLS],
	anything_else: ['{layouts.web}/kla_ergodox/*.json']
};

test('each name lists its own folder', () => {
	for (const [name, call] of Object.entries(PATTERNS)) {
		const calls = glob(['x_v1.2.3.bin']);
		assert.deepEqual(versions.getFilteredFileVersions(name), ['1.2.3'], name);
		assert.deepEqual(calls, [call], name);
	}
});

test('every pattern starts with an id the site build resolves to a folder', () => {
	for (const [pattern] of Object.values(PATTERNS)) {
		const alias = aliases.pathAliases().filter(({ find }) => find.test(pattern));
		assert.equal(alias.length, 1, pattern);
		const folder = path.dirname(pattern.replace(alias[0].find, alias[0].replacement));
		assert.ok(folder.startsWith(repoPaths.REPO_ROOT.replaceAll('\\', '/')), folder);
		assert.ok(!folder.includes('{'), folder);
	}
});

test('the standard layouts leave the analysis files out, other lists keep them', () => {
	const files = ['a_v1.0.0.toml', 'a_v2.0.0_analyse.toml'];
	glob(files);
	assert.deepEqual(versions.getFilteredFileVersions('kalamine_standard'), ['1.0.0']);
	assert.deepEqual(versions.getFilteredFileVersions('kalamine_analyse'), ['1.0.0', '2.0.0']);
});

test('a version is three numbers after a v; other files are ignored', () => {
	glob(['readme', 'a_v1.2.zip', 'a_1.2.3.zip', 'a_v10.20.30.zip', 'b_v4.5.6+.zip']);
	assert.deepEqual(versions.getFilteredFileVersions('kla_iso'), ['10.20.30', '4.5.6']);
});

test('a prefix keeps the versions that start with it', () => {
	glob(['v1.2.0', 'v2.1.0', 'v2.1.4', 'v12.0.0']);
	const list = (prefix) => versions.getFilteredFileVersions('kla_iso', prefix);
	assert.deepEqual(list('2.1'), ['2.1.0', '2.1.4']);
	assert.deepEqual(list('2'), ['2.1.0', '2.1.4']);
	assert.deepEqual(list('9'), []);
	assert.deepEqual(list(''), ['1.2.0', '2.1.0', '2.1.4', '12.0.0']);
});

test('the latest version compares numbers, part by part', () => {
	const latest = (files) => (glob(files), versions.getLatestVersion('kla_iso'));
	assert.equal(latest(['v9.0.0', 'v10.0.0', 'v2.0.0']), '10.0.0');
	assert.equal(latest(['v1.10.0', 'v1.9.0', 'v1.2.0']), '1.10.0');
	assert.equal(latest(['v1.1.9', 'v1.1.10', 'v1.1.2']), '1.1.10');
	assert.equal(latest(['v2.0.0', 'v1.9.9']), '2.0.0');
	assert.equal(latest(['a_v1.0.0', 'b_v1.0.0']), '1.0.0');
	assert.equal(latest(['v1.0.1', 'v1.0.0']), '1.0.1');
	assert.equal(latest(['v1.0.0', 'v1.0.1']), '1.0.1');
	assert.equal(latest([]), null);
});

test('a prefix with a match answers within it', () => {
	glob(['v2.1.0', 'v2.1.3', 'v2.9.0', 'v3.0.0']);
	assert.equal(versions.getLatestVersion('kla_iso', '2.1'), '2.1.3');
});

test('a prefix without a match is shortened one part at a time', () => {
	glob(['v2.1.0', 'v2.9.0', 'v3.0.0']);
	const latest = (prefix) => versions.getLatestVersion('kla_iso', prefix);
	assert.equal(latest('2.1.5'), '2.1.0');
	assert.equal(latest('2.5'), '2.9.0');
	assert.equal(latest('2.5.5'), '2.9.0');
});

test('when no shorter prefix matches, every version competes', () => {
	glob(['v2.1.0', 'v3.0.0']);
	assert.equal(versions.getLatestVersion('kla_iso', '7.1.1'), '3.0.0');
	assert.equal(versions.getLatestVersion('kla_iso', '7'), '3.0.0');
	glob([]);
	assert.equal(versions.getLatestVersion('kla_iso', '7.1'), null);
});

await run('site-lib-versions');
