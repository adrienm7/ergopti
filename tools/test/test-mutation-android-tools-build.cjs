// tools/test/test-mutation-android-tools-build.cjs

/**
 * ==============================================================================
 * MODULE: Android APK Build Commands Test
 * DESCRIPTION:
 * Runs build-apk.cjs on stand-in tools: the exact commands of a release and of a
 * test build, and every refusal (missing tool, missing key, failed step, option).
 *
 * ROOT CAUSE ENCODED:
 * A step that fails or a tool that is missing must end the build with its name,
 * never leave an unsigned or half-made file taken for the published one.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { apkSandbox, TOOLS, APP } = require('./lib/mutation-android-tools-apk.cjs');
const { TOUCH } = require('./lib/mutation-android-tools-data.cjs');
const { toolSource } = require('./lib/mutation-android-tools-sandbox.cjs');

const box = apkSandbox();
const { at } = box;
const APK = 'app-asset_stem-android.apk';
const OUT = at(APP, 'out');
const inApp = at(APP);
const PLATFORM = '/usr/lib/android-sdk/platforms/android-23/android.jar';
const JAVA_SOURCES = [
	at(APP, 'src', 'keyboard', 'A.java'),
	at('dictionary.package', 'src', 'android', 'engine', 'B.java'),
	at('dictionary.package', '_generated', 'android', 'engine', 'C.java'),
	at('tap_hold.package', 'src', 'android', 'engine', 'D.java'),
	at('tap_hold.package', '_generated', 'android', 'engine', 'E.java')
];
const GENERATED = [
	...['keyboard/R.java', 'keyboard/Shared.java'],
	// One class for each widget Android has.
	...['widgets/keyboard/widgets/clips.java', 'widgets/keyboard/widgets/goal.java']
].map((file) => at(APP, 'out', 'gen', file));

/** The calls of a whole build, for one key and one final name. */
const expected = ({ key, pass, apk, zip, platform = PLATFORM }) =>
	[
		['node', ['--experimental-strip-types', '--no-warnings', toolSource('make-assets.mjs')], inApp],
		[
			'aapt',
			[
				...['package', '-f', '-m', '-J', 'out/gen', '-M', 'out/AndroidManifest.xml'],
				...['--custom-package', 'keyboard', '-S', 'out/res', '-A', 'out/assets'],
				...['-I', '/libraries/api.jar', '-F', 'out/raw.apk', '-0', 'arsc'],
				...['--output-text-symbols', 'out', '-G', 'out/started.pro']
			],
			inApp
		],
		[
			'javac',
			[
				...['-nowarn', '-Xlint:-options', '-encoding', 'UTF-8', '--release', '8'],
				...['-classpath', `/libraries/api.jar:${platform}`, '-d', 'out/classes'],
				...[JAVA_SOURCES[0], ...GENERATED, ...JAVA_SOURCES.slice(1)]
			],
			inApp
		],
		[
			'jar',
			['--create', '--no-manifest', '--file=out/classes.jar', '-C', 'out/classes', '.'],
			inApp
		],
		[
			'java',
			[
				...['-cp', '/libraries/r8.jar', 'com.android.tools.r8.R8', '--release', '--min-api', '26'],
				...['--lib', '/libraries/api.jar', '--lib', platform],
				...['--pg-conf', at(APP, 'data', 'shrink.pro'), '--pg-conf', 'out/started.pro'],
				...['--pg-map-output', 'out/mapping.txt', '--output', 'out', 'out/classes.jar']
			],
			inApp
		],
		['aapt', ['add', 'raw.apk', 'classes.dex'], OUT],
		['zipalign', ['-f', ...zip, '-p', '4', 'raw.apk', 'aligned.apk'], OUT],
		[
			'apksigner',
			[
				...['sign', '--ks', key, '--ks-pass', 'env:ANDROID_KEYSTORE_PASS'],
				...['--min-sdk-version', '26', '--v1-signing-enabled', 'false'],
				...['--out', apk, 'out/aligned.apk']
			],
			inApp
		],
		['apksigner', ['verify', '--min-sdk-version', '26', apk], inApp]
	].map(([name, argv, cwd]) => ({ name, argv, cwd, pass }));

// ====================================
// ======= 1/ The release build =======
// ====================================

for (const stale of ['classes/Old.class', 'gen/Old.java', 'res/old.xml'])
	box.plant(`${APP}/out/${stale}`, 'stale');
