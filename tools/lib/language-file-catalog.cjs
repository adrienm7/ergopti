// tools/lib/language-file-catalog.cjs

/**
 * ==============================================================================
 * MODULE: The Catalog Of The Language Files
 * DESCRIPTION:
 * Writes, signs and reads the one list of the files the phone keyboards download:
 * words, hotstrings, names of emojis, layouts. The generator publishes with it,
 * and it is the reference both keyboards are held to, through the shared cases
 * (language_files.cases.json). How it all fits together is in language-files.md,
 * with the touch keyboard.
 *
 * FEATURES & RATIONALE:
 * 1. The catalog is one file: its signature on a first line, then its JSON. Two
 *    files could be read from two publications, and would not match.
 * 2. The signature is checked before the JSON is read: what nobody signed is
 *    never parsed.
 * 3. The header of the signed record is its own, so the signature of an update can
 *    never pass for that of a catalog, nor the reverse, though the key is one.
 * 4. A kind or a format this version does not know is stepped over, never refused:
 *    a new kind of file must not stop the words of an application already installed.
 * 5. A prerelease has a list of its own, among its own files. Its signature covers the
 *    tag, so the list is worth nothing to a stable application, nor to another
 *    prerelease. A phone that goes from one to the other checks the list it holds again
 *    when it starts, so it forgets it: the number of one never blocks the words of the other.
 * ==============================================================================
 */

'use strict';

const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const zlib = require('node:zlib');
const repoPaths = require('./repo-paths.cjs');
const Signature = require('../build/update-asset-signature.cjs');

/** The language of a file that serves them all. */
const ALL = 'all';
/** The largest sequence every language of the applications counts to. */
const MOST_SEQUENCE = 2 ** 31 - 1;

const POLICY = repoPaths.abs(
	'packages',
	'features',
	'touch-keyboard',
	'catalog',
	'common',
	'language_files.json'
);

/** What both keyboards and the generator share. */
const loadPolicy = () => JSON.parse(fs.readFileSync(POLICY, 'utf8'));

/** The tag of a prerelease, without the number it ends with, then that number. */
const PRERELEASE = /^(v\d+\.\d+\.\d+-dev\.(?:\d+\.fast\.)?)([1-9]\d{0,8})$/;
/** That of a stable release. */
const STABLE = /^v\d+\.\d+\.\d+$/;

/**
 * What an application of this release holds to: the published list for a stable one, the
 * list among its own files for a prerelease.
 * @param {object} policy language_files.json.
 * @param {string} [tag] The release; none for a build made outside of one, which reads the published list.
 * @returns {object} The same policy, with where that list is and what signs it.
 */
function policyFor(policy, tag) {
	if (!tag || STABLE.test(tag)) return policy;
	const found = PRERELEASE.exec(tag);
	if (!found) throw new Error(`« ${tag} » is the tag of no release`);
	const { catalog } = policy;
	return {
		...policy,
		catalog: {
			...catalog,
			record_header: `${catalog.record_header}/${tag}`,
			address: repoPaths.manifest.release_download
				.replace('{tag}', tag)
				.replace('{asset}', catalog.file)
		},
		// Its number is that of its list, so the name of its release is made as every other.
		release: found[1]
	};
}

/** The number the list of a prerelease has, or 0 for the published one, whose number grows. */
const sequenceOf = (tag) => Number(PRERELEASE.exec(tag ?? '')?.[2] ?? 0);

/** What the build that runs holds to: PHONE_FILES_RELEASE is the tag it is for. */
const buildPolicy = (env = process.env) => policyFor(loadPolicy(), env.PHONE_FILES_RELEASE);

/** How many digits of its digest the name of a file keeps. */
const { name_digits: NAME_DIGITS, first_line_most: FIRST_LINE_MOST, shapes } = loadPolicy();
const whole = (shape) => new RegExp(`^${shape}$`);
const LANGUAGE = whole(shapes.language);
const DIGEST = whole(shapes.digest);
const MOMENT = whole(shapes.moment);
const DAY = whole(shapes.day);
const NUMBER = whole(shapes.number);
const NAME = whole(shapes.name);

/** The address every phone asks, whole. */
function addressOf({ catalog }) {
	const { github } = JSON.parse(
		fs.readFileSync(repoPaths.abs('updater.package', 'catalog', 'common', 'defaults.json'), 'utf8')
	);
	return Object.entries({ ...github, ...catalog }).reduce(
		(address, [name, value]) => address.replace(`{${name}}`, value),
		catalog.address
	);
}

/** @param {Buffer} bytes @returns {string} Their SHA-256. */
const digestOf = (bytes) => crypto.createHash('sha256').update(bytes).digest('hex');

/** What a file is for: « words.fr », « layouts.all ». */
const slotOf = ({ kind, language }) => `${kind}.${language}`;

/** The name of a file, on a release and on a phone: its content decides it, so no name ever has two contents. */
const nameOf = ({ kind, language, format, sha256 }) =>
	`${kind}.${language}.${format}.${sha256.slice(0, NAME_DIGITS)}.gz`;

/** What the name of a file on a phone says, or null for a file that is not one of these. */
function readName(name) {
	const found = NAME.exec(name);
	return found && { kind: found[1], language: found[2], format: Number(found[3]) };
}

