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
			...{ process, main: true },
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
		[['store'], 'store-pictures.cjs', []],
		[['read'], 'run-tests.cjs', ['--published']]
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

test('an Android release holds the signed file and its checksum, the complete one its bundle too', (t) => {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'android-release-'));
	t.after(() => fs.rmSync(root, { recursive: true, force: true }));
	const out = path.join(root, 'out');
	fs.mkdirSync(out);
	const planted = {
		'complete.apk': 'heavy',
		'light.apk': 'signed',
		'app.aab': 'bundle',
		'map.txt': 'lines'
	};
	for (const [file, text] of Object.entries(planted)) fs.writeFileSync(path.join(out, file), text);
	for (const [variant, text, more] of [
		['complete', 'heavy', { 'app.aab': 'bundle' }],
		['light', 'signed', {}]
	]) {
		const to = path.join(root, 'new', variant);
		const fakes = {
			fs,
			[ANDROID('build-apk.cjs')]: {
				MAPPING: 'map.txt',
				VERSION_NAME: '1.2.3',
				apkOf: (one) => `${one}.apk`
			},
			[ANDROID('carried-files.cjs')]: { COMPLETE: 'complete', variant: () => variant },
			[ANDROID('run-tool.cjs')]: { OUT: out },
			[ANDROID('build-bundle.cjs')]: { BUNDLE: 'app.aab' }
		};
		const { calls, out: said } = run('android.cjs', ['release', to], { fakes });
		assert.deepEqual(
			calls.map(([, script]) => path.basename(script)),
			['build-apk.cjs', ...(variant === 'complete' ? ['build-bundle.cjs'] : [])]
		);
		const apk = `${variant}.apk`;
		const digest = crypto.createHash('sha256').update(text).digest('hex');
		const mapping = path.join(to, 'complete-map.txt.gz');
		assert.equal(
			fs.existsSync(mapping),
			variant === 'complete',
			'one file reads the reports of both'
		);
		if (variant === 'complete') {
			assert.equal(zlib.gunzipSync(fs.readFileSync(mapping)).toString(), 'lines');
			fs.rmSync(mapping);
		}
		const released = fs
			.readdirSync(to)
			.map((file) => [file, fs.readFileSync(path.join(to, file), 'utf8')]);
		assert.deepEqual(Object.fromEntries(released), {
			[apk]: text,
			[`${apk}.sha256`]: `${digest}  ${apk}\n`,
			...more
		});
		assert.deepEqual(said, [`${apk} 1.2.3, 0.0 MB, SHA-256 ${digest}`]);
	}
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
	const asked = [];
	const swift = {
		measured: async (options) => asked.push(['measured', options]),
		plain: (suite) => asked.push(['plain', suite])
	};
	const fakes = { '../coverage/phones/swift.cjs': swift };
	for (const [args, platform] of [
		[['unit'], 'linux'],
		[['unit', '--raise'], 'linux'],
		[['unit'], 'darwin']
	])
		assert.deepEqual(run('ios.cjs', args, { platform, fakes }).calls, [
			[...script('make-resources.mjs'), '--test-key']
		]);
	assert.deepEqual(run('ios.cjs', ['read'], { fakes }).calls, [script('read-files.mjs')]);
	assert.deepEqual(asked, [
		['measured', {}],
		['measured', { raise: true }],
		['plain', undefined],
		['plain', 'PublishedFilesTests']
	]);
	assert.deepEqual(run('ios.cjs', ['prepare', '--test-key']).calls, [
		[...script('make-resources.mjs'), '--test-key']
	]);
	assert.deepEqual(run('ios.cjs', ['simulator', 'iphone', 'figures']).calls, [
		[...script('run-simulator.mjs'), 'iphone', 'figures']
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
			/^Error: usage: ios\.cjs prepare \[--test-key\] \| unit \[--places \| --raise\] \| read \| ipa \[variant\] \| check-ipa <file> \| simulator/
		);
});

test('the tests of iOS are measured on Linux and only run on a Mac', async () => {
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
				fakes: { '../coverage/phones/swift.cjs': swift }
			}),
			asked
		};
	};
	const { calls, asked, code } = unit([]);
	assert.deepEqual(calls, [
		['/bin/node', path.join(IOS, 'tools', 'make-resources.mjs'), '--test-key']
	]);
	assert.deepEqual([asked, code], [[{}], -1]);
	assert.deepEqual(unit(['--places']).asked, [{ places: true }]);
	assert.deepEqual(unit(['--raise']).asked, [{ raise: true }]);
	assert.deepEqual(unit([], { platform: 'darwin' }).asked, ['plain']);
	const red = unit([], { wrong: 'swift failed (1)' });
	await new Promise(setImmediate);
	assert.deepEqual([red.process.exitCode, red.said.err], [1, ['swift failed (1)']]);
});
