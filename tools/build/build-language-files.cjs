// tools/build/build-language-files.cjs

/**
 * ==============================================================================
 * MODULE: The Language Files To Publish
 * DESCRIPTION:
 * Makes the files the phone keyboards download and the signed catalog that names
 * them, from the catalog last published. publish-language-files.yml runs it, and
 * language-files.md, with the touch keyboard, says how it all fits together.
 *
 * USAGE:
 *   node build-language-files.cjs make <folder> <last catalog|none> <moment> [release tag...]
 *     Writes the files that changed and the unsigned catalog; prints the name of
 *     the release to create, or « unchanged ». The moment is that of the publication,
 *     in UTC, given so that the same input gives the same files; the tags are those that exist.
 *   UPDATE_SIGNING_KEY="$(cat key.pem)" node build-language-files.cjs sign <folder>
 *   node build-language-files.cjs check <folder>
 *     Refuses a folder whose signed catalog, or a file of its release, is not what a phone would accept.
 *
 *   node build-language-files.cjs carry <folder> [language...]
 *     Fills the folder an offline application carries: the published catalog and its files.
 *   node build-language-files.cjs address      prints where the phones read the catalog
 *   node build-language-files.cjs licenses <folder>
 *     Adds the licenses of these files, under names that say so beside an application.
 *
 *   PHONE_FILES_RELEASE=<tag> is the release the files are for. Those of a prerelease are all
 *   made anew, « make <folder> none <moment> », and signed for it alone. PHONE_FILES_FOLDER is
 *   the folder « carry » takes them from, since nobody can download them before the release is out.
 *
 * FEATURES & RATIONALE:
 * 1. Releases of this repository never change once published. So each publication
 *    is a release that holds only what changed, and the catalog, on a branch of
 *    its own as the feeds of Sparkle, names the release of each file.
 * 2. Two contents are compared unpacked: another version of Node may pack the same
 *    words otherwise, and every phone would download them again for nothing.
 * 3. What an earlier publication lists and this one no longer makes stays listed: an
 *    application that only reads the format of last year keeps its words.
 * 4. The sequence passes that of the last catalog and of every release that exists,
 *    so a publication cut half-way never stops the next one.
 * ==============================================================================
 */

'use strict';

