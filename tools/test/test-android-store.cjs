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
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');

/** https://support.google.com/googleplay/android-developer/answer/9859152 */
const MOST = Object.freeze({
	'title.txt': 30,
	'short_description.txt': 80,
	'full_description.txt': 4000
});
const STORE = repoPaths.abs('ergoptia.android', 'store');

const languages = fs.readdirSync(STORE).sort();
assert.deepEqual(languages, ['en-US', 'fr-FR']);
for (const language of languages) {
	assert.deepEqual(fs.readdirSync(path.join(STORE, language)).sort(), Object.keys(MOST).sort());
	for (const [file, most] of Object.entries(MOST)) {
		const text = fs.readFileSync(path.join(STORE, language, file), 'utf8').trim();
		assert.ok(text.length > 0, `${language}/${file} is empty`);
		assert.ok(text.length <= most, `${language}/${file}: ${text.length} signs, at most ${most}`);
	}
}

const manifest = fs.readFileSync(repoPaths.abs('ergoptia.android', 'AndroidManifest.xml'), 'utf8');
const page = fs.readFileSync(
	path.join(repoPaths.REPO_ROOT, 'docs', 'howto', 'publish-on-google-play.md'),
	'utf8'
);
const asked = [
	...manifest.matchAll(/<uses-permission android:name="android\.permission\.(\w+)"/g)
].map(([, name]) => name);
assert.ok(asked.length > 0, 'The manifest names its permissions');
for (const name of asked) assert.ok(page.includes(`\`${name}\``), `the page explains ${name}`);
console.log(`Android store: ${languages.length} languages, ${asked.length} permissions OK`);
