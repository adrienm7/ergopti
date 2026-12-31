// tools/test/test-mutation-android-tools-bundle.cjs

/**
 * ==============================================================================
 * MODULE: Android App Bundle Commands Test
 * DESCRIPTION:
 * Runs build-bundle.cjs and build-probe.cjs on stand-in tools: the commands of a
 * bundle in order, its signature, the resource numbers it must keep, and what
 * each refusal leaves behind.
 *
 * ROOT CAUSE ENCODED:
 * The classes hold the numbers of the resources, so a bundle that moves one opens
 * the wrong text or none. A signature that does not hold is only told in words:
 * jarsigner ends without an error on a file it calls unsigned.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { jarArguments } = require('../lib/android-app.cjs');
const { APP } = require('./lib/mutation-android-tools-apk.cjs');
const { plantLanguageFiles } = require('./lib/mutation-android-tools-data.cjs');
const { sandbox, toolSource } = require('./lib/mutation-android-tools-sandbox.cjs');
const LOCK = require(toolSource('libraries.json'));

const box = sandbox();
const { at, plant, read } = box;
const OUT = at(APP, 'out');
const FOLDER = path.join(OUT, 'bundle');
const BUNDLE = path.join(OUT, 'app-asset_stem-android.aab');
const UNSIGNED = path.join(FOLDER, 'unsigned.aab');
const LIBRARY_FOLDER = at('libraries');
const KEY = at('keys', 'release.jks');
const STORE_PASS = ['-storepass:env', 'ANDROID_KEYSTORE_PASS'];
const NUMBERS = 'int string title 0x7f010001\nint xml keys 0x7f020000\n';
const MAIN = 'com.android.tools.build.bundletool.BundleToolMain';
const library = (use) =>
	LOCK.libraries
		.filter((entry) => entry.use === use)
		.map((entry) => path.join(LIBRARY_FOLDER, path.posix.basename(entry.path)));
const INJECT = library('test').filter((file) => path.basename(file).startsWith('javax.inject-'));

for (const { path: file } of LOCK.libraries) plant(`libraries/${path.posix.basename(file)}`, '');
plant(
	'tools.lib/platform-stages.cjs',
	`module.exports = { stageOf: () => ({ shown: 'beta' }) };\n`
);
// The APK's own test needs no library; here the real reader finds them all kept.
plant(
	'fake-libraries.cjs',
	`module.exports = require(${JSON.stringify(toolSource('libraries.cjs'))});\n`
);
plant('keys/release.jks', 'a keystore');
plant('keys/empty.jks', '');
plantLanguageFiles(plant);
plant('tools.lib/app-logo.cjs', "module.exports = { LOGO: 'logo.svg' };\n");
plant(
	'tools.lib/android-app.cjs',
	`module.exports = require(${JSON.stringify(require.resolve('../lib/android-app.cjs'))});\n`
);
plant(`${APP}/data/release.json`, '{"name":"1.2.3","code":45}\n');
plant(`${APP}/tests/device/AndroidManifest.xml`, '<probe package="{application_id}"/>\n');
plant(`${APP}/tests/device/Probe.java`, '');
plant(`${APP}/tests/device/note.txt`, '');

/** Every tool logs its call, then leaves what the next step reads. */
const STAND_IN = `#!${process.execPath}
const fs = require('node:fs');
const path = require('node:path');
const name = path.basename(process.argv[1]);
const argv = process.argv.slice(2);
const after = (option) => argv[argv.indexOf(option) + 1];
const valueOf = (option) => argv.find((text) => text.startsWith(option + '='))?.slice(option.length + 1);
const passFile = valueOf('--ks-pass')?.slice('file:'.length);
fs.appendFileSync(process.env.TOOL_LOG, JSON.stringify({
	name, argv, cwd: process.cwd(),
	...(passFile ? { pass: fs.readFileSync(passFile, 'utf8'), mode: (fs.statSync(passFile).mode & 0o777).toString(8) } : {})
}) + '\\n');
if (process.env.FAIL_TOOL && [name, ...argv].join(' ').includes(process.env.FAIL_TOOL)) process.exit(3);
if (name === 'unzip' && argv.includes('aapt2'))
	fs.copyFileSync(process.argv[1], path.join(after('-d'), 'aapt2'));
else if (name === 'unzip')
	fs.writeFileSync(path.join(after('-d'), 'AndroidManifest.xml'), 'packed manifest');
if (name === 'aapt2' && argv[0] === 'link')
	fs.writeFileSync(after('--output-text-symbols'), process.env.LINKED);
if (name === 'zip') fs.writeFileSync(argv[2], fs.readdirSync('.', { recursive: true }).sort().join(' '));
if (name === 'keytool' && argv.includes('-list')) {
	const entry = (alias) => 'Alias name: ' + alias + '\\nEntry type: PrivateKeyEntry\\n';
	process.stdout.write(process.env.ALIASES.split(',').filter(Boolean).map(entry).join('') + (process.env.SAID || ''));
	process.exit(Number(process.env.KEYTOOL_EXIT || 0));
}
if (name === 'keytool' && argv.includes('-certreq')) process.exit(Number(process.env.CERTREQ_EXIT || 0));
if (name === 'keytool') fs.writeFileSync(after('-keystore'), 'a new key');
if (name === 'jarsigner' && argv[0] === '-verify') console.log(process.env.VERIFIED);
else if (name === 'jarsigner') fs.writeFileSync(after('-signedjar'), 'signed');
`;
const TOOLS = ['aapt', 'apksigner', 'jar', 'jarsigner', 'java', 'javac', 'keytool'];
for (const name of [...TOOLS, 'unzip', 'zip', 'zipalign']) plant(`bin/${name}`, STAND_IN, 0o755);

