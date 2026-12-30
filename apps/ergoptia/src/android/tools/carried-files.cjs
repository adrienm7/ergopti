// apps/ergoptia/src/android/tools/carried-files.cjs

/**
 * ==============================================================================
 * MODULE: What The App Carries Of The Languages
 * DESCRIPTION:
 * One code makes two applications. The light one holds the engine and the usual
 * layouts, and downloads the files of the languages chosen. The offline one also
 * carries those files, for a phone without network: it checks and keeps them as if
 * they had come from the network, and still takes newer ones.
 *
 * FEATURES & RATIONALE:
 * 1. PHONE_DATA is « light », as when it is not set, or « offline ». PHONE_LANGUAGES
 *    names the languages an offline one carries (« fr,en »); all of them without it.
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

const OFFLINE = 'offline';
const VARIANTS = ['light', OFFLINE];
/** What the name of the published file ends with. */
const ENDINGS = { light: '', [OFFLINE]: '-offline' };

/** The application this build makes: « light » or « offline ». */
function variant(env = process.env) {
	const asked = env.PHONE_DATA || VARIANTS[0];
	if (!VARIANTS.includes(asked)) throw new Error(`PHONE_DATA is ${VARIANTS.join(' or ')}`);
	return asked;
}

/** The languages an offline application carries; none given is all of them. */
function languages(env = process.env) {
	const asked = (env.PHONE_LANGUAGES || '').split(',').filter(Boolean);
	if (asked.length > 0 && variant(env) === VARIANTS[0])
		throw new Error('PHONE_LANGUAGES: a light application carries no language');
	return asked;
}

/** Stops a tool that measures or tests the light app, against which every budget is counted. */
function refuse(env = process.env) {
	if (variant(env) !== VARIANTS[0])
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
 * The files an offline application carries, on both phones.
 * @param {string} out The folder of the build, where makeTrial() put its own.
 * @param {string} [trialKey] The public key it gave, for a build of the tests.
 * @returns {Promise<Map<string, Buffer>>} Each file by its name, the signed list among them.
 */
async function taken(out, trialKey, env = process.env) {
	const chosen = languages({ ...env, PHONE_DATA: OFFLINE });
	return trialKey ? fromTrial(out, trialKey, chosen) : published(out, chosen);
}

/**
 * Prepares what an offline application carries, as its assets.
 * @param {string} out The folder of the build.
 * @param {string} [trialKey] The public key makeTrial() gave, for a build of the tests.
 * @returns {Promise<{root: string, files: Map<string, Buffer>}>} The folder that holds « assets », and each file by its
 *   place in it.
 */
async function prepare(out, trialKey, env = process.env) {
	const root = path.join(out, 'carried');
	fs.rmSync(root, { recursive: true, force: true });
	fs.mkdirSync(path.join(root, 'assets', FOLDER), { recursive: true });
	const files = new Map(
		[...(await taken(out, trialKey, env))].map(([name, bytes]) => [
			`assets/${FOLDER}/${carriedName(name)}`,
			bytes
		])
	);
	for (const [place, bytes] of files) fs.writeFileSync(path.join(root, place), bytes);
	return { root, files };
}

/** What unzip prints, or stops. */
function unzip(args) {
	const { error, status, stdout, stderr } = spawnSync('unzip', args, { maxBuffer: MOST_UNZIPPED });
	if (error) throw error;
	if (status !== 0) throw new Error(`unzip failed: ${stderr}`);
	return stdout;
}

/** The place of every file of an APK. */
const places = (apk) =>
	String(unzip(['-Z1', apk]))
		.trimEnd()
		.split('\n');

/**
 * Refuses an offline APK that is not the light one with the prepared files, byte for byte: nothing else may slip in, a
 * model above all, which is always a download of its own.
 * @param {string} light The light APK, before it is signed.
 * @param {string} offline The other one, before it is signed too.
 * @param {Map<string, Buffer>} files What prepare() gave.
 */
function checkPacked(light, offline, files) {
	const expected = [...places(light), ...files.keys()].sort();
	const packed = places(offline).sort();
	if (packed.join('\n') !== expected.join('\n'))
		throw new Error('the offline app is not the light one with the files of its languages');
	for (const [place, bytes] of files)
		if (!unzip(['-p', offline, place]).equals(bytes)) throw new Error(`${place} was altered`);
}

module.exports = Object.freeze({
	...{ ENDINGS, FOLDER, OFFLINE, TRIAL_KEY, VARIANTS },
	...{ carriedName, checkPacked, forTests, languages, makeTrial, prepare, refuse, taken, variant }
});
