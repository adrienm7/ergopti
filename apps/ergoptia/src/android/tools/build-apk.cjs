#!/usr/bin/env node

/**
 * ==============================================================================
 * MODULE: Android Keyboard APK
 * DESCRIPTION:
 * Builds and signs the app with free packages only:
 *   apt-get install aapt apksigner libandroid-23-java zipalign
 * and two jars that libraries.cjs downloads: org.robolectric:android-all (Apache 2.0),
 * which holds the classes and the resources of a recent Android, the packaged platform
 * only completing them; and R8 (BSD), which packs the classes.
 *
 * FEATURES & RATIONALE:
 * 1. Names, identifier and version come from the manifests; none is typed here.
 * 2. The signing key never enters the repository: ANDROID_KEYSTORE names its file
 *    and ANDROID_KEYSTORE_PASS its password. One key signs every version, or
 *    Android refuses to update the installed app.
 * 3. --test-key signs with a key made for this build alone, for the checks: the file
 *    is then named out/test.apk, so that it is never taken for the published one.
 * 4. The app carries the files of every language and the fonts of the emojis (carried-files.cjs);
 *    PHONE_DATA=light builds one that downloads them. Their name, their key and their version are
 *    the same: each installs over the other.
 * 5. R8 leaves out what nothing calls and joins what it can, a quarter of the code. It
 *    renames nothing: that would save 1 % more, and no report of a crash would name the methods.
 *
 * USAGE:  node {ergoptia.android}/tools/build-apk.cjs [--test-key]
 * ==============================================================================
 */

'use strict';

const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('#paths');
const { manifest, name: productName } = require('#products');
const { jarArguments } = require(repoPaths.abs('tools.lib', 'android-app.cjs'));
const { stageOf } = require(repoPaths.abs('tools.lib', 'platform-stages.cjs'));
const carriedFiles = require('./carried-files.cjs');
const libraries = require('./libraries.cjs');
const { sharedClass } = require('./make-data.cjs');
const systemLayouts = require('./make-system-layouts.cjs');
const { ANDROID, OUT, run } = require('./run-tool.cjs');

const SOURCES = path.join('src', 'keyboard');
/** The engines of the packages: the words, the tap-hold keys and the shortcuts, each with its generated part. */
const ENGINES = ['dictionary.package', 'tap_hold.package', 'shortcuts', 'workflows'].flatMap((id) =>
	['src', '_generated']
		.map((folder) => path.join(repoPaths.abs(id), folder, 'android', 'engine'))
		// An engine whose tables are read, not written.
		.filter((folder) => fs.existsSync(folder))
);
/** Where Ubuntu puts its Android platform. */
const UBUNTU_SDK = '/usr/lib/android-sdk';
const PLATFORM =
	process.env.ANDROID_JAR || path.join(UBUNTU_SDK, 'platforms', 'android-23', 'android.jar');
const VERSION = JSON.parse(fs.readFileSync(path.join(ANDROID, 'data', 'release.json'), 'utf8'));

/** The published file of each variant: the names the site and the release ask for. */
const apkOf = (variant) =>
	`${productName('app', 'asset_stem')}-android${carriedFiles.ENDINGS[variant]}.apk`;
const TEST_APK = 'test.apk';
/** Neither aligned nor signed: the light app, then the complete one made from it. */
const RAW_APK = 'raw.apk';
const COMPLETE_APK = 'raw-complete.apk';
/** What R8 must keep because Android starts it, as aapt finds it in the manifest. */
const STARTED = 'started.pro';
/** Where each line of the packed code comes from, which reads a report of a crash. */
const MAPPING = 'mapping.txt';
/** The version as Android shows it, with the release stage of the app until it is stable. */
const { shown: STAGE } = stageOf('android');
const VERSION_NAME = STAGE ? `${VERSION.name}-${STAGE}` : VERSION.name;

const { LOGO } = require(repoPaths.abs('tools.lib', 'app-logo.cjs'));
const ANDROID_XML = 'xmlns:android="http://schemas.android.com/apk/res/android"';
/** An adaptive icon is 108 dp wide and shows at least the 66 dp in the middle; the star fills those, the segments all. */
const ICON = { size: 108, star: 0.118, segments: 0.4 };

/** A required variable of the environment. */
function required(name, what) {
	if (!process.env[name]) throw new Error(`${name} is missing: ${what}`);
	return process.env[name];
}

/**
 * Stops at a lambda or a method reference: javac makes both with a class of Java that Android has not. The suites
 * run them, since they run on Java; a phone would only run what a packer writes again.
 */
function refuseLambdas(classes) {
	const wrong = fs
		.readdirSync(classes, { recursive: true })
		.filter((file) => file.endsWith('.class'))
		.filter((file) =>
			fs.readFileSync(path.join(classes, file)).includes('java/lang/invoke/LambdaMetafactory')
		);
	if (wrong.length > 0)
		throw new Error(
			`no phone runs a lambda, write an anonymous class instead: ${wrong.sort().join(', ')}`
		);
}

/** Compiles sources for the Java that R8 reads. */
function compile(rest) {
	run('javac', ['-nowarn', '-Xlint:-options', '-encoding', 'UTF-8', '--release', '8', ...rest]);
}