/** Runs a tool of the app after a build of the APK; answers the child and the calls. */
function run(tool, env = {}, args = []) {
	fs.rmSync(OUT, { recursive: true, force: true });
	fs.rmSync(at('calls.log'), { force: true });
	plant(`${APP}/out/R.txt`, env.BUILT ?? `${NUMBERS}int styleable Keys_one 0\n`);
	plant(`${APP}/out/classes.dex`, 'classes');
	plant(`${APP}/out/AndroidManifest.xml`, 'manifest');
	plant(`${APP}/out/bundle/base/stale`, 'of the last build');
	const child = box.node([toolSource(tool), ...args], {
		PATH: at('bin'),
		TOOL_LOG: at('calls.log'),
		ANDROID_LIBRARIES: LIBRARY_FOLDER,
		ANDROID_KEYSTORE: 'keys/release.jks',
		ANDROID_KEYSTORE_PASS: 'secret',
		ANDROID_RELEASE_TAG: 'v1',
		ALIASES: 'release',
		LINKED: NUMBERS,
		VERIFIED: 'jar verified.',
		...env
	});
	const calls = fs.existsSync(at('calls.log'))
		? read('calls.log').trim().split('\n').map(JSON.parse)
		: [];
	return { ...child, calls };
}
const inApp = at(APP);
const bundletool = (...args) => ({
	name: 'java',
	argv: ['-cp', [...library('bundle'), ...INJECT].join(':'), MAIN, ...args],
	cwd: inApp
});
/** What a bundle is packed with; the complete app has a second folder of assets, « -A » and its place. */
const packing = (carried) => [
	{ name: 'unzip', argv: ['-q', ...library('aapt2'), 'aapt2', '-d', FOLDER], cwd: inApp },
	{
		name: 'aapt2',
		argv: ['compile', '--dir', path.join(OUT, 'res'), '-o', 'res.zip'],
		cwd: FOLDER
	},
	{
		name: 'aapt2',
		argv: [
			...['link', '--proto-format', '--auto-add-overlay', '-I', ...library('api')],
			...['-o', 'linked.zip', '--manifest', path.join(OUT, 'AndroidManifest.xml')],
			...['-A', path.join(OUT, 'assets'), ...carried, '--stable-ids', 'ids.txt'],
			...['--output-text-symbols', 'R.txt', 'res.zip']
		],
		cwd: FOLDER
	},
	{
		name: 'unzip',
		argv: ['-q', path.join(FOLDER, 'linked.zip'), '-d', path.join(FOLDER, 'base')],
		cwd: inApp
	},
	{
		name: 'zip',
		argv: ['-q', '-r', path.join(FOLDER, 'base.zip'), '.'],
		cwd: path.join(FOLDER, 'base')
	},
	bundletool(
		'build-bundle',
		`--config=${FOLDER}/config.json`,
		`--modules=${FOLDER}/base.zip`,
		`--metadata-file=com.android.tools.build.obfuscation/proguard.map:${OUT}/mapping.txt`,
		`--output=${UNSIGNED}`
	),
	bundletool('validate', `--bundle=${UNSIGNED}`)
];
/** The key is listed, then signs something, before the bundle is given to it. */
const opening = (key) =>
	[
		['-list', '-rfc'],
		['-certreq', '-alias', 'release', '-keypass:env', 'ANDROID_KEYSTORE_PASS']
	].map(([command, ...more]) => ({
		name: 'keytool',
		argv: ['-J-Duser.language=en', command, '-keystore', key, ...STORE_PASS, ...more],
		cwd: box.root
	}));

