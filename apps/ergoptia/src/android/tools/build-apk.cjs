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
/** The word engine of the dictionary module, that the application compiles with its own sources. */
const ENGINE = path.join(repoPaths.abs('dictionary.package'), 'src', 'android', 'engine');
const PLATFORM = process.env.ANDROID_JAR || '/usr/lib/android-sdk/platforms/android-23/android.jar';
const VERSION = JSON.parse(fs.readFileSync(path.join(ANDROID, 'data', 'release.json'), 'utf8'));

const LOGO = repoPaths.abs('site_img', 'logo', 'logo_simple_square.svg');
const ANDROID_XML = 'xmlns:android="http://schemas.android.com/apk/res/android"';
/** An adaptive icon is 108 dp wide and shows at least the 66 dp in the middle; the star fills those, the segments all. */
const ICON = { size: 108, star: 0.118, segments: 0.4 };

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
	const values = {
		application_id: `${manifest.reverse_dns.current}.clavier`,
		version_code: String(VERSION.code),
		version_name: VERSION.name,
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
	const write = (file, text) => {
		fs.mkdirSync(path.dirname(path.join(OUT, 'res', file)), { recursive: true });
		fs.writeFileSync(path.join(OUT, 'res', file), text);
	};
	const star = (list) =>
		vector(ICON.star, groups(around, list.map((p) => groups(p.moves, shape(p))).join('')));
	write('drawable/icon_back.xml', vector(ICON.segments, segments.map(shape).join('')));
	write('drawable/icon_star.xml', star(stars));
	write('drawable/icon_plain.xml', star(stars.slice(-1)));
	const layer = (name, drawable) => `<${name} android:drawable="@drawable/${drawable}"/>`;
	write(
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
	const sources = [path.join(ANDROID, SOURCES), ENGINE].flatMap((folder) =>
		fs.readdirSync(folder).map((file) => path.join(folder, file))
	);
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
