// tools/test/mutation/tools/build/phone_bundle.test.js

/**
 * ==============================================================================
 * MODULE: Android App Bundle Tests
 * DESCRIPTION:
 * Runs build-bundle.cjs ({ergoptia.android}/tools) whole in a folder of the test:
 * scripted programs of Google and Java read and write files as the real ones do, so
 * a file that is not where the next one looks for it stops the run.
 *
 * ROOT CAUSE ENCODED:
 * The bundle is what Google Play gives every phone. Resources with other numbers than
 * those of the classes, a module without its code or a signature that does not hold
 * build without a word, and the keyboard stops on the phone.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import { fakeProcess, load } from '../lib/load-source.js';
import { sandbox, toolOf } from './lib/phone-tools.js';

const APP = 'org.example.clavier';
const SYMBOLS = [
	'int color page 0x7f020001',
	'int layout key 0x7f030002',
	'int[] styleable Key { 0x7f010000 }',
	'int styleable Key_size 0x7f010003',
	''
].join('\n');
const JARS = {
	api: ['/lib/android.jar'],
	aapt2: ['/lib/aapt2.jar'],
	bundle: ['/lib/bundletool.jar', '/lib/guava.jar'],
	test: ['/lib/robolectric.jar', '/lib/javax.inject-1.jar']
};
const KEYTOOL = 'Keystore type: PKCS12\n\nAlias name: ours\nCreation date: today\n';

/** What each program reads and writes, by its name and the word that says what it does. */
function programs(box, { linked, aab }) {
	const out = (...parts) => box.at('out', ...parts);
	const text = (file) => fs.readFileSync(file, 'utf8');
	return {
		'unzip -q /lib/aapt2.jar': ([, , name, , to]) =>
			fs.writeFileSync(path.join(to, name), 'aapt2', { mode: 0o644 }),
		'unzip -q': ([, , , to]) => {
			fs.writeFileSync(path.join(to, 'AndroidManifest.xml'), 'binary manifest');
			fs.writeFileSync(path.join(to, 'resources.pb'), 'resources');
		},
		'compile --dir': ([, , folder, , to], cwd) =>
			fs.writeFileSync(path.join(cwd, to), `flat of ${text(path.join(folder, 'one.xml'))}`),
		'link --proto-format': (args, cwd) => {
			assert.equal(fs.statSync(path.join(cwd, 'aapt2')).mode & 0o777, 0o755, 'it can be started');
			assert.equal(text(path.join(cwd, 'res.zip')), 'flat of <one/>');
			const ids = text(path.join(cwd, 'ids.txt'));
			assert.equal(ids, `${APP}:color/page = 0x7f020001\n${APP}:layout/key = 0x7f030002\n`);
			fs.writeFileSync(path.join(cwd, 'R.txt'), linked);
			fs.writeFileSync(path.join(cwd, 'linked.zip'), 'linked');
		},
		'zip -q -r': ([, , to, what], cwd) => {
			const inside = fs
				.readdirSync(path.join(cwd, what), { recursive: true, withFileTypes: true })
				.filter((entry) => entry.isFile())
				.map((entry) => path.join(entry.parentPath, entry.name));
			const files = inside.map((file) => [path.relative(cwd, file), text(file)]);
			fs.writeFileSync(to, JSON.stringify(Object.fromEntries(files.sort())));
		},
		'build-bundle': () =>
			fs.writeFileSync(out('bundle', 'unsigned.aab'), text(out('bundle', 'base.zip'))),
		'build-apks': () => {
			const { mode } = fs.statSync(out('bundle', 'pass.txt'));
			assert.equal(mode & 0o077, 0, 'nobody else reads the password');
			assert.equal(text(out('bundle', 'pass.txt')), 'secret');
		},
		'-keystore': (args) => fs.writeFileSync(args.at(-3), aab ?? 'signed')
	};
}

