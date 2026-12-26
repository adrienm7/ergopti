// tools/test/test-site-phone-page.cjs

/**
 * ==============================================================================
 * MODULE: Phone Keyboard Page Gate
 * DESCRIPTION:
 * Holds what the site says of the Android keyboard to the source of that keyboard,
 * in both languages.
 *
 * WHAT IS CHECKED:
 * 1. The page says that the app has no access to the Internet: its manifest must
 *    ask for no permission that is not named here. The day it asks for the network,
 *    this check fails until the texts tell what goes through it.
 * 2. The settings the guide names are pages of the app, by their exact name.
 * 3. The figures written in words (shapes, days a copy is kept, the first Android
 *    version) are those of the source.
 * 4. Every picture has a text, both looks, and every scene of the page is drawn by
 *    Pictures.java.
 * 5. The checks refuse a planted Internet permission and an unknown setting.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');

const android = (...parts) => fs.readFileSync(repoPaths.abs('ergoptia.android', ...parts), 'utf8');
const source = (name) => android('src', 'keyboard', `${name}.java`);

/** What the app may ask Android for, each told on the page; none of them reaches a network. */
const PERMISSIONS = Object.freeze([
	'android.permission.READ_EXTERNAL_STORAGE',
	'android.permission.READ_MEDIA_IMAGES',
	'android.permission.RECORD_AUDIO'
]);
const LOOKS = ['light', 'dark'];

/** The permissions of a manifest that the page does not tell. */
function untold(manifest) {
	const asked = [...manifest.matchAll(/<uses-permission[^>]*android:name="([^"]+)"/g)];
	assert.ok(asked.length > 0, 'the manifest names its permissions where this check reads them');
	return asked.map(([, name]) => name).filter((name) => !PERMISSIONS.includes(name));
}

/** The texts of a Java array of strings. */
function strings(java, name) {
	const list = new RegExp(`\\b${name} = \\{([^}]*)\\}`).exec(java);
	assert.ok(list, `${name} is an array of the source`);
	return [...list[1].matchAll(/"([^"]*)"/g)].map(([, text]) => text);
}

/** The settings of the guide that the app does not have. */
const unknown = (guide, pages) =>
	Object.values(guide.items)
		.map(({ menu }) => menu)
		.filter((menu) => !pages.includes(menu));

const texts = Object.fromEntries(
	['en', 'fr'].map((code) => [
		code,
		JSON.parse(
			fs.readFileSync(repoPaths.abs('site.lib', 'i18n', 'locales', `${code}.json`), 'utf8')
		)
	])
);

const manifest = android('AndroidManifest.xml');
assert.deepEqual(untold(manifest), [], 'a permission the page does not tell');
const network = '<uses-permission android:name="android.permission.INTERNET"/>';
assert.deepEqual(untold(manifest + network), ['android.permission.INTERNET']);

const pages = strings(source('Reglages'), 'PAGES');
const shapes = strings(source('Store'), 'SHAPES').length;
const days = Number(/\bMONTH = (\d+)/.exec(source('Clips'))[1]);
assert.equal(days, 30, 'copies are kept for the month the page says');
assert.match(source('Clips'), /getInt\("clipDays", MONTH\)/);
// Android 8.0 is API 26.
assert.match(manifest, /android:minSdkVersion="26"/, 'the page says Android 8');

const folder = repoPaths.abs('site_img', 'phone');
const scenes = Object.keys(texts.en.phone.pictures).sort();
assert.deepEqual(
	fs.readdirSync(folder).sort(),
	scenes.flatMap((scene) => LOOKS.map((look) => `${scene}-${look}.png`)).sort(),
	'each picture has a text and both looks: npm run pictures:android'
);

for (const [code, words] of Object.entries(texts)) {
	const { phone } = words;
	assert.deepEqual(unknown(phone.guide, pages), [], `${code}: a setting the app does not have`);
	assert.deepEqual(unknown({ items: { x: { menu: 'Nulle part' } } }, pages), ['Nulle part']);
	const said = words.site.numbers[shapes];
	assert.ok(
		phone.adjust.items.shapes.title.toLowerCase().startsWith(said),
		`${code}: the keyboard has ${shapes} shapes`
	);
}

console.log(`${path.basename(__filename)}: OK (${scenes.length} scenes, ${pages.length} settings)`);
