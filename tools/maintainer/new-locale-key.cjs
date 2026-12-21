// tools/maintainer/new-locale-key.cjs

/**
 * ==============================================================================
 * MODULE: Locale Key Scaffold
 * DESCRIPTION:
 * `npm run new:locale-key -- <key> --en "<English>" --fr "<French>"` adds a
 * key to the 21 catalogues of packages/services/i18n/locales/: its English
 * text in en.json, its French text in fr.json, the English text as the
 * pending value of the other locales, which the identical-to-English
 * allowlist lists one by one under « pending-translation » until
 * `npm run i18n:missing` shows them translated.
 *
 * FEATURES & RATIONALE:
 * 1. The key lands after its closest en.json sibling in every file
 *    (scaffold-lib.cjs), so the catalogues keep one grouped order.
 * 2. Fail fast: an existing key, a malformed key, a missing or untranslated
 *    French text is refused before any file is written.
 * 3. The key must then be read by code in the same change: the translation
 *    audit refuses a key nothing names.
 * ==============================================================================
 */

'use strict';

const repoPaths = require('../lib/repo-paths.cjs');
const lib = require('./scaffold-lib.cjs');

/**
 * Plans the new key.
 * @param {Record<string, string>} texts The texts of lib.localeInputs().
 * @param {{key: string, en: string, fr: string}} entry The key and its texts.
 * @returns {Record<string, string>} The changed files.
 */
function plan(texts, entry) {
	return lib.planLocaleKeys(texts, [entry]);
}

async function main() {
	const { options, words } = lib.parseArgs(process.argv.slice(2));
	if (words.length !== 1)
		throw new Error('usage: npm run new:locale-key -- <key> --en "<English>" --fr "<French>"');
	const root = repoPaths.REPO_ROOT;
	const files = plan(lib.readTexts(root, lib.localeInputs(root)), {
		key: words[0],
		en: options.en,
		fr: options.fr
	});
	await lib.writeFiles(root, files);
	console.log(
		`added ${words[0]} to ${Object.keys(files).length - 1} locales; the other translations are pending (npm run i18n:missing).`
	);
	console.log('Read the key from code in the same change, then run npm run gen.');
}

if (require.main === module) lib.run('new:locale-key', main);

module.exports = { plan };