/** The manifest and the strings, with the names and the version of the manifests. */
function resources() {
	const values = {
		application_id: `${manifest.reverse_dns.current}.clavier`,
		version_code: String(VERSION.code),
		version_name: VERSION_NAME,
		app_label: manifest.products.app.current.display
	};
	const text = fs
		.readFileSync(path.join(ANDROID, 'AndroidManifest.xml'), 'utf8')
		.replace(/\{(\w+)\}/g, (all, key) => {
			if (!(key in values)) throw new Error(`AndroidManifest.xml: unknown ${all}`);
			return values[key];
		});
	fs.writeFileSync(path.join(OUT, 'AndroidManifest.xml'), text);
	fs.cpSync(path.join(ANDROID, 'res'), path.join(OUT, 'res'), { recursive: true });
	icon();
	for (const [file, text] of systemLayouts.files()) resource(file, text);
}

/** Writes one file of the resources. */
function resource(file, text) {
	fs.mkdirSync(path.dirname(path.join(OUT, 'res', file)), { recursive: true });
	fs.writeFileSync(path.join(OUT, 'res', file), text);
}

/**
 * The launcher icon, made from the logo every system shows: its colors fill the background, its star is the
 * foreground, and the inner star alone serves the themed icons of Android 13. The launcher cuts the outline.
 */
function icon() {
	const svg = fs.readFileSync(LOGO, 'utf8');
	const paths = [...svg.matchAll(/<path([^>]*)\/>/g)].map(([, text]) => ({
		color: /fill(?:="|:\s*)(#[0-9a-f]{3,6})/i
			.exec(text)[1]
			.replace(/^#(.)(.)(.)$/, '#$1$1$2$2$3$3'),
		data: /\sd="([^"]+)"/.exec(text)[1].replace(/\s+/g, ' '),
		moves: /transform="([^"]+)"/.exec(text)?.[1] ?? ''
	}));
	const segments = paths.filter(({ moves }) => !moves);
	const stars = paths.filter(({ moves }) => moves);
	const around = /<g transform="(rotate[^"]+)"/.exec(svg)?.[1];
	if (segments.length !== 5 || stars.length !== 2 || !around)
		throw new Error(`${LOGO}: five segments and two stars were expected`);
	const star = (list) =>
		vector(ICON.star, groups(around, list.map((p) => groups(p.moves, shape(p))).join('')));
	resource('drawable/icon_back.xml', vector(ICON.segments, segments.map(shape).join('')));
	resource('drawable/icon_star.xml', star(stars));
	resource('drawable/icon_plain.xml', star(stars.slice(-1)));
	const layer = (name, drawable) => `<${name} android:drawable="@drawable/${drawable}"/>`;
	resource(
		'mipmap-anydpi-v26/icon.xml',
		`<adaptive-icon ${ANDROID_XML}>${layer('background', 'icon_back')}${layer('foreground', 'icon_star')}${layer('monochrome', 'icon_plain')}</adaptive-icon>\n`
	);
}
const shape = ({ color, data }) =>
	`<path android:fillColor="${color}" android:pathData="${data}"/>`;
/** SVG transforms as nested groups, the first one outermost. */
function groups(transforms, inside) {
	return [...transforms.matchAll(/(\w+)\(([^)]+)\)/g)].reduceRight((text, [, name, values]) => {
		const [x, y = name === 'scale' ? x : 0] = values.trim().split(/[\s,]+/);
		const attributes = {
			rotate: `android:rotation="${x}"`,
			scale: `android:scaleX="${x}" android:scaleY="${y}"`,
			translate: `android:translateX="${x}" android:translateY="${y}"`
		}[name];
		if (!attributes) throw new Error(`${LOGO}: unknown transform ${name}`);
		return `<group ${attributes}>${text}</group>`;
	}, inside);
}
/** A layer of an adaptive icon, drawn around its center. */
function vector(scale, inside) {
	const { size } = ICON;
	return `<vector ${ANDROID_XML} android:width="${size}dp" android:height="${size}dp" android:viewportWidth="${size}" android:viewportHeight="${size}">${groups(`translate(${size / 2} ${size / 2}) scale(${scale})`, inside)}</vector>\n`;
}

/** The key of a build nobody installs, thrown away with it. */
function testKey() {
	const file = path.join(OUT, 'test.jks');
	fs.mkdirSync(OUT, { recursive: true });
	fs.rmSync(file, { force: true });
	process.env.ANDROID_KEYSTORE_PASS = crypto.randomBytes(16).toString('hex');
	run('keytool', [
		...['-genkeypair', '-keystore', file, '-alias', 'test', '-dname', 'CN=test'],
		...['-keyalg', 'RSA', '-validity', '1', '-storepass:env', 'ANDROID_KEYSTORE_PASS']
	]);
	return file;
}

/** The signing key of the published app. */
function releaseKey() {
	required('ANDROID_KEYSTORE_PASS', 'the password of the signing key');
	return path.resolve(required('ANDROID_KEYSTORE', 'the file of the signing key'));
}

