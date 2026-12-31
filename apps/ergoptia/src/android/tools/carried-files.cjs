// apps/ergoptia/src/android/tools/carried-files.cjs

/**
 * ==============================================================================
 * MODULE: What The App Carries Of The Languages
 * DESCRIPTION:
 * One code makes two applications. The complete one, which everybody gets, carries
 * the files of every language and the fonts of the emojis: it never goes on the
 * Internet for them, and newer ones come with its next version. The light one holds
 * the engine and the usual layouts, and downloads what is chosen.
 *
 * FEATURES & RATIONALE:
 * 1. PHONE_DATA is « complete », as when it is not set, or « light ». PHONE_LANGUAGES
 *    names the languages a complete one carries (« fr,en »); all of them without it.
 * 2. A published application carries the published files, with their signed list.
 * 3. A build for the tests makes its own files from this repository, and signs them
 *    with a key thrown away with it, whose public half it is compiled with: neither a
 *    network nor a secret is needed, and no other application accepts them.
 * 4. PHONE_FILES_RELEASE is the tag of a prerelease, whose application reads the list among
 *    its own files, and PHONE_FILES_FOLDER where those files are before it is out. A build
 *    of the tests given that folder takes them as they are, with the key that signed them:
 *    its suite reads what the phones will download.
 * 5. A carried file loses its « .gz »: aapt would unpack it and drop the ending, and
 *    its digest would no longer be the one of the list.
 * 6. The fonts of the emojis, for Android alone, are those make-emoji-fonts.mjs left in
 *    PHONE_FONTS_FOLDER. They are stored as they are, so that Android reads the one that
 *    draws from where it lies: eight cost no more memory than one. A build of the tests
 *    has three squares in place of each.
 * 7. What make-assets.mjs leaves in out/complete-only goes to the same place among the
 *    assets of the complete application; the light one downloads it, or does without.
 * ==============================================================================
 */

'use strict';

