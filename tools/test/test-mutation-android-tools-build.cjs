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
const COMPLETE_APK = 'app-asset_stem-android.apk';
const APK = COMPLETE_APK.replace('.apk', '-light.apk');
const LIGHT = { PHONE_DATA: 'light' };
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
const GENERATED = ['R.java', 'Shared.java'].map((file) => at(APP, 'out', 'gen', 'keyboard', file));

/** The calls of a whole build, for one key and one final name. */
const expected = ({ key, pass, apk, zip, platform = PLATFORM, raw = 'raw.apk', packed = [] }) =>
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
		...packed,
		['zipalign', ['-f', ...zip, '-p', '4', raw, 'aligned.apk'], OUT],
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
const release = box.build([], LIGHT);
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
assert.equal(release.stdout, `${APP}/out/${APK}: 1.2.3 (45), light\n`);
assert.deepEqual(fs.readdirSync(path.join(OUT, 'classes')), [], 'stale classes are removed');
assert.deepEqual(
	fs.readdirSync(path.join(OUT, 'gen'), { recursive: true }).sort(),
	['keyboard', 'keyboard/R.java', 'keyboard/Shared.java'].map(path.normalize),
	'stale generated sources are removed'
);
// The application compiles the shared data as constants, its colors opaque.
const shared = box.read(`${APP}/out/gen/keyboard/Shared.java`);
for (const line of [
	'static final int KEY_WIDTH = 2;',
	'static final int ACCENT = 0xff0a0b0c;',
	'static final String[] FAMILIES_ID = { "fam" };',
	'static final String[] SWITCHES = { "sound" };',
	'static final String KEY = "the published key";',
	'static final String[] LANGUAGE = { "fr" };'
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

const staged = box.build([], { ...LIGHT, STAGE: 'beta', ANDROID_JAR: '/own/android.jar' });
assert.equal(staged.stdout, `${APP}/out/${APK}: 1.2.3-beta (45), light\n`);
assert.ok(staged.calls[2].argv.includes('/libraries/api.jar:/own/android.jar'));

assert.match(box.build([], { ...LIGHT, SAY: 'aapt' }).stdout, /^aapt speaks$/m, 'a tool is heard');

// =================================
// ======= 2/ The test build =======
// =================================

const jks = path.join(OUT, 'test.jks');
fs.rmSync(OUT, { recursive: true, force: true });
assert.equal(box.build(['--test-key'], LIGHT).status, 0, 'a fresh checkout has no out/');
box.plant(`${APP}/out/test.jks`, 'the key of the previous build');
const test = box.build(['--test-key'], {
	...LIGHT,
	...{ ANDROID_KEYSTORE: '', ANDROID_KEYSTORE_PASS: '' }
});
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
assert.equal(test.stdout, `${APP}/out/test.apk: 1.2.3 (45), light\n`);
assert.notEqual(box.build(['--test-key'], LIGHT).calls[0].pass, keytool.pass, 'one key per build');

// =================================
// ======= 3/ The complete app =====
// =================================

const RAW = path.join(OUT, 'raw-complete.apk');
const PLACE = 'assets/language-files';
const FONT = 'assets/emoji-fonts/one.ttf';
/** Packs the files of the languages and the fonts in the light app, then reads each of them again. */
const packing = (...languages) => [
	['zip', ['-q', '-X', '-D', '-0', '-r', RAW, 'assets'], path.join(OUT, 'carried')],
	['unzip', ['-Z1', path.join(OUT, 'raw.apk')], inApp],
	['unzip', ['-Z1', RAW], inApp],
	...[
		...['list.txt', ...languages.map((language) => `words.${language}.packed`)].map(
			(name) => `${PLACE}/${name}`
		),
		FONT
	].map((place) => ['unzip', ['-p', RAW, place], inApp]),
	['unzip', ['-v', RAW], inApp]
];
const holds = () => JSON.parse(fs.readFileSync(RAW, 'latin1'));
const fonts = { PHONE_FONTS_FOLDER: at('fonts') };
box.plant('fonts/one.ttf', 'a font');
const carrying = box.build([], fonts);
assert.equal(carrying.status, 0, carrying.stderr);
/** Where a tool runs does not matter to unzip, which is given whole paths. */
const placed = (calls) =>
	calls.map((call) => (call.name === 'unzip' ? { ...call, cwd: inApp } : call));
assert.deepEqual(
	placed(carrying.calls),
	expected({
		...{ key: at('keys', 'release.jks'), pass: 'secret', apk: path.join(OUT, COMPLETE_APK) },
		...{ zip: ['-z'], raw: 'raw-complete.apk', packed: packing('en', 'fr') }
	})
);
assert.equal(carrying.stdout, `${APP}/out/${COMPLETE_APK}: 1.2.3 (45), complete\n`);
const light = { manifest: 'light', 'classes.dex': 'code' };
assert.deepEqual(holds(), {
	...{ ...light, [`${PLACE}/list.txt`]: 'published list' },
	...{ [`${PLACE}/words.fr.packed`]: 'fr', [`${PLACE}/words.en.packed`]: 'en' },
	[FONT]: 'a font'
});

// What only the complete app has keeps its place among the assets, and one of an earlier build is gone.
const DRAWN = 'themes/pictures.zip';
box.plant(`${APP}/out/complete-only/old.zip`, 'of an earlier build');
assert.equal(box.build([], { ...fonts, ONLY_COMPLETE: DRAWN }).status, 0);
assert.equal(holds()[`assets/${DRAWN}`], 'drawn');
assert.ok(!Object.keys(holds()).includes('assets/old.zip'));
const without = JSON.parse(fs.readFileSync(path.join(OUT, 'raw.apk'), 'latin1'));
assert.ok(!Object.keys(without).includes(`assets/${DRAWN}`), 'the light app does not carry it');

// Fewer languages, and in a build of the tests the files it made and signed itself, and a font of squares.
assert.equal(box.build([], { ...fonts, PHONE_LANGUAGES: 'en' }).status, 0);
assert.deepEqual(Object.keys(holds()).length, 5);
assert.equal(box.build(['--test-key'], { PHONE_LANGUAGES: 'fr' }).status, 0);
assert.deepEqual(holds(), {
	...{ ...light, [`${PLACE}/list.txt`]: 'list of this build, signed' },
	...{ [`${PLACE}/words.fr.packed`]: 'fr', [FONT]: 'squares' }
});
// That build knows the key it signed them with, and keeps its private half beside them for the suites.
const { createPublicKey } = require('node:crypto');
const own = createPublicKey(fs.readFileSync(path.join(OUT, 'trial-key.pem')))
	.export({ type: 'spki', format: 'der' })
	.toString('base64');
assert.ok(box.read(`${APP}/out/gen/keyboard/Shared.java`).includes(`KEY = "${own}"`));

// Nothing but these files is ever added: a model least of all, which is a download of its own.
const slipped = box.build([], { ...fonts, SLIP: 'assets/model.gguf' });
assert.equal(slipped.status, 1);
assert.equal(
	slipped.stderr.trim(),
	'the complete app is not the light one with the files it carries'
);
assert.ok(!slipped.calls.some(({ name }) => name === 'apksigner'), 'nothing is signed');

// A release without the fonts of the styles is no complete one, and too heavy ones stop it.
const bare = box.build();
assert.equal(bare.status, 1);
assert.match(
	bare.stderr,
	/^PHONE_FONTS_FOLDER is missing: make-emoji-fonts\.mjs <folder> --carried$/m
);
box.plant('fonts/one.ttf', 'x'.repeat(60_000_001));
const heavy = box.build([], fonts);
assert.equal(heavy.status, 1);
assert.match(heavy.stderr, /^the fonts of the emojis weigh 60000001 bytes, more than 60000000$/m);

// ===============================
// ======= 4/ The refusals =======
// ===============================

const refused = (args, env, message, steps) => {
	const child = box.build(args, { ...LIGHT, ...env });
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

refused([], { PHONE_DATA: 'heavy' }, 'PHONE_DATA is complete or light', []);
refused(
	...[
		[],
		{ ...LIGHT, PHONE_LANGUAGES: 'fr' },
		'PHONE_LANGUAGES: a light application carries no language',
		[]
	]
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
assert.equal(box.build([], { ...LIGHT, PATH: `${at('empty')}:${at('bin')}` }).status, 0);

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
// ======= 5/ What is exported ======
// ==================================

const script = `const build = require(${JSON.stringify(toolSource('build-apk.cjs'))});
const runner = require(${JSON.stringify(toolSource('run-tool.cjs'))});
runner.run('aapt', ['one']);
runner.run('aapt', ['two'], ${JSON.stringify(at('bin'))});
runner.run(${JSON.stringify(at('bin', 'aapt'))}, ['three']);
const { releaseKey, testKey, withFiles, apkOf, ...values } = build;
const { run, ...folders } = runner;
if ([releaseKey, testKey, withFiles].some((f) => typeof f !== 'function')) throw new Error('no key');
console.log(JSON.stringify({ ...values, ...folders, APK: apkOf('light'), frozen: Object.isFrozen(build) && Object.isFrozen(runner) }));`;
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
	RAW_APK: 'raw.apk',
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
