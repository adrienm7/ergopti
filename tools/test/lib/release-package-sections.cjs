// tools/test/lib/release-package-sections.cjs

/**
 * ==============================================================================
 * MODULE: Sections Of The Optional Packages Of A Release
 * DESCRIPTION:
 * The files a release may lack, by what test-release-body-sections.cjs says of
 * their presence, and what the text of the release tells when they are there: the
 * packages of iOS, the words of the computers and the files of the languages.
 * ==============================================================================
 */

'use strict';

const products = require('../../lib/product/products.cjs');
const { NOTICES, noticeName } = require('../../build/build-computer-words.cjs');
const { LICENSES, licenseName } = require('../../build/build-language-files.cjs');
const { loadPolicy } = require('../../lib/language-file-catalog.cjs');

const ANDROID_APK = `${products.name('app', 'asset_stem')}-android.apk`;
/** The one that downloads its languages, for a phone with little room. */
const LIGHT_APK = ANDROID_APK.replace('.apk', '-light.apk');
const IOS_IPA = `${products.name('app', 'asset_stem')}-ios.ipa`;
const LIGHT_IPA = IOS_IPA.replace('.ipa', '-light.ipa');
/** The signed list of the files of the languages. */
const LIST = loadPolicy().catalog.file;
/** Each optional file whose section is conditional, by the name a test gives to its presence. */
const OPTIONAL_ASSETS = Object.freeze({
	[ANDROID_APK]: 'ANDROID_APK',
	[LIGHT_APK]: 'LIGHT_APK',
	[IOS_IPA]: 'IOS_IPA',
	[LIGHT_IPA]: 'LIGHT_IPA',
	// The license of the words, which the job that makes them attaches with them.
	[noticeName(NOTICES[0])]: 'WORDS',
	// The signed list of what the phones of a prerelease download.
	[LIST]: 'PHONE_FILES'
});
/** The site's page that says how to install it, « downloadIos » among its routes. */
const IOS_PAGE = '/download/ios';

/** The words of the computers name their licenses, whether or not a phone's application is there. */
function checkWords(said, tag, expect) {
	const linked = (text) =>
		NOTICES.filter((name) => text.includes(`/releases/download/${tag}/${noticeName(name)})`));
	expect(linked(said({})).length === 0, 'a release without the words must not link their licenses');
	const text = said({ WORDS: true });
	expect(linked(text).length === NOTICES.length, 'the words come with each of their licenses');
	expect(text.includes('CC BY-SA 4.0'), 'and with the name of the license');
}

/** The files the phones of a prerelease download are named with their licenses, and by no stable release. */
function checkPhoneFiles(said, tag, expect) {
	const linked = (text) =>
		Object.keys(LICENSES).filter((name) =>
			text.includes(`/releases/download/${tag}/${licenseName(name)})`)
		).length;
	expect(linked(said({})) === 0, 'a release without the files of the languages must not name them');
	const text = said({ PHONE_FILES: true });
	expect(linked(text) === Object.keys(LICENSES).length, 'they come with each of their licenses');
	expect(text.includes(`\`${LIST}\``), 'and with the name of their list');
}

/**
 * The packages of iOS come without a signature: both languages say who signs them, and the
 * complete one alone brings the section.
 */
function checkIosSection(downloads, expect) {
	const heading = `#### iOS — ${products.name('app', 'display')}`;
	const sectionOf = (more) =>
		downloads(more)
			.split(/^(?=#### )/m)
			.find((part) => part.startsWith(heading)) ?? '';
	expect(sectionOf({}) === '', 'a release without the iOS package must not link it');
	const complete = sectionOf({ IOS_IPA: true });
	const rows = (text) => text.split('\n').filter((line) => /^\| \[.*\.ipa/.test(line)).length;
	expect(rows(complete) === 2, 'the iOS package comes with its checksum');
	expect(rows(sectionOf({ IOS_IPA: true, LIGHT_IPA: true })) === 4, 'and the light one too');
	for (const said of [
		'It must be signed by the person who installs it.',
		'signs it with their own Apple account',
		'la personne qui l’installe qui doit le signer, avec son propre compte Apple',
		`(https://ergopti.fr${IOS_PAGE})`,
		`(https://ergopti.fr/fr${IOS_PAGE})`
	])
		expect(complete.includes(said), `the iOS section must say « ${said} »`);
}

module.exports = {
	ANDROID_APK,
	LIGHT_APK,
	OPTIONAL_ASSETS,
	checkIosSection,
	checkPhoneFiles,
	checkWords
};