const crypto = require('node:crypto');
const { execFileSync, spawnSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('#paths');
const Catalog = require(repoPaths.abs('tools.lib', 'language-file-catalog.cjs'));
const { contents } = require(repoPaths.abs('tools.lib', 'language-file-contents.cjs'));
const BUILDER = repoPaths.abs('tools.build', 'build-language-files.cjs');
const { carried, next, readFrom } = require(BUILDER);

/** Where the app finds them among its assets, and in out/ those made for a build of the tests. */
const FOLDER = 'language-files';
/** The private half of the key of that build: the suites sign other lists with it. */
const TRIAL_KEY = 'trial-key.pem';
const PACKED = /\.gz$/;
const CARRIED_ENDING = 'packed';
/** More than any file of an app. */
const MOST_UNZIPPED = 1 << 26;
/** The day of the files of the tests, so that the same data give the same files. */
const TRIAL_MOMENT = '2026-01-02T03:04:05Z';

const COMPLETE = 'complete';
const LIGHT = 'light';
const VARIANTS = [COMPLETE, LIGHT];
/** What the name of the published file ends with. */
const ENDINGS = { [COMPLETE]: '', [LIGHT]: '-light' };

/** Where the app finds the fonts of its styles among its assets, and those of a build of the tests. */
const FONTS = 'emoji-fonts';
const SQUARES = repoPaths.abs('ergoptia.android', 'tests', 'data', 'squares.ttf');
const STYLES = repoPaths.abs(
	'packages',
	'features/touch-keyboard/catalog/common/emoji/styles.json'
);
/** Where in out/ make-assets.mjs leaves the assets that only the complete application has. */
const ONLY_COMPLETE = 'complete-only';
/** The most the fonts may weigh together, in bytes: 58.8 MB on 2026-12-31. */
const MOST_FONTS = 60_000_000;

/** The application this build makes: « complete » or « light ». */
function variant(env = process.env) {
	const asked = env.PHONE_DATA || VARIANTS[0];
	if (!VARIANTS.includes(asked)) throw new Error(`PHONE_DATA is ${VARIANTS.join(' or ')}`);
	return asked;
}

/** The languages a complete application carries; none given is all of them. */
function languages(env = process.env) {
	const asked = (env.PHONE_LANGUAGES || '').split(',').filter(Boolean);
	if (asked.length > 0 && variant(env) === LIGHT)
		throw new Error('PHONE_LANGUAGES: a light application carries no language');
	return asked;
}

/** Stops a tool that measures or tests the light app, whose suites give it the files of either, when asked for the other. */
function refuse(env = process.env) {
	if (env.PHONE_DATA && variant(env) !== LIGHT)
		throw new Error('PHONE_DATA: the suites and the budgets run on the light application');
}

/**
 * Makes the files of the languages of this repository, signed with a new key.
 * @param {string} out The folder of the build; the files go to a folder of it, the private key beside.
 * @param {string} data What make-assets.mjs prepared for them.
 * @returns {string} The public key of the application that accepts them.
 */
function makeTrial(out, data) {
	const policy = Catalog.buildPolicy();
	const pair = crypto.generateKeyPairSync('ec', { namedCurve: 'prime256v1' });
	const secret = pair.privateKey.export({ type: 'pkcs8', format: 'pem' });
	const { catalog, files } = next(policy, null, [], contents(policy, data), TRIAL_MOMENT);
	const folder = path.join(out, FOLDER);
	fs.rmSync(folder, { recursive: true, force: true });
	fs.mkdirSync(folder);
	for (const [name, bytes] of files) fs.writeFileSync(path.join(folder, name), bytes);
	fs.writeFileSync(path.join(folder, policy.catalog.file), Catalog.seal(policy, catalog, secret));
	fs.writeFileSync(path.join(out, TRIAL_KEY), secret, { mode: 0o600 });
	return pair.publicKey.export({ type: 'spki', format: 'der' }).toString('base64');
}

/**
 * The files the suites of an application read: those of PHONE_FILES_FOLDER, or some made from this repository.
 * @param {string} out The folder of the build; the files go to a folder of it.
 * @param {string} data What make-assets.mjs prepared for them.
 * @returns {string|undefined} The public key of the application that accepts them, when it is not the published one.
 */
function forTests(out, data, env = process.env) {
	const from = env.PHONE_FILES_FOLDER;
	if (!from) return makeTrial(out, data);
	const { file } = Catalog.buildPolicy(env).catalog;
	const folder = path.join(out, FOLDER);
	fs.rmSync(folder, { recursive: true, force: true });
	fs.mkdirSync(folder, { recursive: true });
	for (const name of fs.readdirSync(from).filter((one) => one === file || Catalog.readName(one)))
		fs.copyFileSync(path.join(from, name), path.join(folder, name));
	return undefined;
}

/** The files of the tests an application carries, chosen as those of a published one. */
const fromTrial = (out, key, chosen) =>
	carried(Catalog.buildPolicy(), key, chosen, readFrom(path.join(out, FOLDER)));

/** The published files. */
function published(out, chosen) {
	const folder = path.join(out, 'published-language-files');
	fs.rmSync(folder, { recursive: true, force: true });
	execFileSync(process.execPath, [BUILDER, 'carry', folder, ...chosen], {
		stdio: ['ignore', 'ignore', 'inherit']
	});
	return new Map(
		fs.readdirSync(folder).map((name) => [name, fs.readFileSync(path.join(folder, name))])
	);
}

/** The name of a file in the app. */
const carriedName = (file) => file.replace(PACKED, `.${CARRIED_ENDING}`);

/**
 * The files of the languages a complete application carries, on both phones.
 * @param {string} out The folder of the build, where makeTrial() put its own.
 * @param {string} [trialKey] The public key it gave, for a build of the tests.
 * @returns {Promise<Map<string, Buffer>>} Each file by its name, the signed list among them.
 */
async function taken(out, trialKey, env = process.env) {
	const chosen = languages({ ...env, PHONE_DATA: COMPLETE });
	return trialKey ? fromTrial(out, trialKey, chosen) : published(out, chosen);
}

/**
 * The font of each style of emojis, by the name of its file.
 * @param {boolean} isTrial Whether the build is one of the tests, which need no more than three squares.
 * @returns {Map<string, Buffer>}
 */
function fonts(isTrial, env = process.env) {
	const { sets } = JSON.parse(fs.readFileSync(STYLES, 'utf8'));
	const from = env.PHONE_FONTS_FOLDER;
	if (!from && !isTrial)
		throw new Error('PHONE_FONTS_FOLDER is missing: make-emoji-fonts.mjs <folder> --carried');
	const made = new Map(
		sets.map(({ file }) => [file, fs.readFileSync(from ? path.join(from, file) : SQUARES)])
	);
	const weight = [...made.values()].reduce((sum, { length }) => sum + length, 0);
	if (weight > MOST_FONTS)
		throw new Error(`the fonts of the emojis weigh ${weight} bytes, more than ${MOST_FONTS}`);
	return made;
}

/**
 * The assets that only the complete application has, by their place among them; none without the folder.
 * @param {string} out The folder of the build.
 * @returns {[string, Buffer][]}
 */
function onlyComplete(out) {
	const folder = path.join(out, ONLY_COMPLETE);
	if (!fs.existsSync(folder)) return [];
	return fs
		.readdirSync(folder, { recursive: true, withFileTypes: true })
		.filter((entry) => entry.isFile())
		.map(({ name, parentPath }) => path.join(parentPath, name))
		.map((file) => [path.relative(folder, file).replaceAll(path.sep, '/'), fs.readFileSync(file)]);
}

/**
 * Prepares what a complete application carries, as its assets.
 * @param {string} out The folder of the build.
 * @param {string} [trialKey] The public key makeTrial() gave, for a build of the tests.
 * @returns {Promise<{root: string, files: Map<string, Buffer>}>} The folder that holds « assets », and each file by its
 *   place in it.
 */
async function prepare(out, trialKey, env = process.env) {
	const root = path.join(out, 'carried');
	fs.rmSync(root, { recursive: true, force: true });
	const languageFiles = await taken(out, trialKey, env);
	const files = new Map([
		...[...languageFiles].map(([name, bytes]) => [`assets/${FOLDER}/${carriedName(name)}`, bytes]),
		...[...fonts(Boolean(trialKey), env)].map(([name, bytes]) => [
			`assets/${FONTS}/${name}`,
			bytes
		]),
		...onlyComplete(out).map(([place, bytes]) => [`assets/${place}`, bytes])
	]);
	for (const [place, bytes] of files) {
		fs.mkdirSync(path.dirname(path.join(root, place)), { recursive: true });
		fs.writeFileSync(path.join(root, place), bytes);
	}
	return { root, files };
}

/** What unzip prints, or stops. */
function unzip(args) {
	const { error, status, stdout, stderr } = spawnSync('unzip', args, { maxBuffer: MOST_UNZIPPED });
	if (error) throw error;
	if (status !== 0) throw new Error(`unzip failed: ${stderr}`);
	return stdout;
}

/** Those of an APK that are stored as they are. */
const stored = (apk) =>
	[...String(unzip(['-v', apk])).matchAll(/^ *\d+ +Stored .* (\S+)$/gm)].map(([, place]) => place);

/** The place of every file of an APK. */
const places = (apk) =>
	String(unzip(['-Z1', apk]))
		.trimEnd()
		.split('\n');

/**
 * Refuses a complete APK that is not the light one with the prepared files, byte for byte: nothing else may slip in, a
 * model above all, which is always a download of its own. Each is stored as it is, or a font would fill the memory.
 * @param {string} light The light APK, before it is signed.
 * @param {string} complete The other one, before it is signed too.
 * @param {Map<string, Buffer>} files What prepare() gave.
 */
function checkPacked(light, complete, files) {
	const expected = [...places(light), ...files.keys()].sort();
	const packed = places(complete).sort();
	if (packed.join('\n') !== expected.join('\n'))
		throw new Error('the complete app is not the light one with the files it carries');
	for (const [place, bytes] of files)
		if (!unzip(['-p', complete, place]).equals(bytes)) throw new Error(`${place} was altered`);
	const asIs = new Set(stored(complete));
	const packedAgain = [...files.keys()].filter((place) => !asIs.has(place));
	if (packedAgain.length > 0) throw new Error(`packed again: ${packedAgain.join(' ')}`);
}

module.exports = Object.freeze({
	...{ COMPLETE, ENDINGS, FOLDER, FONTS, LIGHT, ONLY_COMPLETE, TRIAL_KEY, VARIANTS },
	...{ carriedName, checkPacked, forTests, languages, makeTrial, prepare, refuse, taken, variant }
});