// ===================================
// ======= 1/ The signed bundle ======
// ===================================

assert.equal(INJECT.length, 1, 'the library shared with the tests is there once');
const made = run('build-bundle.cjs');
const inside = ['-A', path.join(OUT, 'carried', 'assets')];
// Android reads a font from where it lies, so bundletool leaves it as it is.
assert.deepEqual(JSON.parse(read(`${APP}/out/bundle/config.json`)), {
	compression: { uncompressedGlob: ['assets/language-files/**', 'assets/emoji-fonts/**'] }
});
assert.equal(made.status, 0, made.stderr);
assert.deepEqual(made.calls, [
	...packing(inside),
	...opening(KEY),
	{
		name: 'jarsigner',
		argv: [
			...['-keystore', KEY, ...STORE_PASS, '-digestalg', 'SHA-256'],
			...['-sigalg', 'SHA256withRSA', '-signedjar', BUNDLE, UNSIGNED, 'release']
		],
		cwd: inApp
	},
	{ name: 'jarsigner', argv: ['-verify', BUNDLE], cwd: box.root }
]);
assert.equal(made.stdout, 'app-asset_stem-android.aab: 1.2.3-beta (45)\n');
assert.equal(
	read(`${APP}/out/bundle/ids.txt`),
	'org.example.clavier:string/title = 0x7f010001\norg.example.clavier:xml/keys = 0x7f020000\n',
	'the numbers of the classes are asked for, without the lists of attributes'
);
assert.equal(
	read(`${APP}/out/bundle/base.zip`),
	['dex', 'dex/classes.dex', 'manifest', 'manifest/AndroidManifest.xml'].join(' '),
	'the module holds each file where bundletool wants it, and nothing of the last build'
);
assert.equal(read(`${APP}/out/bundle/base/manifest/AndroidManifest.xml`), 'packed manifest');
const light = run('build-bundle.cjs', { PHONE_DATA: 'light' });
assert.equal(light.status, 0, light.stderr);
assert.deepEqual(light.calls.slice(0, packing([]).length), packing([]));

// ================================
// ======= 2/ The refusals =======
// ================================

const refused = (env, message, args) => {
	const child = run('build-bundle.cjs', env, args);
	assert.equal(child.status, 1, String(message));
	assert.match(child.stderr, message);
	assert.equal(child.stdout, '', 'a refused bundle is not announced');
	return child;
};
assert.deepEqual(refused({}, /usage: build-bundle\.cjs/, ['--test-key']).calls, []);
assert.deepEqual(refused({ ANDROID_KEYSTORE: '' }, /ANDROID_KEYSTORE is missing/).calls, []);
refused({ BUILT: '' }, /R\.txt names no resource: build-apk\.cjs comes first/);
refused(
	{ LINKED: NUMBERS.replace('0x7f020000', '0x7f020001') },
	/the bundle moves resources: xml\/keys,0x7f020000/
);
refused({ LINKED: 'int string title 0x7f010001\n' }, /the bundle moves resources: xml\/keys/);
assert.ok(
	!refused({ FAIL_TOOL: 'validate' }, /java failed \(3\)/).calls.some(
		({ name }) => name === 'jarsigner'
	),
	'a bundle that is not valid is never signed'
);
refused({ ALIASES: '' }, /must hold one key and nothing else, not 0 entries with 0 keys/);
refused({ ALIASES: 'one,two' }, /must hold one key and nothing else, not 2 entries with 2 keys/);
refused(
	{ SAID: 'Alias name: root\n' },
	/must hold one key and nothing else, not 2 entries with 1 keys/
);
for (const file of ['empty', 'gone'])
	refused({ ANDROID_KEYSTORE: `keys/${file}.jks` }, /there is no keystore, or an empty one/);
