// apps/ergoptia/src/android/tools/install-over.cjs

/**
 * ==============================================================================
 * MODULE: Each Application Over The Other
 * DESCRIPTION:
 * On a running Android, installs the complete application over the light one, then
 * the light one over it, and reads what the phone kept each time.
 * What it must have kept is said by android-installs.cjs.
 *
 * USAGE:  node {ergoptia.android}/tools/install-over.cjs   (after build-probe.cjs)
 * ==============================================================================
 */

'use strict';

const repoPaths = require('#paths');
const Phone = require('./phone.cjs');
const libraries = require('./libraries.cjs');
const { DATA, beOwner, held, put, startOnce, uninstall } = require('./restore-backup.cjs');
const { CHOSEN, WELL, faultsOf } = require(repoPaths.abs('tools.lib', 'android-installs.cjs'));
const { APP, shell } = Phone;

const SETTINGS = 'shared_prefs/clavier.xml';
const LEARNED = 'files/mots-appris.json';
/** A font a light application downloaded: the complete one takes away any of this name. */
const FONT = 'files/emojis-noto-0123456789abcdef.ttf';
const LANGUAGES = 'files/language-files';
/** The two applications build-probe.cjs signs with one key. */
const COMPLETE = 'test.apk';
const LIGHT = 'test-light.apk';

/** The names of the files of a folder of the application; none without it. */
const listed = (folder) =>
	shell(`ls ${DATA}/${folder} 2>/dev/null || true`) // system-api: the shell of Android
		.split(/\s+/)
		.filter(Boolean);
const hasWords = () => listed(LANGUAGES).some((name) => name.startsWith('words.fr.'));

/** What the phone holds of the user, as android-installs.cjs asks it. */
const left = () => ({
	hasSettings: held(SETTINGS).includes('dark'),
	hasLearned: held(LEARNED).includes('Zorblax'),
	hasFont: listed('files').some((name) => name.startsWith('emojis-')),
	hasWords: hasWords()
});

function main() {
	const logged = Phone.listen();
	beOwner();
	uninstall();
	Phone.install(LIGHT);
	startOnce();
	shell('am', 'force-stop', APP);
	put(SETTINGS, CHOSEN);
	put(LEARNED, JSON.stringify({ words: { Zorblax: [4, 20000] }, pairs: {} }));
	put(FONT, 'a font');

	Phone.install(COMPLETE);
	startOnce();
	Phone.until('Carried words', hasWords);
	const problems = faultsOf('complete', left());

	Phone.install(LIGHT);
	startOnce();
	problems.push(...faultsOf('light', left()));
	problems.push(...Phone.crashes(logged()));
	if (problems.length > 0) throw new Error(problems.join('\n'));
	console.log(WELL);
}

if (require.main === module) libraries.runTool(main);
