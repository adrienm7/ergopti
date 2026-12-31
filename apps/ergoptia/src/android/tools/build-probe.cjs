// apps/ergoptia/src/android/tools/build-probe.cjs

/**
 * ==============================================================================
 * MODULE: Android Keyboard Probe
 * DESCRIPTION:
 * Builds tests/device as an app of its own, out/probe.apk: a page with one field,
 * and a probe that Android runs inside the keyboard's process on a phone.
 *
 * FEATURES & RATIONALE:
 * 1. Android only lets a probe into an app signed with the same key, so this signs
 *    out/test.apk again with the key it makes for the probe. Neither is published.
 * 2. out/test.apks are the APKs a store makes from the App Bundle of the same build,
 *    with that key too, so that a phone can prove them.
 * 3. out/test-light.apk is the light app of the same build, with that key too: a phone
 *    installs each of the two over the other.
 *
 * USAGE:  node {ergoptia.android}/tools/build-probe.cjs   (after build-apk.cjs --test-key)
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('#paths');
const { manifest } = require('#products');
const { jarArguments } = require(repoPaths.abs('tools.lib', 'android-app.cjs'));
const { RAW_APK, TEST_APK, testKey } = require('./build-apk.cjs');
const { testApks } = require('./build-bundle.cjs');
const { TEST_APKS } = require('./bundletool.cjs');
const libraries = require('./libraries.cjs');
const { OUT, run } = require('./run-tool.cjs');

const SOURCES = repoPaths.abs('ergoptia.android', 'tests', 'device');
const PROBE_APK = 'probe.apk';
const LIGHT_APK = 'test-light.apk';

function main() {
	const folder = path.join(OUT, 'probe');
	fs.rmSync(folder, { recursive: true, force: true });
	fs.mkdirSync(path.join(folder, 'classes'), { recursive: true });
	const text = fs
		.readFileSync(path.join(SOURCES, 'AndroidManifest.xml'), 'utf8')
		.replaceAll('{application_id}', `${manifest.reverse_dns.current}.clavier`);
	fs.writeFileSync(path.join(folder, 'AndroidManifest.xml'), text);
	const [api] = libraries.files('api');
	run(
		'aapt',
		[
			...['package', '-f', '-M', 'AndroidManifest.xml', '-S', path.join(SOURCES, 'res')],
			...['-I', api, '-F', 'raw.apk']
		],
		folder
	);
	const sources = fs
		.readdirSync(SOURCES)
		.filter((file) => file.endsWith('.java'))
		.map((file) => path.join(SOURCES, file));
	run(
		'javac',
		[
			...['-nowarn', '-Xlint:-options', '-encoding', 'UTF-8', '--release', '8'],
			...['-classpath', api, '-d', 'classes', ...sources]
		],
		folder
	);
	run('jar', jarArguments('classes'), folder);
	const [r8] = libraries.files('r8');
	run(
		'java',
		[
			...['-cp', r8, 'com.android.tools.r8.D8', '--min-api', '26'],
			...['--lib', api, '--output', '.', 'classes.jar']
		],
		folder
	);
	run('aapt', ['add', 'raw.apk', 'classes.dex'], folder);
	run('zipalign', ['-f', '-p', '4', 'raw.apk', path.join(OUT, PROBE_APK)], folder);
	run('zipalign', ['-f', '-p', '4', RAW_APK, LIGHT_APK], OUT);
	const key = testKey();
	for (const apk of [PROBE_APK, TEST_APK, LIGHT_APK])
		run('apksigner', [
			...['sign', '--ks', key, '--ks-pass', 'env:ANDROID_KEYSTORE_PASS'],
			path.join(OUT, apk)
		]);
	testApks(key);
	console.log(`${PROBE_APK}, ${TEST_APK}, ${LIGHT_APK} and ${TEST_APKS}, signed with one key`);
}

if (require.main === module) libraries.runTool(main);

module.exports = Object.freeze({ LIGHT_APK, PROBE_APK });
