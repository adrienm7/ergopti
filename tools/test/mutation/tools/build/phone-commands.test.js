// tools/test/mutation/tools/build/phone-commands.test.js

/**
 * ==============================================================================
 * MODULE: Phone Build Commands Tests
 * DESCRIPTION:
 * Runs android.cjs and ios.cjs ({tools.build}) with recorded child processes: the
 * tool each command starts, the exit code it gives back, and the folder a
 * release is made of.
 *
 * ROOT CAUSE ENCODED:
 * The exit code tells a refused download from a red test, so it must reach CI
 * unchanged. A release whose checksum is not the one of its APK installs nowhere.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import zlib from 'node:zlib';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { exitCode, fakeProcess, load, tool } from '../lib/load-source.js';

const ANDROID = (name) => repoPaths.abs('ergoptia.android', 'tools', name);
const IOS = repoPaths.abs('ergoptia.ios');

/**
 * Runs one command.
 * @param {string} name The script.
 * @param {string[]} args Its arguments.
 * @param {{result?: object, platform?: string, fakes?: object}} [options]
 * @returns {{calls: Array, code: number, out: string[], process: object, said: object}} What it started and gave back.
 */
function run(name, args, { result = { status: 0 }, platform = 'linux', fakes = {} } = {}) {
	const calls = [];
	const spawnSync = (program, argv, options) => {
		calls.push([program, ...argv]);
		assert.deepEqual(options, { stdio: 'inherit' }, 'the user reads the tool as it runs');
		return result;
	};
	const process = fakeProcess({ argv: ['node', name, ...args], platform });
	let loaded;
	const code = exitCode(() => {
		loaded = load(tool('build', name), {
			main: true,
			process,
			fakes: { child_process: { spawnSync }, fs: {}, ...fakes }
		});
	});
	return { calls, code, out: loaded?.console.out ?? [], process, said: loaded?.console };
}

test('each Android command starts its tool with its own arguments', () => {
	for (const [args, script, passed] of [
		[['libraries'], 'libraries.cjs', []],
		[['test', '--raise'], 'run-tests.cjs', ['--raise']],
		[['bench', '--quick', '2'], 'bench.cjs', ['--quick', '2']],
		[['pictures'], 'make-pictures.cjs', []],
		[['store'], 'store-pictures.cjs', []]
	]) {
		const { calls, code, out } = run('android.cjs', args);
		assert.deepEqual(calls, [['/bin/node', ANDROID(script), ...passed]]);
		assert.deepEqual([code, out], [-1, []]);
	}
});

test('an Android command that is not whole starts nothing', () => {
	for (const args of [
		[],
		['tests'],
		['libraries', 'x'],
		['pictures', 'x'],
		['store', 'x'],
		['release'],
		['release', 'a', 'b']
	])
		assert.throws(() => run('android.cjs', args), /^Error: usage: android\.cjs libraries \| test/);
});

test('the exit code of a tool is given back', () => {
	for (const [name, args] of [
		['android.cjs', ['test']],
		['ios.cjs', ['prepare']]
	]) {
		assert.equal(run(name, args, { result: { status: 75 } }).code, 75);
		assert.equal(run(name, args, { result: { status: null, signal: 'SIGKILL' } }).code, 1);
		assert.throws(() => run(name, args, { result: { error: new Error('no node') } }), /no node/);
	}
});