/** The tool over these programs; `fails` names the one that stops. */
function tool(t, options = {}) {
	const { argv = [], main = true, symbols = SYMBOLS, linked = SYMBOLS, jars = JARS } = options;
	const { keytool = { status: 0, stdout: KEYTOOL }, verified = 'jar verified.\n', fails } = options;
	const box = sandbox(t);
	if (options.built !== false) {
		box.plant('out/R.txt', symbols);
		box.plant('out/res/one.xml', '<one/>');
		box.plant('out/AndroidManifest.xml', '<manifest/>');
		box.plant('out/classes.dex', 'code');
	}
	if (!options.first) box.plant('out/bundle/base/stale.txt', 'from the last build');
	const [calls, asked] = [[], []];
	const known = programs(box, { linked, ...options });
	const run = (program, args, cwd) => {
		const line = [path.basename(program), ...args].join(' ');
		calls.push([program, ...args]);
		if (fails && line.includes(fails)) throw new Error(`${fails} failed`);
		const name = Object.keys(known).find((words) => line.includes(words));
		known[name]?.(args, cwd);
	};
	const spawnSync = (program, args, settings) => {
		asked.push([program, args, settings]);
		return program === 'keytool' ? keytool : { status: 0, stdout: verified };
	};
	const libraries = { files: (use) => jars[use] };
	const build = { OUT: box.at('out'), run };
	const { exports: google } = load(toolOf('android', 'bundletool.cjs'), {
		fakes: { './libraries.cjs': libraries, './run-tool.cjs': build }
	});
	let wrong;
	const loaded = load(toolOf('android', 'build-bundle.cjs'), {
		main,
		process: fakeProcess({
			argv: ['node', 'build-bundle.cjs', ...argv],
			env: { ANDROID_KEYSTORE_PASS: 'secret', LC_ALL: 'fr_FR' }
		}),
		fakes: {
			...{ fs, child_process: { spawnSync } },
			'#products': {
				manifest: { reverse_dns: { current: 'org.example' } },
				name: (product, kind) => `${product}-${kind}`
			},
			'./build-apk.cjs': {
				...{ VERSION: { code: 45 }, VERSION_NAME: '1.2.3' },
				releaseKey: () => '/keys/release.jks'
			},
			'./bundletool.cjs': google,
			'./run-tool.cjs': build,
			'./libraries.cjs': {
				...libraries,
				runTool: (start) => {
					try {
						start();
					} catch (error) {
						wrong = error;
					}
				}
			}
		}
	});
	return { ...loaded, box, calls, asked, wrong };
}

const NAME = 'app-asset_stem-android.aab';

test('the bundle holds the code, the resources and the manifest where a store wants them', (t) => {
	const { box, wrong, console: said } = tool(t);
	assert.equal(wrong, undefined);
	assert.deepEqual(box.json('out/bundle/base.zip'), {
		'dex/classes.dex': 'code',
		'manifest/AndroidManifest.xml': 'binary manifest',
		'resources.pb': 'resources'
	});
	assert.equal(box.read(`out/${NAME}`), 'signed');
	assert.deepEqual(said.out, [`${NAME}: 1.2.3 (45)`]);
});

test('each program gets the files of this build, in this order', (t) => {
	const { box, calls } = tool(t);
	const out = (...parts) => box.at('out', ...parts);
	const bundle = (...parts) => out('bundle', ...parts);
	const aapt2 = bundle('aapt2');
	const jars = [...JARS.bundle, '/lib/javax.inject-1.jar'].join(path.delimiter);
	const google = ['java', '-cp', jars, 'com.android.tools.build.bundletool.BundleToolMain'];
	assert.deepEqual(calls, [
		['unzip', '-q', '/lib/aapt2.jar', 'aapt2', '-d', bundle()],
		[aapt2, 'compile', '--dir', out('res'), '-o', 'res.zip'],
		[
			...[aapt2, 'link', '--proto-format', '--auto-add-overlay', '-I', '/lib/android.jar'],
			...['-o', 'linked.zip', '--manifest', out('AndroidManifest.xml'), '-A', out('assets')],
			...['--stable-ids', 'ids.txt', '--output-text-symbols', 'R.txt', 'res.zip']
		],
		['unzip', '-q', bundle('linked.zip'), '-d', bundle('base')],
		['zip', '-q', '-r', bundle('base.zip'), '.'],
		[
			...[...google, 'build-bundle', `--modules=${bundle('base.zip')}`],
			`--output=${bundle('unsigned.aab')}`
		],
		[...google, 'validate', `--bundle=${bundle('unsigned.aab')}`],
		[
			...['jarsigner', '-keystore', '/keys/release.jks'],
			...['-storepass:env', 'ANDROID_KEYSTORE_PASS', '-digestalg', 'SHA-256'],
			...['-sigalg', 'SHA256withRSA', '-signedjar', out(NAME), bundle('unsigned.aab'), 'ours']
		]
	]);
});