const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const Catalog = require('../lib/language-file-catalog.cjs');
const { judge } = require('../lib/language-file-keeper.cjs');
const { contents } = require('../lib/language-file-contents.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
const Signature = require('./update-asset-signature.cjs');
const products = require('../lib/product/products.cjs');

/** The license of each kind of file, by the name it takes in a release. */
const LICENSES = Object.freeze({
	'NOTICE.txt': ['dictionary.package', 'catalog', 'common', 'dictionaries', 'NOTICE.txt'],
	'en_agid_licence.txt': [
		...['dictionary.package', 'catalog', 'common', 'dictionaries', 'en_agid_licence.txt']
	],
	'emoji-license.txt': [
		...['packages', 'features', 'touch-keyboard', 'catalog', 'common', 'emoji', 'license.txt']
	]
});
const licenseName = (name) => `${products.name('app', 'asset_stem')}-language-files-${name}`;

const UNSIGNED = 'catalog.json';
/** Long enough for two megabytes on the slowest runner. */
const DOWNLOAD_MS = 120_000;
const DAY_LENGTH = 'YYYY-MM-DD'.length;
const same = (a) => (b) => Catalog.slotOf(a) === Catalog.slotOf(b) && a.format === b.format;

/**
 * The next catalog and the files it brings.
 * @param {object} policy language_files.json.
 * @param {object|null} last The catalog last published.
 * @param {string[]} tags The releases that exist.
 * @param {object[]} made What contents() gives.
 * @param {string} published The moment of the publication, as « 2026-12-29T20:00:00Z ».
 * @returns {{catalog: object, files: Map<string, Buffer>}|null} Null when nothing changed.
 */
function next(policy, last, tags, made, published) {
	const taken = tags
		.filter((tag) => tag.startsWith(policy.release))
		.map((tag) => Number(tag.slice(policy.release.length)))
		.filter(Number.isSafeInteger);
	const sequence = Math.max(last?.sequence ?? 0, ...taken) + 1;
	const before = last?.files ?? [];
	const files = new Map();
	const entries = made.map(({ content, ...slot }) => {
		const known = before.find(same(slot));
		const digest = Catalog.digestOf(content);
		if (known?.content === digest) return known;
		const packed = Catalog.pack(content);
		const sha256 = Catalog.digestOf(packed);
		const file = Catalog.nameOf({ ...slot, sha256 });
		files.set(file, packed);
		return {
			...slot,
			date: published.slice(0, DAY_LENGTH),
			release: `${policy.release}${sequence}`,
			file,
			bytes: packed.length,
			unpacked: content.length,
			sha256,
			content: digest
		};
	});
	if (files.size === 0) return null;
	const kept = before.filter((entry) => !entries.some(same(entry)));
	return {
		catalog: {
			format: policy.catalog.format,
			sequence,
			published,
			files: [...entries, ...kept]
		},
		files
	};
}

/** Reads a signed catalog as a phone does, or stops. */
function accepted(policy, key, bytes) {
	const { verdict, catalog } = Catalog.open(policy, bytes, key, 0);
	if (!catalog) throw new Error(`the catalog is refused: ${verdict}`);
	return catalog;
}

/** Refuses a folder a phone would not accept: its catalog, or a file of the release it announces. */
function check(policy, key, folder) {
	const catalog = accepted(policy, key, fs.readFileSync(path.join(folder, policy.catalog.file)));
	const release = `${policy.release}${catalog.sequence}`;
	const brought = catalog.files.filter((entry) => entry.release === release);
	if (brought.length === 0) throw new Error(`${release} brings no file`);
	for (const { kind, file, bytes, unpacked, sha256 } of brought) {
		const packed = fs.readFileSync(path.join(folder, file));
		if (packed.length !== bytes || Catalog.digestOf(packed) !== sha256)
			throw new Error(`${file} is not the one of the catalog`);
		const content = Catalog.unpack(packed, policy.kinds[kind].most_unpacked);
		if (content.length !== unpacked) throw new Error(`${file} is not of its length once unpacked`);
		const { parts } = policy.kinds[kind];
		if (Catalog.split(content).length !== parts.length)
			throw new Error(`${file} has not its parts: ${parts.join(', ')}`);
	}
	return { release, files: brought.map(({ file }) => file) };
}

/**
 * What an offline application carries: the published catalog, and its files of these kinds and languages.
 * A kind language_files.json does not name, a model for one, is never among them.
 * @param {object} policy language_files.json.
 * @param {string} key The public key of the applications.
 * @param {string[]} languages Those to carry; every one when empty.
 * @param {(address: string) => Promise<Buffer>} download
 * @returns {Promise<Map<string, Buffer>>} The files, the catalog first.
 */
async function carried(policy, key, languages, download) {
	const text = await download(Catalog.addressOf(policy));
	const { files } = accepted(policy, key, text);
	const listed = files.filter((entry) => Catalog.isKnown(policy, entry));
	const offered = new Set(listed.map(({ language }) => language));
	for (const language of languages)
		if (language === Catalog.ALL || !offered.has(language))
			throw new Error(`no file is published for the language « ${language} »`);
	for (const [kind, { by_language: each }] of Object.entries(policy.kinds))
		if (!each && !listed.some((entry) => entry.kind === kind))
			throw new Error(`no file is published for « ${kind} »`);
	const result = new Map([[policy.catalog.file, text]]);
	for (const entry of listed) {
		const { file, language, release } = entry;
		if (languages.length && language !== Catalog.ALL && !languages.includes(language)) continue;
		const bytes = await download(
			repoPaths.manifest.release_download.replace('{tag}', release).replace('{asset}', file)
		);
		const verdict = judge(entry, bytes);
		if (verdict !== 'whole') throw new Error(`${file}: ${verdict}`);
		result.set(file, bytes);
	}
	return result;
}

/** The bytes at an address; another answer than the file stops the build. */
async function downloaded(address) {
	const answer = await fetch(address, { signal: AbortSignal.timeout(DOWNLOAD_MS) });
	if (!answer.ok) throw new Error(`${address}: ${answer.status}`);
	return Buffer.from(await answer.arrayBuffer());
}

/** The files of a folder, asked by the address they will have. */
const readFrom = (folder) => async (address) =>
	fs.readFileSync(path.join(folder, path.posix.basename(address)));

/** Prepares what the Android build prepares, and gives its folder. */
function prepared() {
	execFileSync('node', [repoPaths.abs('ergoptia.android', 'tools', 'make-assets.mjs')], {
		stdio: ['ignore', 'ignore', 'inherit']
	});
	return repoPaths.abs('ergoptia.android', 'out', 'files');
}

/** Writes files in a new folder: one that exists may hold those of another publication. */
function written(folder, files) {
	fs.mkdirSync(folder);
	for (const [name, bytes] of files) fs.writeFileSync(path.join(folder, name), bytes);
}

/** Each command, given the policy, the public key, the environment, then its arguments. */
const COMMANDS = {
	address: ({ policy }) => Catalog.addressOf(policy),
	licenses(_, folder) {
		const names = Object.entries(LICENSES).map(([name, from]) => {
			fs.copyFileSync(repoPaths.abs(...from), path.join(folder, licenseName(name)));
			return licenseName(name);
		});
		return names.join('\n');
	},
	make({ policy, key, env }, folder, last, published, ...tags) {
		if (!published)
			throw new Error('make: which catalog was published last, or none, and what time is it?');
		const own = Catalog.sequenceOf(env.PHONE_FILES_RELEASE);
		if (own > 0 && (last !== 'none' || tags.length > 0))
			throw new Error('make: the list of a prerelease follows no other');
		// The number after this one is that of the prerelease.
		if (own > 0) tags.push(`${policy.release}${own - 1}`);
		const before = last === 'none' ? null : accepted(policy, key, fs.readFileSync(last));
		const made = next(policy, before, tags, contents(policy, prepared()), published);
		if (!made) return 'unchanged';
		written(folder, [...made.files, [UNSIGNED, JSON.stringify(made.catalog, null, '\t')]]);
		return `${policy.release}${made.catalog.sequence}`;
	},
	sign({ policy, key, env }, folder) {
		if (!env.UPDATE_SIGNING_KEY) throw new Error('UPDATE_SIGNING_KEY is not set');
		const catalog = JSON.parse(fs.readFileSync(path.join(folder, UNSIGNED), 'utf8'));
		const sealed = Catalog.seal(policy, catalog, env.UPDATE_SIGNING_KEY);
		// A secret that is not the key of the applications stops here, not on the phones.
		accepted(policy, key, sealed);
		fs.writeFileSync(path.join(folder, policy.catalog.file), sealed);
		return `signed ${policy.catalog.file}`;
	},
	check: ({ policy, key }, folder) => check(policy, key, folder).files.join('\n'),
	async carry({ policy, key, env }, folder, ...languages) {
		const from = env.PHONE_FILES_FOLDER;
		const files = await carried(policy, key, languages, from ? readFrom(from) : downloaded);
		written(folder, files);
		return [...files.keys()].join('\n');
	}
};

/** CLI. */
async function main([command, ...rest], env) {
	if (!Object.hasOwn(COMMANDS, command ?? '') || (command !== 'address' && !rest[0]))
		throw new Error(
			'usage: make <folder> <last catalog|none> <moment> [tag...] | sign <folder> | check <folder> | carry <folder> [language...] | licenses <folder> | address'
		);
	const key = Signature.loadPolicy().public_key_spki_base64;
	return COMMANDS[command]({ policy: Catalog.buildPolicy(env), key, env }, ...rest);
}

if (require.main === module)
	main(process.argv.slice(2), process.env).then(
		(said) => console.log(said),
		(error) => {
			console.error(`[ERROR] ${error.message}`);
			process.exitCode = 1;
		}
	);

module.exports = { LICENSES, carried, check, licenseName, next, readFrom };
