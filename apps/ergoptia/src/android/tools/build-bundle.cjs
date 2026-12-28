// apps/ergoptia/src/android/tools/build-bundle.cjs

/**
 * ==============================================================================
 * MODULE: Android App Bundle
 * DESCRIPTION:
 * Packs what build-apk.cjs just built as an App Bundle (.aab), the only form in
 * which Google Play takes a new application: Play makes the APK of each phone from it.
 *
 * FEATURES & RATIONALE:
 * 1. The classes are those of the APK. They hold the numbers of the resources, so
 *    aapt2 gets the numbers aapt gave, and the build fails when one differs.
 * 2. bundletool and aapt2, Google's own tools, are locked by their SHA-256 (libraries.json).
 * 3. The signature is the one of the APK, from the same two variables.
 *
 * USAGE:  node {ergoptia.android}/tools/build-bundle.cjs   (after build-apk.cjs)
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { manifest, name: productName } = require('#products');
const { OUT, VERSION, VERSION_NAME, releaseKey, run } = require('./build-apk.cjs');
const libraries = require('./libraries.cjs');

const BUNDLE = `${productName('app', 'asset_stem')}-android.aab`;
const FOLDER = path.join(OUT, 'bundle');
/** Not signed, and never the published name. */
const UNSIGNED = path.join(FOLDER, 'unsigned.aab');
/** The aapt2 of Google, taken out of its library. */
const AAPT2 = path.join(FOLDER, 'aapt2');
/** The APKs a store would make of the test build. */
const TEST_APKS = 'test.apks';

/** Runs bundletool. */
function bundletool(args) {
	run('java', [
		...['-cp', libraries.files('bundle').concat(shared()).join(path.delimiter)],
		...['com.android.tools.build.bundletool.BundleToolMain', ...args]
	]);
}

/** The library bundletool needs that the tests have locked already. */
function shared() {
	const files = libraries
		.files('test')
		.filter((file) => /^javax\.inject-/.test(path.basename(file)));
	if (files.length !== 1) throw new Error('libraries.json: javax.inject was expected once');
	return files;
}

/**
 * The numbers of the resources by their names.
 * @param {string} symbols What aapt or aapt2 writes: « int color page 0x7f020001 » on each line.
 * @returns {Map<string, string>} From « color/page » to its number.
 */
function numbers(symbols) {
	return new Map(
		[...symbols.matchAll(/^int (\w+) (\S+) (0x[0-9a-f]{8})$/gm)]
			.filter(([, type]) => type !== 'styleable')
			.map(([, type, name, number]) => [`${type}/${name}`, number])
	);
}

/** The resources as aapt2 packs them for a bundle, with the numbers the classes hold. */
function resources() {
	const app = `${manifest.reverse_dns.current}.clavier`;
	const kept = numbers(fs.readFileSync(path.join(OUT, 'R.txt'), 'utf8'));
	if (kept.size === 0) throw new Error('R.txt names no resource: build-apk.cjs comes first');
	fs.writeFileSync(
		path.join(FOLDER, 'ids.txt'),
		[...kept].map(([name, number]) => `${app}:${name} = ${number}\n`).join('')
	);
	const [api] = libraries.files('api');
	run('unzip', ['-q', ...libraries.files('aapt2'), 'aapt2', '-d', FOLDER]);
	fs.chmodSync(AAPT2, 0o755);
	run(AAPT2, ['compile', '--dir', path.join(OUT, 'res'), '-o', 'res.zip'], FOLDER);
	run(
		AAPT2,
		[
			...['link', '--proto-format', '--auto-add-overlay', '-I', api, '-o', 'linked.zip'],
			...['--manifest', path.join(OUT, 'AndroidManifest.xml'), '-A', path.join(OUT, 'assets')],
			...['--stable-ids', 'ids.txt', '--output-text-symbols', 'R.txt', 'res.zip']
		],
		FOLDER
	);
	const linked = numbers(fs.readFileSync(path.join(FOLDER, 'R.txt'), 'utf8'));
	const moved = [...kept].filter(([name, number]) => linked.get(name) !== number);
	if (moved.length > 0) throw new Error(`the bundle moves resources: ${moved.join(' ')}`);
}