/**
 * The complete app: the light one just built, with the files of the languages and the fonts beside its own.
 * @param {string} [trialKey] The public key of a build of the tests, whose files are those of this repository.
 * @returns {Promise<string>} Its file in out/, neither aligned nor signed.
 */
async function withFiles(trialKey) {
	const { root, files } = await carriedFiles.prepare(OUT, trialKey);
	const complete = path.join(OUT, COMPLETE_APK);
	fs.copyFileSync(path.join(OUT, RAW_APK), complete);
	// Already packed: the files are stored as they are and the app copies them; a font is read from where it lies.
	run('zip', ['-q', '-X', '-D', '-0', '-r', complete, 'assets'], root);
	carriedFiles.checkPacked(path.join(OUT, RAW_APK), complete, files);
	return COMPLETE_APK;
}

async function main() {
	const variant = carriedFiles.variant();
	// A list of languages for the light app is a mistake, said before anything is built.
	carriedFiles.languages();
	const [option, ...rest] = process.argv.slice(2);
	if (rest.length > 0 || (option !== undefined && option !== '--test-key'))
		throw new Error('usage: build-apk.cjs [--test-key]');
	const key = option ? testKey() : releaseKey();
	const [api] = libraries.files('api');
	// Those of an earlier build must not come along.
	fs.rmSync(path.join(OUT, carriedFiles.ONLY_COMPLETE), { recursive: true, force: true });
	run('node', [
		'--experimental-strip-types',
		'--no-warnings',
		path.join(__dirname, 'make-assets.mjs')
	]);
	const trialKey = option && carriedFiles.forTests(OUT, path.join(OUT, 'files'));
	for (const folder of ['classes', 'gen', 'res'])
		fs.rmSync(path.join(OUT, folder), { recursive: true, force: true });
	for (const folder of ['classes', 'gen']) fs.mkdirSync(path.join(OUT, folder));
	resources();
	run('aapt', [
		...['package', '-f', '-m', '-J', 'out/gen', '-M', 'out/AndroidManifest.xml'],
		...['--custom-package', 'keyboard', '-S', 'out/res', '-A', 'out/assets'],
		// The recent Android, since the packaged platform does not know the attributes added after it.
		...['-I', api, '-F', 'out/raw.apk', '-0', 'arsc'],
		// The numbers of the resources, which the bundle must keep: the classes hold them.
		...['--output-text-symbols', 'out'],
		// The classes that Android starts by their name.
		...['-G', `out/${STARTED}`]
	]);
	fs.writeFileSync(path.join(OUT, 'gen', 'keyboard', 'Shared.java'), sharedClass(trialKey));
	const sources = [
		path.join(ANDROID, SOURCES),
		path.join(OUT, 'gen', 'keyboard'),
		...ENGINES
	].flatMap((folder) => fs.readdirSync(folder).map((file) => path.join(folder, file)));
	run('javac', [
		...['-nowarn', '-Xlint:-options', '-encoding', 'UTF-8'],
		// The last Java that dalvik-exchange reads.
		...['--release', '8'],
		...['-classpath', [api, PLATFORM].join(path.delimiter), '-d', 'out/classes'],
		...sources
	]);
	refuseLambdas(path.join(OUT, 'classes'));
	run('jar', jarArguments('out/classes'));
	const [r8] = libraries.files('r8');
	run('java', [
		...['-cp', r8, 'com.android.tools.r8.R8', '--release', '--min-api', '26'],
		...['--lib', api, '--lib', PLATFORM],
		...['--pg-conf', path.join(ANDROID, 'data', 'shrink.pro'), '--pg-conf', `out/${STARTED}`],
		...['--pg-map-output', `out/${MAPPING}`, '--output', 'out', 'out/classes.jar']
	]);
	run('aapt', ['add', RAW_APK, 'classes.dex'], OUT);
	const raw = variant === carriedFiles.COMPLETE ? await withFiles(trialKey) : RAW_APK;
	// The published file is packed again, 7 % smaller: a minute that no check needs to wait for.
	run('zipalign', ['-f', ...(option ? [] : ['-z']), '-p', '4', raw, 'aligned.apk'], OUT);
	const apk = path.join(OUT, option ? TEST_APK : apkOf(variant));
	run('apksigner', [
		...['sign', '--ks', key, '--ks-pass', 'env:ANDROID_KEYSTORE_PASS'],
		// Only Android 6 and older read the oldest signature, which lists every file twice: 70 KiB for the layouts.
		...['--min-sdk-version', '26', '--v1-signing-enabled', 'false'],
		...['--out', apk, 'out/aligned.apk']
	]);
	run('apksigner', ['verify', '--min-sdk-version', '26', apk]);
	console.log(
		`${path.relative(repoPaths.REPO_ROOT, apk)}: ${VERSION_NAME} (${VERSION.code}), ${variant}`
	);
}

if (require.main === module) libraries.runTool(main);

module.exports = Object.freeze({
	...{ MAPPING, RAW_APK, UBUNTU_SDK, TEST_APK, VERSION, VERSION_NAME },
	...{ apkOf, releaseKey, testKey, withFiles }
});