/** The content of a file: the length of each part on a first line, then the parts. */
function join(parts) {
	const all = parts.map((part) => Buffer.from(part));
	const line = all.map((part) => part.length).join(' ');
	if (line.length > FIRST_LINE_MOST)
		throw new Error(`language file: a first line of ${line.length}`);
	return Buffer.concat([Buffer.from(`${line}\n`), ...all]);
}

/** The parts that join() wrote; a content that is not exactly its parts is refused. */
function split(content) {
	const line = content.indexOf('\n');
	const head = content.subarray(0, Math.max(line, 0)).toString('latin1');
	if (!/^\d+( \d+)*$/.test(head)) throw new Error('language file: its first line is not lengths');
	let from = line + 1;
	const parts = head.split(' ').map((length) => {
		const part = content.subarray(from, from + Number(length));
		from += Number(length);
		return part;
	});
	if (from !== content.length) throw new Error('language file: its parts are not its length');
	return parts;
}

const pack = (content) => zlib.gzipSync(content, { level: zlib.constants.Z_BEST_COMPRESSION });

/** What pack() packed; a content larger than its kind allows is refused before it fills the memory. */
const unpack = (packed, most) => zlib.gunzipSync(packed, { maxOutputLength: most });

/** The record the signature covers: the header, the name, the size and the digest of the JSON. */
const recordOf = (policy, json) =>
	Signature.canonicalRecord(
		policy.catalog.record_header,
		policy.catalog.file,
		json.length,
		digestOf(json)
	);

/** The file to publish, signed with this private key. */
function seal(policy, catalog, privateKeyPem) {
	const json = Buffer.from(`${JSON.stringify(catalog)}\n`);
	const signature = Signature.signRecord(privateKeyPem, recordOf(policy, json));
	return Buffer.concat([Buffer.from(`${signature}\n`), json]);
}

const isCount = (value, most) => Number.isSafeInteger(value) && value >= 1 && value <= most;

/** Whether this version reads a file: it knows its kind, and wrote or still reads its format. */
const isKnown = (policy, { kind, format }) =>
	Object.hasOwn(policy.kinds, kind) && format === policy.kinds[kind].format;

const isText = (value, shape) => typeof value === 'string' && shape.test(value);

/** Whether the language is one, for a kind made for each, or « all » for a kind that serves them all. */
const fits = ({ by_language: each }, language) =>
	each ? language !== ALL && LANGUAGE.test(language) : language === ALL;

/** Whether the release is one of files, under its number: nothing else becomes an address. */
const isRelease = (policy, release) =>
	typeof release === 'string' &&
	release.startsWith(policy.release) &&
	NUMBER.test(release.slice(policy.release.length));

/** Whether an entry is sound: what is known is checked whole, what is not only enough to be named. */
function isSound(policy, entry) {
	const isNamed =
		isText(entry?.kind, /./) && isText(entry.language, /./) && isCount(entry.format, MOST_SEQUENCE);
	if (!isNamed || !isKnown(policy, entry)) return isNamed;
	const kind = policy.kinds[entry.kind];
	return [
		fits(kind, entry.language),
		isText(entry.sha256, DIGEST) && entry.file === nameOf(entry),
		isRelease(policy, entry.release),
		isText(entry.date, DAY),
		isCount(entry.bytes, kind.most_unpacked),
		isCount(entry.unpacked, kind.most_unpacked)
	].every(Boolean);
}

/** What is wrong with a signed catalog, or nothing. */
function wrongWith(policy, catalog) {
	if (!isCount(catalog?.format, MOST_SEQUENCE)) return 'malformed';
	if (catalog.format !== policy.catalog.format) return 'unknown_format';
	const { sequence, published, files } = catalog;
	if (!isCount(sequence, MOST_SEQUENCE) || !isText(published, MOMENT)) return 'malformed';
	if (!Array.isArray(files) || !files.every((entry) => isSound(policy, entry))) return 'malformed';
	const slots = files.map((entry) => `${slotOf(entry)}.${entry.format}`);
	return new Set(slots).size === slots.length ? '' : 'malformed';
}

/**
 * Reads what answered at the address of the catalog.
 * @param {object} policy language_files.json.
 * @param {Buffer} bytes What came.
 * @param {string} key The public key, SPKI in base64.
 * @param {number} known The sequence of the catalog already held, 0 without one.
 * @returns {{verdict: string, catalog?: object}} « newer » with the catalog, « same », or why it is refused.
 */
function open(policy, bytes, key, known) {
	if (bytes.length > policy.catalog.most_bytes) return { verdict: 'oversized' };
	const line = bytes.indexOf('\n');
	const json = bytes.subarray(line + 1);
	const signature = bytes.subarray(0, Math.max(line, 0)).toString('latin1');
	if (!Signature.verifyRecord(key, recordOf(policy, json), signature))
		return { verdict: 'unsigned' };
	let catalog;
	try {
		catalog = JSON.parse(json.toString('utf8'));
	} catch (error) {
		if (!(error instanceof SyntaxError)) throw error;
		return { verdict: 'malformed' };
	}
	const wrong = wrongWith(policy, catalog);
	if (wrong) return { verdict: wrong };
	const { sequence } = catalog;
	if (sequence < known) return { verdict: 'older' };
	return sequence === known ? { verdict: 'same' } : { verdict: 'newer', catalog };
}

module.exports = {
	ALL,
	addressOf,
	buildPolicy,
	digestOf,
	isKnown,
	join,
	loadPolicy,
	nameOf,
	open,
	pack,
	policyFor,
	readName,
	seal,
	sequenceOf,
	slotOf,
	split,
	unpack
};