/** The one module of the bundle, in the folders bundletool wants. */
function baseModule() {
	const base = path.join(FOLDER, 'base');
	fs.mkdirSync(base);
	run('unzip', ['-q', path.join(FOLDER, 'linked.zip'), '-d', base]);
	for (const [from, to] of [
		[path.join(base, 'AndroidManifest.xml'), path.join(base, 'manifest', 'AndroidManifest.xml')],
		[path.join(OUT, 'classes.dex'), path.join(base, 'dex', 'classes.dex')]
	]) {
		fs.mkdirSync(path.dirname(to));
		fs.copyFileSync(from, to);
	}
	fs.rmSync(path.join(base, 'AndroidManifest.xml'));
	run('zip', ['-q', '-r', path.join(FOLDER, 'base.zip'), '.'], base);
}

/** Packs the last build, without a signature. */
function pack() {
	fs.rmSync(FOLDER, { recursive: true, force: true });
	fs.mkdirSync(FOLDER, { recursive: true });
	resources();
	baseModule();
	bundletool([
		'build-bundle',
		`--modules=${path.join(FOLDER, 'base.zip')}`,
		`--output=${UNSIGNED}`
	]);
	bundletool(['validate', `--bundle=${UNSIGNED}`]);
}

/** The name of the one key of a keystore. */
function aliasOf(key) {
	const { status, stdout } = spawnSync(
		'keytool',
		['-list', '-rfc', '-keystore', key, '-storepass:env', 'ANDROID_KEYSTORE_PASS'],
		{ encoding: 'utf8', env: { ...process.env, LC_ALL: 'C' } }
	);
	const names = [...String(stdout).matchAll(/^Alias name: (.+)$/gm)].map(([, name]) => name);
	if (status !== 0 || names.length !== 1)
		throw new Error(`the keystore must open and hold one key; it shows ${names.length}`);
	return names[0];
}

/** Signs the bundle and refuses one whose signature does not hold. */
function sign(key, to) {
	run('jarsigner', [
		...['-keystore', key, '-storepass:env', 'ANDROID_KEYSTORE_PASS'],
		...['-digestalg', 'SHA-256', '-sigalg', 'SHA256withRSA', '-signedjar', to],
		...[UNSIGNED, aliasOf(key)]
	]);
	const { stdout } = spawnSync('jarsigner', ['-verify', to], { encoding: 'utf8' });
	if (!/^jar verified\.$/m.test(stdout)) throw new Error(`${to}: ${stdout.trim()}`);
}

/** The APKs of every phone, made from the bundle and signed as a store does, for the tests. */
function testApks(key) {
	pack();
	const pass = path.join(FOLDER, 'pass.txt');
	fs.writeFileSync(pass, process.env.ANDROID_KEYSTORE_PASS, { mode: 0o600 });
	try {
		bundletool([
			...['build-apks', `--bundle=${UNSIGNED}`, `--output=${path.join(OUT, TEST_APKS)}`],
			...['--overwrite', `--aapt2=${AAPT2}`, `--ks=${key}`, `--ks-pass=file:${pass}`],
			`--ks-key-alias=${aliasOf(key)}`
		]);
	} finally {
		fs.rmSync(pass);
	}
}

function main() {
	if (process.argv.length > 2) throw new Error('usage: build-bundle.cjs');
	const key = releaseKey();
	pack();
	sign(key, path.join(OUT, BUNDLE));
	console.log(`${BUNDLE}: ${VERSION_NAME} (${VERSION.code})`);
}

if (require.main === module) libraries.runTool(main);

module.exports = Object.freeze({ BUNDLE, TEST_APKS, bundletool, numbers, testApks });