const release = box.build();
assert.equal(release.status, 0, release.stderr);
assert.deepEqual(
	release.calls,
	expected({
		key: at('keys', 'release.jks'),
		pass: 'secret',
		apk: path.join(OUT, APK),
		zip: ['-z']
	})
);
assert.equal(release.stdout, `${APP}/out/${APK}: 1.2.3 (45)\n`);
assert.deepEqual(fs.readdirSync(path.join(OUT, 'classes')), [], 'stale classes are removed');
assert.deepEqual(
	fs
		.readdirSync(path.join(OUT, 'gen'), { recursive: true })
		.filter((file) => file.endsWith('.java'))
		.map((file) => path.join(OUT, 'gen', file))
		.sort(),
	GENERATED,
	'stale generated sources are removed'
);
assert.equal(
	fs.readFileSync(GENERATED[3], 'utf8'),
	'package keyboard.widgets;\n\npublic final class goal extends keyboard.Widget {}\n'
);
// The application compiles the shared data as constants, its colors opaque.
const shared = box.read(`${APP}/out/gen/keyboard/Shared.java`);
for (const line of [
	'static final int KEY_WIDTH = 2;',
	'static final int ACCENT = 0xff0a0b0c;',
	'static final String[] FAMILIES_ID = { "fam" };',
	'static final String[] SWITCHES = { "sound" };'
])
	assert.ok(shared.includes(line), `${line}\n${shared}`);
assert.ok(!fs.existsSync(path.join(OUT, 'res', 'old.xml')), 'stale resources are removed');
// Android finds the layout in its list, and its keys where they are.
const map = box.read(`${APP}/out/res/raw/layout_mine.kcm`);
for (const line of ['type OVERLAY', 'map key 16 A', "\tbase: 'a'", "\tshift, capslock: 'A'"])
	assert.ok(map.split('\n').includes(line), `${line}\n${map}`);
const list = box.read(`${APP}/out/res/xml/keyboard_layouts.xml`);
for (const said of ['android:label="A &#38; &#34;B&#34;"', '"@raw/layout_mine"', 'Locale="en"'])
	assert.ok(list.includes(said), `${said}\n${list}`);

const staged = box.build([], { STAGE: 'beta', ANDROID_JAR: '/own/android.jar' });
assert.equal(staged.stdout, `${APP}/out/${APK}: 1.2.3-beta (45)\n`);
assert.ok(staged.calls[2].argv.includes('/libraries/api.jar:/own/android.jar'));

assert.match(box.build([], { SAY: 'aapt' }).stdout, /^aapt speaks$/m, 'a tool is heard');

// =================================
// ======= 2/ The test build =======
// =================================

const jks = path.join(OUT, 'test.jks');
fs.rmSync(OUT, { recursive: true, force: true });
assert.equal(box.build(['--test-key']).status, 0, 'a fresh checkout has no out/');
box.plant(`${APP}/out/test.jks`, 'the key of the previous build');
const test = box.build(['--test-key'], { ANDROID_KEYSTORE: '', ANDROID_KEYSTORE_PASS: '' });
assert.equal(test.status, 0, test.stderr);
const [keytool, ...rest] = test.calls;
assert.match(keytool.pass, /^[0-9a-f]{32}$/);
assert.deepEqual(keytool, {
	name: 'keytool',
	argv: [
		...['-genkeypair', '-keystore', jks, '-alias', 'test', '-dname', 'CN=test'],
		...['-keyalg', 'RSA', '-validity', '1', '-storepass:env', 'ANDROID_KEYSTORE_PASS']
	],
	cwd: inApp,
	pass: keytool.pass,
	keyExisted: false
});
assert.deepEqual(
	rest,
	expected({ key: jks, pass: keytool.pass, apk: path.join(OUT, 'test.apk'), zip: [] })
);
assert.equal(test.stdout, `${APP}/out/test.apk: 1.2.3 (45)\n`);
assert.notEqual(box.build(['--test-key']).calls[0].pass, keytool.pass, 'one key per build');

// ===============================
// ======= 3/ The refusals =======
// ===============================

const refused = (args, env, message, steps) => {
	const child = box.build(args, env);
	assert.equal(child.status, 1, `${message} must end the build`);
	assert.equal(child.stderr.trim(), message);
	assert.equal(child.stdout, '');
	if (steps !== undefined)
		assert.deepEqual(
			child.calls.map(({ name }) => name),
			steps
		);
};
const USAGE = 'usage: build-apk.cjs [--test-key]';
refused(['--release'], {}, USAGE, []);
refused(['--test-key', 'more'], {}, USAGE, []);
refused(['--test-key', '--test-key'], {}, USAGE, []);
refused(
	[],
	{ ANDROID_KEYSTORE_PASS: '' },
	'ANDROID_KEYSTORE_PASS is missing: the password of the signing key',
	[]
);
refused(
	[],
	{ ANDROID_KEYSTORE: '' },
	'ANDROID_KEYSTORE is missing: the file of the signing key',
	[]
);

