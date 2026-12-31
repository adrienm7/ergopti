// tools/test/test-site-phone-page.cjs

/**
 * ==============================================================================
 * MODULE: Phone Keyboard Page Gate
 * DESCRIPTION:
 * Holds what the site says of the Android keyboard to the source of that keyboard,
 * in both languages.
 *
 * WHAT IS CHECKED:
 * 1. The privacy text: the manifest asks for no permission that is not named here;
 *    one class alone reaches the network, for the search of GIFs, which is off at
 *    first, sends four words at most and asks the sites the page names. No text
 *    says that the app has no access to the Internet.
 * 2. The settings the guide names are pages of the app, by their exact name.
 * 3. The figures written in words (shapes, days a copy is kept, the first Android
 *    version) are those of the source.
 * 4. Every picture has a text, both looks, and every scene of the page is drawn by
 *    Pictures.java.
 * 5. The features the page shows come from user-features.json, and Android has each.
 * 6. The checks refuse a planted permission, connection, claim and setting.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { readPhoneSources, unsealed } = require('../lib/features/phone-network.cjs');
const repoPaths = require('../lib/repo-paths.cjs');

const android = (...parts) => fs.readFileSync(repoPaths.abs('ergoptia.android', ...parts), 'utf8');
const source = (name) => android('src', 'keyboard', `${name}.java`);

/** What the app may ask Android for, each told on the page. */
const PERMISSIONS = Object.freeze([
	'android.permission.ACCESS_NETWORK_STATE',
	'android.permission.INTERNET',
	'android.permission.READ_CONTACTS',
	'android.permission.READ_EXTERNAL_STORAGE',
	'android.permission.READ_MEDIA_IMAGES',
	'android.permission.READ_MEDIA_VISUAL_USER_SELECTED',
	'android.permission.RECORD_AUDIO',
	'android.permission.VIBRATE'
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
const planted = '<uses-permission android:name="android.permission.CAMERA"/>';
assert.deepEqual(untold(manifest + planted), ['android.permission.CAMERA']);

/** Whether a Java source opens a connection. */
const connects = (java) => /\bopenConnection\b|\bopenStream\b|\bWebView\b|Socket\b/.test(java);
const classes = fs.readdirSync(repoPaths.abs('ergoptia.android', 'src', 'keyboard'));
assert.deepEqual(
	classes.filter((file) => connects(source(path.basename(file, '.java')))),
	['Web.java', 'WebPage.java'],
	'the search of GIFs is the only code that reaches the network, beside the view of the pages'
);
const sources = readPhoneSources();
const locks = (classes) => unsealed(['WebPage'], classes, sources.policy);
assert.deepEqual(locks(sources.android), [], 'the view of the pages gives every file itself');
const opened = source('WebPage').replace('setAllowFileAccess(false)', 'setAllowFileAccess(true)');
assert.equal(locks(new Map(sources.android).set('WebPage', opened)).length, 1, 'a lock that goes');
assert.ok(!connects(source('Mails')), 'a class without a connection is told apart');
const web = source('Web');
assert.match(web, /p\.getBoolean\(ON, Shared\.Defaults\.GIFS\)/, 'the search reads its setting');
assert.match(web, /w\.length - 4\)/, 'four words at most');
assert.match(
	source('Clavier'),
	/secret \|\| !learns \|\| !plain \? "" : Web\.asked/,
	'no private word'
);
const shared = (...parts) =>
	JSON.parse(fs.readFileSync(repoPaths.abs('packages', ...parts), 'utf8'));
// The words already typed wait for a touch; without any, the popular pictures are asked for.
assert.match(source('Gifs'), /if \(first\.isEmpty\(\) \|\| source == null\) ask\(\);\s*else \{/);
assert.match(source('Aims'), /\bLEAST = Shared\.Tuning\.TURNS_LEAST;/);
assert.equal(
	shared('features', 'touch-keyboard', 'catalog', 'common', 'tuning.json').turns.least,
	200,
	'the page says after how many touches the areas move'
);
const sites = [...web.matchAll(/"https:\/\/api\.(\w+)\.com/g)].map(([, site]) => site);
assert.deepEqual([...new Set(sites)].sort(), ['giphy', 'imgflip', 'klipy']);

// No ads, no subscription, no account, no tracking: nobody else's code is in the app, and it reads no name of the phone.
/** What an app that shows ads, sells, signs in or follows would name. */
const TAKES =
	/\bcom\.(?:google|facebook|appsflyer|adjust)\.|\bBillingClient\b|\bAccountManager\b|\bANDROID_ID\b|\bAdvertisingId/;
assert.match('import com.google.android.gms.ads.AdView;', TAKES);
assert.match('Settings.Secure.getString(r, Settings.Secure.ANDROID_ID)', TAKES);
for (const file of classes)
	assert.doesNotMatch(source(path.basename(file, '.java')), TAKES, `${file} keeps the promise`);
/** The sites a source names. */
const sitesIn = (java) => [...java.matchAll(/"https?:\/\/([\w.-]+)/g)].map(([, site]) => site);
assert.deepEqual(
	[...new Set(classes.flatMap((file) => sitesIn(source(path.basename(file, '.java')))))].sort(),
	[
		...['api.giphy.com', 'api.imgflip.com', 'api.klipy.com', 'developers.giphy.com'],
		...['giphy.com', 'imgflip.com', 'klipy.com', 'partner.klipy.com']
	],
	'the app names no other site than those of the GIFs'
);

// The language and the country go with a search too: Web.java writes both in the address.
assert.match(web, /&lang=" \+ l\.getLanguage\(\)/);
assert.match(web, /&locale=" \+ l\.getLanguage\(\) \+ "_" \+ l\.getCountry\(\)/);
const SENT = { en: ['language', 'country'], fr: ['langue', 'pays'] };

/** The features of the page, by section, as the site reads them from the user-features.json files. */
const site = (...parts) =>
	JSON.parse(fs.readFileSync(repoPaths.abs('site', 'content', 'data', ...parts), 'utf8'));
const { phone: shown } = site('catalog', 'shown_features.json');
const told = new Map(
	site('_generated', 'user_features.json').features.map((feature) => [feature.id, feature])
);
for (const id of Object.values(shown).flat())
	assert.equal(told.get(id)?.states.android.state, 'done', `Android has « ${id} »`);
/** The words of the features of a section, in a language. */
const said = (section, code) => shown[section].map((id) => told.get(id).text[code]);

/** A text that promises an app without the Internet, in either language. */
const PROMISE =
	/\b(?:no|without)\b[^.]*\bInternet (?:access|permission)|not ask[^.]*Internet|(?:sans|aucune?|pas)\b[^.]*(?:accès à|permission) ?Internet/i;
assert.match('The app does not ask Android for access to the Internet', PROMISE);
assert.match('Aucune permission Internet', PROMISE);
assert.match('L’application ne demande pas l’accès à Internet', PROMISE);

/** What every phone keyboard shares: the only thing of that id at any depth, or undefined. */
function named(data, id) {
	if (data === null || typeof data !== 'object') return undefined;
	if (data.id === id && !Array.isArray(data.in)) return data;
	return Object.values(data)
		.map((part) => named(part, id))
		.find(Boolean);
}
const settings = shared(
	'features',
	'touch-keyboard',
	'catalog',
	'common',
	'settings',
	'pages.json'
);
const hotstrings = shared('features', 'touch-keyboard', 'catalog', 'common', 'hotstrings.json');
assert.equal(named(settings, 'aims').default, true, 'the areas are learned at first');
for (const id of ['barBelow', 'digitsBelow'])
	assert.equal(named(settings, id).default, false, 'the letters move up once it is asked');
assert.equal(named(settings, 'signsBelow').default, false, 'the two signs are in the bar at first');
for (const id of ['sizesApart', 'lowBattery', 'nameApps', 'glideWords'])
	assert.equal(named(settings, id).default, false, `${id} is off until the user turns it on`);
for (const id of ['sums', 'shiftCase', 'physicalBar', 'speller', 'starSpace'])
	assert.equal(named(settings, id).default, true, `${id} is on at first`);
assert.equal(named(settings, 'gifs').default, false, 'the search is off until it is turned on');
assert.equal(
	settings.stored.find(({ id }) => id === 'nameContacts').default,
	false,
	'no contact is read at first'
);
assert.match(source('Names'), /getBoolean\(CONTACTS, Shared\.Defaults\.NAME_CONTACTS\)/);
assert.deepEqual(
	classes.filter((file) => /\bContactsContract\b/.test(source(path.basename(file, '.java')))),
	['Names.java'],
	'one class alone reads the contacts'
);
const WRITES = /\bOutputStream\b|\bFileWriter\b|\.edit\(\)/;
assert.match(source('Aims'), WRITES, 'a class that writes is seen as one');
for (const name of ['Glide', 'Drawn'])
	assert.doesNotMatch(source(name), WRITES, `${name} keeps nothing of what a finger drew`);
assert.equal(
	named(hotstrings, 'distances_reduction.qu').on,
	true,
	'« qu » before a vowel is on at first'
);

const languages = /String\[\]\[\] ALL = \{([\s\S]*?)\n\t\};/.exec(source('Languages'))[1];
const corrected = [...languages.matchAll(/\{ "\w+", "([^"]+)" \}/g)].map(([, name]) => name);
assert.equal(corrected.length, 7, 'the page says seven languages');

const pages = strings(source('Reglages'), 'PAGES');
assert.match(source('Store'), /SHAPES = Shared\.Shapes\.KEYBOARDS_ID;/);
const shapes = shared('features', 'touch-keyboard', 'catalog', 'common', 'shapes.json').keyboards
	.length;
assert.deepEqual(
	['clipPicturesDays', 'clipPicturesMost', 'clipPictures'].map((id) => named(settings, id).default),
	[7, 50, true],
	'copied pictures are kept for the week and in the number the page says'
);
assert.equal(named(settings, 'clipSensitive').default, 60, 'a copied password stays for one hour');
assert.equal(named(settings, 'clipPrivate').default, true, 'so does what a private window copies');
assert.equal(named(settings, 'typedSecrets').default, 0, 'no typed password is kept at first');
assert.match(source('Clips'), /getInt\("clipDays", Shared\.Defaults\.CLIP_DAYS\)/);
assert.equal(
	named(settings, 'clipDays').default,
	30,
	'copies are kept for the month the page says'
);
// Android 8.0 is API 26.
assert.match(manifest, /android:minSdkVersion="26"/, 'the page says Android 8');

/** The corrections the page shows, each made by a test of the keyboard. */
const EXAMPLES = [
	['il faut ls prendre', 'il faut les prendre'],
	['derierre', 'derrière'],
	['elles on dit', 'elles ont dit'],
	['j’ai manger.', 'j’ai mangé.'],
	['bon jour', 'bonjour']
];
const typed = ['SearchBarTest', 'SentenceTest']
	.map((name) => android('tests', 'unit', `${name}.java`))
	.join('\n');
for (const [before, after] of EXAMPLES)
	assert.ok(typed.includes(before) && typed.includes(after), `no test corrects « ${before} »`);

// The pictures start the keyboard as its tests do, which find its words by this property.
if (android('tests', 'unit', 'Bench.java').includes('getProperty("ergopti.words")'))
	assert.match(
		android('tools', 'make-pictures.cjs'),
		/\[WORDS, '-cp'/,
		'the pictures have no words'
	);

// A new kind of file to download would need its words in the privacy part.
assert.deepEqual(
	classes.filter((file) => /new Downloads\(/.test(source(path.basename(file, '.java')))),
	['EmojiStyle.java', 'Languages.java'],
	'the app downloads the words of the languages and the emojis, nothing else'
);
const emojiStyles = shared(
	'features',
	'touch-keyboard',
	'catalog',
	'common',
	'emoji',
	'styles.json'
);

const folder = repoPaths.abs('site_img', 'phone');
const scenes = Object.keys(texts.en.phone.pictures).sort();
assert.deepEqual(
	fs.readdirSync(folder).sort(),
	scenes.flatMap((scene) => LOOKS.map((look) => `${scene}-${look}.png`)).sort(),
	'each picture has a text and both looks: npm run pictures:android'
);

for (const [code, words] of Object.entries(texts)) {
	const { phone, download } = words;
	assert.doesNotMatch(JSON.stringify(words), /iPhone|iPad/, `${code}: the system is called iOS`);
	const privacy = Object.values(phone.privacy.gifs).join(' ').toLowerCase();
	for (const site of new Set(sites)) assert.ok(privacy.includes(site), `${code}: ${site} is named`);
	for (const sent of SENT[code]) assert.ok(privacy.includes(sent), `${code}: ${sent} is told`);
	const uses = JSON.stringify(words).split('{internet}').length - 1;
	assert.equal(uses, 5, `${code}: what the Internet serves is written once, for five texts`);
	const about = [
		phone,
		Object.keys(shown).map((section) => said(section, code)),
		download.systems.android,
		download.problems.items.warning_android
	];
	assert.doesNotMatch(JSON.stringify(about).replaceAll('","', '. '), PROMISE, code);
	assert.deepEqual(unknown(phone.guide, pages), [], `${code}: a setting the app does not have`);
	assert.deepEqual(unknown({ items: { x: { menu: 'Nulle part' } } }, pages), ['Nulle part']);
	const corrections = JSON.stringify(said('words', code)).toLowerCase();
	for (const example of EXAMPLES.flat())
		assert.ok(corrections.includes(example), `${code}: the page shows « ${example} »`);
	assert.ok(phone.words.lead.includes(words.site.numbers[corrected.length]), code);
	if (code === 'fr')
		for (const name of corrected)
			assert.ok(phone.help.items.corrected.answer.includes(name.toLowerCase()), name);
	assert.ok(
		told
			.get('emoji-style')
			.text[code].summary.includes(words.site.numbers[emojiStyles.sets.length]),
		`${code}: the app has ${emojiStyles.sets.length} styles of emojis`
	);
	const forms = words.site.numbers[shapes];
	assert.ok(
		told.get('keyboard-shapes').text[code].name.toLowerCase().startsWith(forms),
		`${code}: the keyboard has ${shapes} shapes`
	);
}

console.log(`${path.basename(__filename)}: OK (${scenes.length} scenes, ${pages.length} settings)`);