test('the key and the signature are asked in English, whatever the language of the host', (t) => {
	const { box, asked } = tool(t);
	const [[, listed, settings], [verifier, verified, told]] = asked;
	assert.deepEqual(listed, [
		...['-list', '-rfc', '-keystore', '/keys/release.jks'],
		...['-storepass:env', 'ANDROID_KEYSTORE_PASS']
	]);
	assert.equal(asked[0][0], 'keytool');
	// « Alias name » is a word of the language of the host.
	assert.deepEqual(settings, {
		...{ encoding: 'utf8', env: { ANDROID_KEYSTORE_PASS: 'secret', LC_ALL: 'C' } }
	});
	assert.deepEqual(
		[verifier, verified, told],
		['jarsigner', ['-verify', box.at('out', NAME)], { encoding: 'utf8' }]
	);
});

test('a resource whose number is not that of the classes stops the build', (t) => {
	const moved = tool(t, { linked: SYMBOLS.replace('0x7f030002', '0x7f030009') });
	assert.equal(moved.wrong.message, 'the bundle moves resources: layout/key,0x7f030002');
	assert.ok(!moved.calls.some(([program]) => program === 'java'), 'nothing is packed');
	const none = tool(t, { symbols: '' });
	assert.equal(none.wrong.message, 'R.txt names no resource: build-apk.cjs comes first');
	assert.deepEqual(none.calls, []);
});

test('the first bundle of a computer needs no folder, and says which file it lacks', (t) => {
	assert.equal(tool(t, { first: true }).wrong, undefined);
	const { wrong, box } = tool(t, { first: true, built: false });
	assert.equal(wrong.path, box.at('out', 'R.txt'));
});

test('a keystore that does not open, or holds two keys, signs nothing', (t) => {
	for (const [keytool, shows] of [
		[{ status: 1, stdout: KEYTOOL }, 1],
		[{ status: 0, stdout: `${KEYTOOL}Alias name: other\n` }, 2],
		[{ status: null, stdout: null }, 0]
	]) {
		const { wrong, calls } = tool(t, { keytool });
		assert.equal(wrong.message, `the keystore must open and hold one key; it shows ${shows}`);
		assert.ok(!calls.some(([program]) => program === 'jarsigner'));
	}
});

test('a signature that does not hold is refused with what jarsigner says', (t) => {
	for (const verified of ['jar is unsigned.\n', 'no jar verified.\n', 'jar verified. not\n']) {
		const { wrong, box, console: said } = tool(t, { verified });
		assert.equal(wrong.message, `${box.at('out', NAME)}: ${verified.trim()}`);
		assert.deepEqual(said.out, []);
	}
	assert.equal(tool(t, { verified: 'Warning\n\njar verified.\n\nmore\n' }).wrong, undefined);
});

test('an argument, or a lock without the library Google needs, starts nothing', (t) => {
	const more = tool(t, { argv: ['--test'] });
	assert.equal(more.wrong.message, 'usage: build-bundle.cjs');
	assert.deepEqual(more.calls, []);
	for (const test of [['/lib/other.jar'], ['/lib/javax.inject-1.jar', '/x/javax.inject-2.jar']]) {
		const { wrong } = tool(t, { jars: { ...JARS, test } });
		assert.equal(wrong.message, 'libraries.json: javax.inject was expected once');
	}
});

test('the APKs of the tests come from the bundle, and the password does not stay', (t) => {
	const { exports, box, calls } = tool(t, { main: false });
	assert.deepEqual(calls, [], 'read by another tool, it builds nothing');
	exports.testApks('/keys/test.jks');
	assert.ok(
		calls.some((call) => call.includes('build-bundle')),
		'the bundle is made anew'
	);
	const bundle = (...parts) => box.at('out', 'bundle', ...parts);
	assert.deepEqual(calls.at(-1).slice(4), [
		...['build-apks', `--bundle=${bundle('unsigned.aab')}`, `--output=${box.at('out/test.apks')}`],
		...['--overwrite', `--aapt2=${bundle('aapt2')}`, '--ks=/keys/test.jks'],
		...[`--ks-pass=file:${bundle('pass.txt')}`, '--ks-key-alias=ours']
	]);
	assert.ok(!fs.existsSync(bundle('pass.txt')));
	const failing = tool(t, { main: false, fails: 'build-apks' });
	assert.throws(() => failing.exports.testApks('/keys/test.jks'), /build-apks failed/);
	assert.ok(!fs.existsSync(failing.box.at('out', 'bundle', 'pass.txt')), 'nor after a failure');
});
