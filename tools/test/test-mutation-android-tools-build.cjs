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
				...['--output-text-symbols', 'out']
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
			'dalvik-exchange',
			['--dex', '--min-sdk-version=26', '--output=out/classes.dex', 'out/light'],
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

const staged = box.build([], { STAGE: 'beta', ANDROID_JAR: '/own/android.jar' });
assert.equal(staged.stdout, `${APP}/out/${APK}: 1.2.3-beta (45), light\n`);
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
assert.equal(test.stdout, `${APP}/out/test.apk: 1.2.3 (45), light\n`);
assert.notEqual(box.build(['--test-key']).calls[0].pass, keytool.pass, 'one key per build');

// ================================
// ======= 3/ The offline app =====
// ================================

const RAW = path.join(OUT, 'raw-offline.apk');
const PLACE = 'assets/language-files';
/** Packs the files of the languages in the light app, then reads each of them again. */
const packing = (...languages) => [
	['zip', ['-q', '-X', '-D', '-0', '-r', RAW, 'assets'], path.join(OUT, 'carried')],
	['unzip', ['-Z1', path.join(OUT, 'raw.apk')], inApp],
	['unzip', ['-Z1', RAW], inApp],
	...['list.txt', ...languages.map((language) => `words.${language}.packed`)].map((name) => [
		...['unzip', ['-p', RAW, `${PLACE}/${name}`], inApp]
	])
];
const holds = () => JSON.parse(fs.readFileSync(RAW, 'latin1'));
const offline = { PHONE_DATA: 'offline' };
const carrying = box.build([], offline);
assert.equal(carrying.status, 0, carrying.stderr);
const OFFLINE_APK = APK.replace('.apk', '-offline.apk');
/** Where a tool runs does not matter to unzip, which is given whole paths. */
const placed = (calls) =>
	calls.map((call) => (call.name === 'unzip' ? { ...call, cwd: inApp } : call));
assert.deepEqual(
	placed(carrying.calls),
	expected({
		...{ key: at('keys', 'release.jks'), pass: 'secret', apk: path.join(OUT, OFFLINE_APK) },
		...{ zip: ['-z'], raw: 'raw-offline.apk', packed: packing('en', 'fr') }
	})
);
assert.equal(carrying.stdout, `${APP}/out/${OFFLINE_APK}: 1.2.3 (45), offline\n`);
const light = { manifest: 'light', 'classes.dex': 'code' };
assert.deepEqual(holds(), {
	...{ ...light, [`${PLACE}/list.txt`]: 'published list' },
	...{ [`${PLACE}/words.fr.packed`]: 'fr', [`${PLACE}/words.en.packed`]: 'en' }
});

// Fewer languages, and in a build of the tests the files it made and signed itself.
assert.equal(box.build([], { ...offline, PHONE_LANGUAGES: 'en' }).status, 0);
assert.deepEqual(Object.keys(holds()).length, 4);
assert.equal(box.build(['--test-key'], { ...offline, PHONE_LANGUAGES: 'fr' }).status, 0);
assert.deepEqual(holds(), {
	...{ ...light, [`${PLACE}/list.txt`]: 'list of this build, signed' },
	[`${PLACE}/words.fr.packed`]: 'fr'
});
// That build knows the key it signed them with, and keeps its private half beside them for the suites.
const { createPublicKey } = require('node:crypto');
const own = createPublicKey(fs.readFileSync(path.join(OUT, 'trial-key.pem')))
	.export({ type: 'spki', format: 'der' })
	.toString('base64');
assert.ok(box.read(`${APP}/out/gen/keyboard/Shared.java`).includes(`KEY = "${own}"`));

// Nothing but these files is ever added: a model least of all, which is a download of its own.
const slipped = box.build([], { ...offline, SLIP: 'assets/model.gguf' });
assert.equal(slipped.status, 1);
assert.equal(
	slipped.stderr.trim(),
	'the offline app is not the light one with the files of its languages'
);
assert.ok(!slipped.calls.some(({ name }) => name === 'apksigner'), 'nothing is signed');

// ===============================
// ======= 4/ The refusals =======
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

