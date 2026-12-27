// tools/test/test-android-store.cjs

/**
 * ==============================================================================
 * MODULE: Android Store Texts Gate
 * DESCRIPTION:
 * Holds the texts of the store page to the lengths Google Play takes, in every
 * language, and the published page to the permissions the app really asks for.
 *
 * ROOT CAUSE:
 * Google refuses a text one sign too long only when it is pasted in its form, and
 * a permission added to the app without its reason stops a review.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const repoPaths = require('../lib/repo-paths.cjs');

/** https://support.google.com/googleplay/android-developer/answer/9859152 */
const MOST = Object.freeze({
	'title.txt': 30,
	'short_description.txt': 80,
	'full_description.txt': 4000
});
const { texts } = require(repoPaths.abs('ergoptia.android', 'tools', 'store-texts.cjs'));

const all = texts();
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
console.log(`Android store: ${languages.length} languages, ${asked.length} permissions OK`);
