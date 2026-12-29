// apps/ergoptia/src/android/tools/make-pictures.cjs

/**
 * ==============================================================================
 * MODULE: Pictures Of The Android Keyboard
 * DESCRIPTION:
 * Draws the keyboard of this source for the website: tests/pictures/Pictures.java
 * types on the real one under Robolectric and photographs it, light and dark, then
 * this tool gives each picture to the site. Run it again when the look changes.
 *
 * FEATURES & RATIONALE:
 * 1. Nothing is drawn by hand: a picture is what the keyboard shows, and its class
 *    first checks what the caption says of it.
 * 2. PNG with a palette: every browser reads it, and a keyboard of flat colors
 *    weighs less in it than in a JPEG, with clean letters.
 * 3. The folder is replaced as a whole, so no picture of a scene that is gone stays.
 *
 * USAGE:  npm run pictures:android
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const sharp = require('sharp');
const repoPaths = require('#paths');
const libraries = require('./libraries.cjs');
const { OUT, run } = require('./build-apk.cjs');
const { CLASSES, WORDS, asJar, classpath, describeApp, sdkFolder } = require('./run-tests.cjs');

const SHOTS = path.join(OUT, 'shots');
/** The classes of the pictures, apart from those of the tests. */
const CLASSES_HERE = path.join(OUT, 'picture-classes');
const SITE = repoPaths.abs('site_img', 'phone');
/** What the name of a picture made for the site starts with. */
const PREFIX = 'site-';
const LOOKS = ['light', 'dark'];
/** The best a palette does: its colors and the search for the smallest file. */
const PNG = { palette: true, colours: 128, effort: 10, compressionLevel: 9 };

/** The pictures Pictures.java left, each scene in both looks. */
function drawn() {
	const names = fs.readdirSync(SHOTS).filter((name) => name.startsWith(PREFIX));
	const scenes = new Set(names.map((name) => name.replace(/-\w+\.png$/, '')));
	const alone = [...scenes].filter((scene) =>
		LOOKS.some((look) => !names.includes(`${scene}-${look}.png`))
	);
	if (scenes.size === 0) throw new Error('Pictures.java drew nothing for the site');
	if (alone.length > 0) throw new Error(`One look is missing: ${alone.join(', ')}`);
	return names;
}

async function main() {
	run('node', [path.join(__dirname, 'build-apk.cjs'), '--test-key']);
	for (const folder of [SHOTS, CLASSES_HERE]) fs.rmSync(folder, { recursive: true, force: true });
	fs.mkdirSync(SHOTS, { recursive: true });
	describeApp(CLASSES_HERE);
	const [api] = libraries.files('api');
	const needed = libraries.files('test').map(asJar);
	run('javac', [
		...['-nowarn', '-encoding', 'UTF-8', '-d', CLASSES_HERE],
		...['-classpath', classpath(needed, api, CLASSES)],
		path.join('tests', 'unit', 'Bench.java'),
		path.join('tests', 'unit', 'BigBench.java'),
		path.join('tests', 'pictures', 'Pictures.java')
	]);
	run('java', [
		...['-Drobolectric.offline=true', `-Drobolectric.dependency.dir=${sdkFolder()}`],
		...[WORDS, '-cp', classpath(CLASSES_HERE, CLASSES, needed, api)],
		...['org.junit.runner.JUnitCore', 'keyboard.Pictures']
	]);
	const names = drawn();
	fs.rmSync(SITE, { recursive: true, force: true });
	fs.mkdirSync(SITE, { recursive: true });
	let bytes = 0;
	for (const name of names) {
		const file = path.join(SITE, name.slice(PREFIX.length));
		const { size } = await sharp(path.join(SHOTS, name)).png(PNG).toFile(file);
		bytes += size;
	}
	console.log(`${names.length} pictures in ${repoPaths.rel('site_img', 'phone')}, ${bytes} bytes`);
}

main().catch((error) => {
	libraries.runTool(() => {
		throw error;
	});
});
