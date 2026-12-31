// tools/test/mutation/tools/build/phone_probe.test.js

/**
 * ==============================================================================
 * MODULE: Android Probe Tests
 * DESCRIPTION:
 * Runs build-probe.cjs ({ergoptia.android}/tools) with scripted programs that read and
 * write files as those of Android do: the probe is built from its own sources, and signed
 * with the one key that lets it into the keyboard.
 *
 * ROOT CAUSE ENCODED:
 * Android refuses a probe signed with another key, or that names another application, and
 * every test on a real phone is then red for a reason none of them tells.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import { load } from '../lib/load-source.js';
import { sandbox, toolOf } from './lib/phone-tools.js';

const ANDROID = 'ergoptia.android';

/** The tool, over an output that an earlier probe left unless `first`. */
function probe(t, { main = true, first = false } = {}) {
	const box = sandbox(t);
	const device = `${ANDROID}/tests/device`;
	const text =
		'<manifest package="{application_id}.probe" android:targetPackage="{application_id}"/>';
	box.plant(`${device}/AndroidManifest.xml`, text);
	for (const name of ['Probe.java', 'Field.java', 'notes.md']) box.plant(`${device}/${name}`);
	box.plant('out/test.apk', 'the keyboard');
	if (!first) box.plant('out/probe/classes/Old.class', 'old');
	const calls = [];
	const seen = {};
	const run = (program, args, cwd) => {
		calls.push([program, ...args]);
		const at = (name) => path.resolve(cwd ?? box.at(ANDROID), name);
		if (program === 'aapt' && args[0] === 'package') {
			seen.manifest = fs.readFileSync(at('AndroidManifest.xml'), 'utf8');
			fs.writeFileSync(at('raw.apk'), 'resources');
		}
		if (program === 'javac') {
			assert.deepEqual(fs.readdirSync(at('classes')), [], 'no class of an earlier probe');
			fs.writeFileSync(at('classes/Probe.class'), 'class');
		}
		if (program === 'dalvik-exchange')
			fs.copyFileSync(at('classes/Probe.class'), at('classes.dex'));
		if (program === 'aapt' && args[0] === 'add')
			fs.appendFileSync(at('raw.apk'), ` and ${fs.readFileSync(at('classes.dex'))}`);
		if (program === 'zipalign') fs.copyFileSync(at('raw.apk'), args.at(-1));
	};
	const bundles = [];
	const { exports, console: said } = load(toolOf('android', 'build-probe.cjs'), {
		main,
		fakes: {
			...{ fs, '#paths': box.paths },
			'#products': { manifest: { reverse_dns: { current: 'org.example' } } },
			'./build-apk.cjs': {
				TEST_APK: 'test.apk',
				testKey: () => (calls.push(['key']), '/keys/test.jks')
			},
			'./build-bundle.cjs': { testApks: (key) => bundles.push(key) },
			'./bundletool.cjs': { TEST_APKS: 'test.apks' },
			'./run-tool.cjs': { OUT: box.at('out'), run },
			'./libraries.cjs': { files: (use) => [`/lib/${use}.jar`], runTool: (start) => start() }
		}
	});
	return { box, calls, seen, bundles, exports, said };
}

test('the probe is the package of its own sources, and names the keyboard it enters', (t) => {
	for (const first of [true, false]) {
		const { box, seen, said, exports } = probe(t, { first });
		assert.equal(
			seen.manifest,
			'<manifest package="org.example.clavier.probe" android:targetPackage="org.example.clavier"/>'
		);
		assert.equal(box.read('out/probe.apk'), 'resources and class');
		assert.equal(box.read('out/test.apk'), 'the keyboard', 'the build beside it stays');
		assert.equal(exports.PROBE_APK, 'probe.apk');
		assert.deepEqual(said.out, ['probe.apk, test.apk and test.apks, signed with one key']);
	}
});

test('each program gets its files, and one key signs the three packages', (t) => {
	const { box, calls, bundles } = probe(t);
	const device = (name) => box.at(ANDROID, 'tests', 'device', name);
	const sign = (name) => [
		...['apksigner', 'sign', '--ks', '/keys/test.jks', '--ks-pass'],
		...['env:ANDROID_KEYSTORE_PASS', box.at('out', name)]
	];
	assert.deepEqual(calls, [
		[
			...['aapt', 'package', '-f', '-M', 'AndroidManifest.xml', '-S', device('res')],
			...['-I', '/lib/api.jar', '-F', 'raw.apk']
		],
		[
			...['javac', '-nowarn', '-Xlint:-options', '-encoding', 'UTF-8', '--release', '8'],
			...['-classpath', '/lib/api.jar', '-d', 'classes', device('Field.java'), device('Probe.java')]
		],
		['dalvik-exchange', '--dex', '--min-sdk-version=26', '--output=classes.dex', 'classes'],
		['aapt', 'add', 'raw.apk', 'classes.dex'],
		['zipalign', '-f', '-p', '4', 'raw.apk', box.at('out', 'probe.apk')],
		...[['key'], sign('probe.apk'), sign('test.apk')]
	]);
	assert.deepEqual(bundles, ['/keys/test.jks']);
});

test('read by another tool, it builds nothing', (t) => {
	const { calls } = probe(t, { main: false });
	assert.deepEqual(calls, []);
});
