#!/usr/bin/env node

/**
 * ==============================================================================
 * MODULE: Android Keyboard APK
 * DESCRIPTION:
 * Builds and signs the app with free packages only:
 *   apt-get install aapt apksigner dalvik-exchange libandroid-23-java zipalign
 * and one jar of Maven Central, org.robolectric:android-all (Apache 2.0), which
 * holds the classes of a recent Android; the packaged platform holds the resources.
 *
 * FEATURES & RATIONALE:
 * 1. Names, identifier and version come from the manifests; none is typed here.
 * 2. The signing key never enters the repository: ANDROID_KEYSTORE names its file
 *    and ANDROID_KEYSTORE_PASS its password. One key signs every version, or
 *    Android refuses to update the installed app.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const repoPaths = require('#paths');
const { manifest } = require('#products');

const ANDROID = repoPaths.abs('ergoptia.android');
const OUT = path.join(ANDROID, 'out');
const SOURCES = path.join('src', 'keyboard');
const PLATFORM = process.env.ANDROID_JAR || '/usr/lib/android-sdk/platforms/android-23/android.jar';
const VERSION = JSON.parse(fs.readFileSync(path.join(ANDROID, 'version.json'), 'utf8'));

/** A required variable of the environment. */
function required(name, what) {
	if (!process.env[name]) throw new Error(`${name} is missing: ${what}`);
	return process.env[name];
}

/** The absolute path of a tool found on PATH. */
function tool(name) {
	const found = (process.env.PATH || '')
		.split(path.delimiter)
		.map((folder) => path.join(folder, name))
		.find((file) => fs.existsSync(file));
	if (!found) throw new Error(`${name} is not installed`);
	return found;
}

/** Runs a tool and stops the build when it fails. */
function run(name, args, cwd = ANDROID) {
	const result = spawnSync(tool(name), args, { cwd, stdio: 'inherit' });
	if (result.error) throw result.error;
	if (result.status !== 0) throw new Error(`${name} failed (${result.status ?? result.signal})`);
}

/** The manifest and the strings, with the names and the version of the manifests. */
function resources() {
	const layout = manifest.products.layout.current.display;
	const values = {
		application_id: `${manifest.reverse_dns.current}.clavier`,
		version_code: String(VERSION.code),
		version_name: VERSION.name,
		app_label: `Clavier ${layout}`,
		layout_name: layout
	};
	const text = fs
		.readFileSync(path.join(ANDROID, 'AndroidManifest.xml'), 'utf8')
		.replace(/\{(\w+)\}/g, (all, key) => {
			if (!(key in values)) throw new Error(`AndroidManifest.xml: unknown ${all}`);
			return values[key];
		});
	fs.writeFileSync(path.join(OUT, 'AndroidManifest.xml'), text);
	const folder = path.join(OUT, 'res/values');
	fs.cpSync(path.join(ANDROID, 'res'), path.join(OUT, 'res'), { recursive: true });
	fs.writeFileSync(
		path.join(folder, 'names.xml'),
		`<resources><string name="layout_name">${layout}</string></resources>\n`
	);
}

function main() {
	const key = path.resolve(required('ANDROID_KEYSTORE', 'the file of the signing key'));
	required('ANDROID_KEYSTORE_PASS', 'the password of the signing key');
	const api = path.resolve(required('ANDROID_API_JAR', 'the android-all jar'));
	run('node', [
		'--experimental-strip-types',
		'--no-warnings',
		path.join(__dirname, 'make-assets.mjs')
	]);
	for (const folder of ['classes', 'gen', 'res'])
		fs.rmSync(path.join(OUT, folder), { recursive: true, force: true });
	for (const folder of ['classes', 'gen']) fs.mkdirSync(path.join(OUT, folder));
	resources();
	run('aapt', [
		...['package', '-f', '-m', '-J', 'out/gen', '-M', 'out/AndroidManifest.xml'],
		...['--custom-package', 'keyboard', '-S', 'out/res', '-A', 'out/assets'],
		...['-I', PLATFORM, '-F', 'out/raw.apk', '-0', 'arsc']
	]);
	const sources = fs
		.readdirSync(path.join(ANDROID, SOURCES))
		.map((file) => path.join(SOURCES, file));
	run('javac', [
		...['-nowarn', '-Xlint:-options', '-encoding', 'UTF-8', '--release', '8'],
		...['-classpath', [api, PLATFORM].join(path.delimiter), '-d', 'out/classes'],
		...['out/gen/keyboard/R.java', ...sources]
	]);
	run('dalvik-exchange', [
		...['--dex', '--min-sdk-version=26', '--output=out/classes.dex', 'out/classes']
	]);
	run('aapt', ['add', 'raw.apk', 'classes.dex'], OUT);
	run('zipalign', ['-f', '-p', '4', 'raw.apk', 'aligned.apk'], OUT);
	const apk = path.join(OUT, 'keyboard.apk');
	run('apksigner', [
		...['sign', '--ks', key, '--ks-pass', 'env:ANDROID_KEYSTORE_PASS'],
		...['--out', apk, 'out/aligned.apk']
	]);
	run('apksigner', ['verify', '--min-sdk-version', '26', apk]);
	console.log(`${path.relative(repoPaths.REPO_ROOT, apk)}: ${VERSION.name} (${VERSION.code})`);
}

main();