refused({ KEYTOOL_EXIT: '1' }, /the Android signing key: no keystore in this file/);
refused(
	{ KEYTOOL_EXIT: '1', SAID: 'keystore password was incorrect' },
	/ANDROID_KEYSTORE_PASS does not open it/
);
refused({ CERTREQ_EXIT: '1' }, /the key has another password than its keystore/);
refused({ VERIFIED: 'jar is unsigned.' }, /android\.aab: jar is unsigned\./);

// ==========================================
// ======= 3/ The build of the checks =======
// ==========================================

const probe = run('build-probe.cjs');
assert.equal(probe.status, 0, probe.stderr);
assert.equal(
	probe.stdout,
	'probe.apk, test.apk, test-light.apk and test.apks, signed with one key\n'
);
const testKey = path.join(OUT, 'test.jks');
const DEVICE = at(APP, 'tests', 'device');
assert.deepEqual(
	probe.calls.slice(0, 6).map(({ name, argv }) => [name, ...argv].join(' ')),
	[
		`aapt package -f -M AndroidManifest.xml -S ${DEVICE}/res -I ${library('api')} -F raw.apk`,
		`javac -nowarn -Xlint:-options -encoding UTF-8 --release 8 -classpath ${library('api')} -d classes ${DEVICE}/Probe.java`,
		['jar', ...jarArguments('classes')].join(' '),
		`java -cp ${library('r8')} com.android.tools.r8.D8 --min-api 26 --lib ${library('api')} --output . classes.jar`,
		'aapt add raw.apk classes.dex',
		`zipalign -f -p 4 raw.apk ${OUT}/probe.apk`
	]
);
assert.ok(probe.calls.slice(0, 6).every(({ cwd }) => cwd === path.join(OUT, 'probe')));
assert.deepEqual(
	[probe.calls[6].argv.join(' '), probe.calls[6].cwd],
	['-f -p 4 raw.apk test-light.apk', OUT]
);
assert.equal(
	read(`${APP}/out/probe/AndroidManifest.xml`),
	'<probe package="org.example.clavier"/>\n'
);
assert.deepEqual(
	probe.calls.filter(({ name }) => name === 'apksigner').map(({ argv }) => argv),
	['probe.apk', 'test.apk', 'test-light.apk'].map((apk) => [
		...['sign', '--ks', testKey, '--ks-pass', 'env:ANDROID_KEYSTORE_PASS'],
		path.join(OUT, apk)
	])
);
const { pass, mode, ...stores } = probe.calls.at(-1);
assert.deepEqual(stores, {
	...bundletool(
		...['build-apks', `--bundle=${UNSIGNED}`, `--output=${path.join(OUT, 'test.apks')}`],
		...['--overwrite', `--aapt2=${path.join(FOLDER, 'aapt2')}`, `--ks=${testKey}`],
		...[`--ks-pass=file:${path.join(FOLDER, 'pass.txt')}`, '--ks-key-alias=release']
	)
});
assert.match(pass, /^[0-9a-f]{32}$/, 'the key of the checks has a password of its own');
assert.equal(mode, '600', 'nobody else reads the password');
assert.ok(!fs.existsSync(path.join(FOLDER, 'pass.txt')), 'the password does not stay');
const stopped = run('build-probe.cjs', { FAIL_TOOL: 'build-apks' });
assert.equal(stopped.status, 1);
assert.match(stopped.stderr, /java failed \(3\)/);
assert.ok(!fs.existsSync(path.join(FOLDER, 'pass.txt')), 'nor after a failure');

console.log('test-mutation-android-tools-bundle: PASS');