refused(
	[],
	{ ANDROID_RELEASE_TAG: '' },
	'ANDROID_RELEASE_TAG is missing: the release that holds the languages the app downloads',
	[]
);
assert.equal(
	box.build([], { ANDROID_RELEASE_TAG: '', ANDROID_CARRY_WORDS: '1' }).status,
	0,
	'an app that carries its words needs no release'
);

// A phone stops there, and the suites do not see it: they run on Java.
refused(
	['--test-key'],
	{ LAMBDA_IN: 'keyboard/Held.class' },
	`no phone runs a lambda, write an anonymous class instead: ${path.join('keyboard', 'Held.class')}`,
	['keytool', 'node', 'aapt', 'javac']
);
assert.equal(
	box.build(['--test-key'], { LAMBDA_IN: 'keyboard/note.txt' }).status,
	0,
	'only the classes are read'
);

for (const name of TOOLS) {
	fs.renameSync(at('bin', name), at('bin', `${name}.gone`));
	refused(['--test-key'], {}, `${name} is not installed`);
	fs.renameSync(at('bin', `${name}.gone`), at('bin', name));
}
refused([], { PATH: '' }, 'node is not installed', []);
// Without a PATH there is no tool, whatever lies in a folder under the current one.
box.plant('mutated/node', '#!/bin/sh\n', 0o755);
refused([], { PATH: undefined }, 'node is not installed', []);
refused([], { FAIL_TOOL: 'javac' }, 'javac failed (3)', ['node', 'aapt', 'javac']);
refused([], { KILL_TOOL: 'aapt' }, 'aapt failed (SIGKILL)', ['node', 'aapt']);

// The first folder of PATH that holds the tool wins.
box.plant('first/zipalign', `#!/bin/sh\nexit 7\n`, 0o755);
refused([], { PATH: `${at('first')}:${at('bin')}` }, 'zipalign failed (7)');
assert.equal(box.build([], { PATH: `${at('empty')}:${at('bin')}` }).status, 0);

// Shared data that is gone ends the build before anything is compiled.
fs.renameSync(at(TOUCH, 'shapes.json'), at(TOUCH, 'shapes.gone'));
const gone = box.build();
assert.equal(gone.status, 1);
assert.match(gone.stderr, /ENOENT.*shapes\.json/);
assert.deepEqual(
	gone.calls.map(({ name }) => name),
	['node', 'aapt']
);
fs.renameSync(at(TOUCH, 'shapes.gone'), at(TOUCH, 'shapes.json'));

// A tool that cannot be started says why.
fs.chmodSync(at('bin', 'javac'), 0o644);
const denied = box.build();
assert.equal(denied.status, 1);
assert.match(denied.stderr, /javac.*EACCES|EACCES.*javac/);
fs.chmodSync(at('bin', 'javac'), 0o755);

// ==================================
// ======= 4/ What is exported ======
// ==================================

const script = `const build = require(${JSON.stringify(toolSource('build-apk.cjs'))});
const runner = require(${JSON.stringify(toolSource('run-tool.cjs'))});
runner.run('aapt', ['one']);
runner.run('aapt', ['two'], ${JSON.stringify(at('bin'))});
runner.run(${JSON.stringify(at('bin', 'aapt'))}, ['three']);
const { releaseKey, testKey, ...values } = build;
const { run, ...folders } = runner;
if (typeof releaseKey !== 'function' || typeof testKey !== 'function') throw new Error('no key');
console.log(JSON.stringify({ ...values, ...folders, frozen: Object.isFrozen(build) && Object.isFrozen(runner) }));`;
fs.rmSync(at('calls.log'), { force: true });
const required = box.node(['-e', script], {
	PATH: at('bin'),
	TOOL_LOG: at('calls.log'),
	STAGE: 'alpha'
});
assert.equal(required.status, 0, required.stderr);
assert.deepEqual(JSON.parse(required.stdout), {
	APK,
	ANDROID: inApp,
	OUT,
	MAPPING: 'mapping.txt',
	UBUNTU_SDK: '/usr/lib/android-sdk',
	TEST_APK: 'test.apk',
	VERSION: { name: '1.2.3', code: 45 },
	VERSION_NAME: '1.2.3-alpha',
	frozen: true
});
assert.deepEqual(
	box
		.read('calls.log')
		.trim()
		.split('\n')
		.map(JSON.parse)
		.map((call) => [call.argv[0], call.cwd]),
	[
		['one', inApp],
		['two', at('bin')],
		['three', inApp]
	],
	'requiring the module builds nothing; run() works in the app unless told otherwise'
);

console.log('android tools build commands: ok');
