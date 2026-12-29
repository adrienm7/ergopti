// tools/test/test-android-store.cjs

/**
 * ==============================================================================
 * MODULE: Android Store Texts Gate
 * DESCRIPTION:
 * Holds the texts of the store page to the lengths Google Play takes, in every
 * language, the pictures to its sizes and to the website's own, and the published
 * page to the permissions the app really asks for.
 *
 * ROOT CAUSE:
 * Google refuses a text one sign too long only when it is pasted in its form, and
 * a permission added to the app without its reason stops a review.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const sharp = require('sharp');
const repoPaths = require('../lib/repo-paths.cjs');
const { STORE: storeFolder } = require('../lib/features/user-feature-outputs.cjs');

/** https://support.google.com/googleplay/android-developer/answer/9859152 */
const MOST = Object.freeze({
	'title.txt': 30,
	'short_description.txt': 80,
	'full_description.txt': 4000
});
/** The page the generator of the features writes (npm run codegen:user-features). */
const STORE = path.join(repoPaths.REPO_ROOT, storeFolder, 'google-play');

const all = fs.readdirSync(STORE).flatMap((language) =>
	fs
		.readdirSync(path.join(STORE, language), { withFileTypes: true })
		.filter((entry) => entry.isFile())
		.map(({ name: file }) => {
			const text = fs.readFileSync(path.join(STORE, language, file), 'utf8').trim();
			return { language, file, text };
		})
);
const languages = [...new Set(all.map(({ language }) => language))].sort();
assert.deepEqual(languages, ['en-US', 'fr-FR']);
for (const language of languages)
	assert.deepEqual(
		all
			.filter((one) => one.language === language)
			.map(({ file }) => file)
			.sort(),
		Object.keys(MOST).sort()
	);
for (const { language, file, text } of all) {
	assert.ok(text.length > 0, `${language}/${file} is empty`);
	assert.ok(
		text.length <= MOST[file],
		`${language}/${file}: ${text.length} signs, at most ${MOST[file]}`
	);
}

const manifest = fs.readFileSync(repoPaths.abs('ergoptia.android', 'AndroidManifest.xml'), 'utf8');
const page = fs.readFileSync(repoPaths.abs('docs', 'howto', 'publish-on-google-play.md'), 'utf8');
const asked = [
	...manifest.matchAll(/<uses-permission android:name="android\.permission\.(\w+)"/g)
].map(([, name]) => name);
assert.ok(asked.length > 0, 'The manifest names its permissions');
for (const name of asked) assert.ok(page.includes(`\`${name}\``), `the page explains ${name}`);

/** Two to eight pictures of the phone, no side more than twice the other, and a banner without transparency. */
async function checkPictures() {
	const store = require(repoPaths.abs('ergoptia.android', 'tools', 'store-pictures.cjs'));
	assert.deepEqual([...store.LANGUAGES].sort(), languages);
	assert.ok(store.pictures.length >= 2 && store.pictures.length <= 8);
	assert.deepEqual([...new Set(store.pictures.map(({ look }) => look))].sort(), ['dark', 'light']);
	for (const { scene, look, ...said } of store.pictures) {
		assert.ok(fs.existsSync(repoPaths.abs('site_img', 'phone', `${scene}-${look}.png`)), scene);
		for (const language of languages) assert.ok(said[language], `${scene} says it in ${language}`);
	}
	const { width, height } = await sharp(await store.phone(store.pictures[0], 'fr-FR')).metadata();
	assert.deepEqual({ width, height }, store.PHONE);
	assert.ok(height <= 2 * width);
	const banner = await sharp(await store.wide('fr-FR')).metadata();
	assert.deepEqual({ width: banner.width, height: banner.height }, { width: 1024, height: 500 });
	assert.equal(banner.hasAlpha, false);
}

checkPictures().then(() =>
	console.log(
		`Android store: ${languages.length} languages, ${asked.length} permissions, pictures OK`
	)
);