refused([], { PHONE_DATA: 'heavy' }, 'PHONE_DATA is light or offline', []);
refused(
	...[[], { PHONE_LANGUAGES: 'fr' }, 'PHONE_LANGUAGES: a light application carries no language', []]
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

// ----- The lighter class files -----

const { lightened, lighten } = require(toolSource('class-files.cjs'));
const u2 = (n) => Buffer.from([n >> 8, n & 255]);
const u4 = (n) => Buffer.concat([u2(n >>> 16), u2(n & 65535)]);
const text = (value) => Buffer.concat([Buffer.from([1]), u2(value.length), Buffer.from(value)]);
/** Constants 1 to 4 are names, 5 and 6 one long, 7 a class. */
const constants = [
	...['InnerClasses', 'Code', 'EnclosingMethod', 'SourceFile'].map(text),
	Buffer.from([5, 0, 0, 0, 0, 0, 0, 0, 9]),
	Buffer.from([7, 0, 2])
];
const attribute = (name, bytes) => Buffer.concat([u2(name), u4(bytes.length), Buffer.from(bytes)]);
const counted = (all) => Buffer.concat([u2(all.length), ...all]);
/** One class with an interface, a field without attribute and a method with one, then its own attributes. */
const classFile = (attributes) =>
	Buffer.concat([
		...[Buffer.from('cafebabe00000034', 'hex'), u2(8), ...constants],
		...[u2(33), u2(7), u2(7), counted([u2(7)])],
		counted([Buffer.concat([u2(0), u2(2), u2(2), u2(0)])]),
		counted([Buffer.concat([u2(0), u2(2), u2(2), counted([attribute(2, [1, 2, 3])])])]),
		counted(attributes)
	]);
const nested = [attribute(1, [0, 0]), attribute(4, [0, 2]), attribute(3, [0, 7, 0, 0])];
const whole = classFile(nested);
const bare = classFile([nested[1]]);
assert.deepEqual(lightened(whole), bare, 'only what nests a class goes');
assert.deepEqual(lightened(bare), bare, 'a class without them stays as it is');
assert.throws(
	() => lightened(Buffer.concat([whole, u2(0)])),
	/does not end where it says/,
	'a file longer than its own lengths is refused'
);
const strange = Buffer.from(whole);
strange[10] = 99;
assert.throws(() => lightened(strange), /unknown kind 99/);
const [from, to] = [at('light-from'), at('light-to')];
fs.mkdirSync(path.join(from, 'a'), { recursive: true });
fs.writeFileSync(path.join(from, 'a', 'B.class'), whole);
fs.writeFileSync(path.join(from, 'a', 'notes.txt'), '');
fs.mkdirSync(to, { recursive: true });
fs.writeFileSync(path.join(to, 'Old.class'), bare);
lighten(from, to);
assert.deepEqual(fs.readdirSync(to, { recursive: true }).sort(), ['a', path.join('a', 'B.class')]);
assert.deepEqual(fs.readFileSync(path.join(to, 'a', 'B.class')), bare);

// What a list holds, what a method may throw, and a constant the compiler wrote where it is read.
const names = ['Signature', 'Exceptions', 'ConstantValue', 'Code', 'kept'].map(text);
const field = (flags, attributes) => Buffer.concat([u2(flags), u2(5), u2(5), counted(attributes)]);
const members = (fields, methods) =>
	Buffer.concat([
		...[Buffer.from('cafebabe00000034', 'hex'), u2(7), ...names, Buffer.from([7, 0, 5])],
		...[u2(33), u2(6), u2(6), counted([]), counted(fields), counted(methods), counted([])]
	]);
const [FINAL, STATIC_FINAL] = [0x10, 0x18];
const value = attribute(3, [0, 5]);
const code = attribute(4, [1, 2, 3]);
assert.deepEqual(
	lightened(
		members(
			[
				field(STATIC_FINAL, [value]),
				field(FINAL, [value]),
				field(STATIC_FINAL, [attribute(1, [0, 5])])
			],
			[field(1, [code, attribute(2, [0, 1, 0, 6]), attribute(1, [0, 5])])]
		)
	),
	members([field(FINAL, [value]), field(STATIC_FINAL, [])], [field(1, [code])]),
	'a constant goes whole; a field an instance holds and a value computed at the start stay'
);

console.log('android tools build commands: ok');