test('an Android release holds the signed file, its checksum, its languages and its bundle', (t) => {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'android-release-'));
	t.after(() => fs.rmSync(root, { recursive: true, force: true }));
	const out = path.join(root, 'out');
	const to = path.join(root, 'new', 'release');
	fs.mkdirSync(path.join(out, 'languages'), { recursive: true });
	const planted = {
		'app.apk': 'signed',
		'app.aab': 'bundle',
		'map.txt': 'lines',
		'languages/fr.gz': 'words'
	};
	for (const [file, text] of Object.entries(planted)) fs.writeFileSync(path.join(out, file), text);
	const fakes = {
		fs,
		[ANDROID('build-apk.cjs')]: { APK: 'app.apk', MAPPING: 'map.txt', VERSION_NAME: '1.2.3' },
		[ANDROID('run-tool.cjs')]: { OUT: out },
		[ANDROID('build-bundle.cjs')]: { BUNDLE: 'app.aab' }
	};
	const { calls, out: said } = run('android.cjs', ['release', to], { fakes });
	assert.deepEqual(calls, [
		['/bin/node', ANDROID('build-apk.cjs')],
		['/bin/node', ANDROID('build-bundle.cjs')]
	]);
	const digest = crypto.createHash('sha256').update('signed').digest('hex');
	const mapping = path.join(to, 'app-map.txt.gz');
	assert.equal(zlib.gunzipSync(fs.readFileSync(mapping)).toString(), 'lines');
	fs.rmSync(mapping);
	const released = fs
		.readdirSync(to)
		.map((file) => [file, fs.readFileSync(path.join(to, file), 'utf8')]);
	assert.deepEqual(Object.fromEntries(released), {
		'app.aab': 'bundle',
		'app.apk': 'signed',
		'app.apk.sha256': `${digest}  app.apk\n`,
		'fr.gz': 'words'
	});
	assert.deepEqual(said, ['app.apk 1.2.3']);
});

test('a build that fails leaves no release', (t) => {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'android-release-'));
	t.after(() => fs.rmSync(root, { recursive: true, force: true }));
	const to = path.join(root, 'release');
	const { calls, code } = run('android.cjs', ['release', to], {
		result: { status: 2 },
		fakes: { fs }
	});
	assert.equal(code, 2);
	assert.equal(calls.length, 1, 'the bundle is not built after a refused APK');
	assert.ok(!fs.existsSync(to));
});

test('each iOS command makes the resources first, and the project on a Mac only', () => {
	const script = (name) => ['/bin/node', path.join(IOS, 'tools', name)];
	assert.deepEqual(run('ios.cjs', ['prepare']).calls, [script('make-resources.mjs')]);
	assert.deepEqual(run('ios.cjs', ['prepare'], { platform: 'darwin' }).calls, [
		script('make-resources.mjs'),
		script('make-project.mjs')
	]);
	assert.deepEqual(run('ios.cjs', ['simulator', 'iPhone 16', 'iPad']).calls, [
		[...script('run-simulator.mjs'), 'iPhone 16', 'iPad']
	]);
	for (const args of [
		[],
		['units'],
		['prepare', 'x'],
		['unit', 'x'],
		['unit', '--raise', '--places']
	])
		assert.throws(
			() => run('ios.cjs', args),
			/^Error: usage: ios\.cjs prepare \| unit \[--places \| --raise\] \| ipa \[variant\] \| check-ipa <file> \| simulator/
		);
});

test('the sources of iOS are read, then its tests are measured on Linux and only run on a Mac', async () => {
	const sources = path.join(IOS, 'src');
	const listed = (folder, options) => {
		assert.deepEqual([folder, options], [sources, { recursive: true }]);
		return ['app/HomeView.swift', 'app', 'Info.plist', 'shared/Store.swift'];
	};
	const unit = (args, { platform, wrong } = {}) => {
		const asked = [];
		const measured = async (options) => {
			asked.push(options);
			if (wrong) throw new Error(wrong);
		};
		const swift = { measured, plain: () => asked.push('plain') };
		return {
			...run('ios.cjs', ['unit', ...args], {
				...(platform && { platform }),
				fakes: { fs: { readdirSync: listed }, '../coverage/phones/swift.cjs': swift }
			}),
			asked
		};
	};
	const { calls, asked, code } = unit([]);
	const files = ['app/HomeView.swift', 'shared/Store.swift'].map((name) =>
		path.join(sources, ...name.split('/'))
	);
	assert.deepEqual(calls, [
		['swiftc', '-frontend', '-parse', ...files],
		['/bin/node', path.join(IOS, 'tools', 'make-resources.mjs')]
	]);
	assert.deepEqual([asked, code], [[{}], -1]);
	assert.deepEqual(unit(['--places']).asked, [{ places: true }]);
	assert.deepEqual(unit(['--raise']).asked, [{ raise: true }]);
	assert.deepEqual(unit([], { platform: 'darwin' }).asked, ['plain']);
	const red = unit([], { wrong: 'swift failed (1)' });
	await new Promise(setImmediate);
	assert.deepEqual([red.process.exitCode, red.said.err], [1, ['swift failed (1)']]);
});
