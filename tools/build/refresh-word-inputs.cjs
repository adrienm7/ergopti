// tools/build/refresh-word-inputs.cjs

/**
 * ==============================================================================
 * MODULE: Word Inputs Refresh
 * DESCRIPTION:
 * Copies again, before a release, every word input whose origin moves (a
 * branch, a file replaced each week): it downloads each origin, names the copy
 * by its digest, compresses it into the folder given and rewrites its record in
 * context_sources.json, with the size and the SHA-256 of the text. A copy that
 * did not change keeps its record. The new copies go to a release of this
 * repository, which the maintainer publishes with the command this prints; the
 * build then reads them as pinned.
 *
 * USAGE:
 *     npm run word-context:refresh-inputs -- --into <folder> --day YYYY-MM-DD [--tag word-inputs-YYYY-MM]
 * The day is the one the copies are retrieved on, said rather than read from
 * the clock, so the same command gives the same file; the tag is its month by
 * default. The folder also keeps each copy
 * decompressed, as the build reads it, so the build runs before the upload:
 *     npm run word-context:build -- --inputs <folder>
 * ==============================================================================
 */

'use strict';

const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { Readable, Transform } = require('node:stream');
const { pipeline } = require('node:stream/promises');
const zlib = require('node:zlib');

const repoPaths = require('../lib/repo-paths.cjs');

const SOURCES = repoPaths.abs('dictionary.package', 'catalog/languages/context_sources.json');
/** The releases that hold the copies, one a month. */
const TAG = /^word-inputs-\d{4}-\d{2}$/;
/** A copy is named after its input, then the first eight digits of its SHA-256. */
const COPY = /^(.+)-[0-9a-f]{8}(\.[a-z]+)$/;
const DAY = /^\d{4}-\d{2}-\d{2}/;
const RELEASE = /word-inputs-\d{4}-\d{2}/;

/**
 * The records of the inputs copied from an origin, wherever the document holds them.
 * @param {object} node The document, or a part of it.
 * @returns {object[]}
 */
function copiedInputs(node) {
	if (!node || typeof node !== 'object') return [];
	const own = typeof node.origin === 'string' ? [node] : [];
	return own.concat(Object.values(node).flatMap(copiedInputs));
}

/**
 * Downloads an origin into the folder, counted and hashed as it comes, never held whole.
 * @param {object} input Its record.
 * @param {string} folder Where the copies go.
 * @param {Function} fetchFn The fetch the copy goes through.
 * @returns {Promise<{name: string, bytes: number, sha256: string}>} The copy, decompressed, named by its digest.
 */
async function download(input, folder, fetchFn) {
	const named = COPY.exec(input.file);
	if (!named)
		throw new Error(
			`${input.file}: not the name of a copy, <input>-<8 digits of its SHA-256>.<type>`
		);
	const response = await fetchFn(input.origin);
	if (!response.ok) throw new Error(`${input.origin}: HTTP ${response.status}`);
	const part = path.join(folder, `${named[1]}${named[2]}.part`);
	const digest = crypto.createHash('sha256');
	let bytes = 0;
	const count = new Transform({
		transform(chunk, _encoding, done) {
			bytes += chunk.length;
			digest.update(chunk);
			done(null, chunk);
		}
	});
	await pipeline(Readable.fromWeb(response.body), count, fs.createWriteStream(part));
	const sha256 = digest.digest('hex');
	const name = `${named[1]}-${sha256.slice(0, 8)}${named[2]}`;
	fs.renameSync(part, path.join(folder, name));
	return { name, bytes, sha256 };
}

/**
 * Copies every input whose origin moves, and rewrites the records of those that changed.
 * @param {{sources?: string, folder: string, tag: string, today: string, fetchFn?: Function}} options
 * @returns {Promise<string[]>} The files to publish in the release of the tag.
 */
async function refresh({ sources = SOURCES, folder, tag, today, fetchFn = fetch }) {
	if (!TAG.test(tag))
		throw new Error(`${tag}: not the tag of a release of word inputs, word-inputs-YYYY-MM`);
	if (!DAY.test(today)) throw new Error(`${today}: not a day, YYYY-MM-DD`);
	const document = JSON.parse(fs.readFileSync(sources, 'utf8'));
	const inputs = copiedInputs(document);
	if (!inputs.length) throw new Error(`${sources}: no input is copied from an origin`);
	fs.mkdirSync(folder, { recursive: true });
	const assets = [];
	for (const input of inputs) {
		if (!DAY.test(input.retrieved) || !RELEASE.test(input.retrieved))
			throw new Error(
				`${input.file}: its retrieved does not name the day and the release of its copy`
			);
		const copy = await download(input, folder, fetchFn);
		if (copy.sha256 === input.sha256) continue;
		const asset = `${copy.name}.gz`;
		await pipeline(
			fs.createReadStream(path.join(folder, copy.name)),
			zlib.createGzip({ level: 9 }),
			fs.createWriteStream(path.join(folder, asset))
		);
		Object.assign(input, {
			file: copy.name,
			url: repoPaths.manifest.release_download.replace('{tag}', tag).replace('{asset}', asset),
			bytes: copy.bytes,
			sha256: copy.sha256,
			retrieved: input.retrieved.replace(DAY, today).replace(RELEASE, tag)
		});
		assets.push(path.join(folder, asset));
	}
	if (assets.length) fs.writeFileSync(sources, `${JSON.stringify(document, null, '\t')}\n`);
	return assets;
}

/**
 * Reads the command line.
 * @param {string[]} argv Its arguments.
 * @returns {{folder: string, tag: string, today: string}}
 */
function options(argv) {
	const value = (name) => {
		const at = argv.indexOf(name);
		if (at >= 0 && !argv[at + 1]) throw new Error(`${name} needs a value`);
		return at >= 0 ? argv[at + 1] : undefined;
	};
	const folder = value('--into');
	const today = value('--day');
	if (!folder || !today)
		throw new Error('usage: --into <folder> --day YYYY-MM-DD [--tag word-inputs-YYYY-MM]');
	return {
		folder: path.resolve(folder),
		tag: value('--tag') ?? `word-inputs-${today.slice(0, 7)}`,
		today
	};
}

/**
 * Refreshes the copies the command line asks for, and says what is left to the maintainer.
 * @param {string[]} argv Its arguments.
 */
async function main(argv) {
	const chosen = options(argv);
	const assets = await refresh(chosen);
	if (!assets.length) {
		console.log('refresh-word-inputs: every copy is the one pinned; nothing to publish.');
		return;
	}
	console.log(`refresh-word-inputs: ${assets.length} new copies, pinned in context_sources.json.`);
	// Publishing is the maintainer's act: the release of the month is created, or added to when it exists.
	console.log(`Publish them: gh release create ${chosen.tag} --prerelease ${assets.join(' ')}`);
	console.log(
		`  (or, if ${chosen.tag} exists: gh release upload ${chosen.tag} ${assets.join(' ')})`
	);
	console.log(`Then rebuild: npm run word-context:build -- --inputs ${chosen.folder}`);
}

module.exports = { options, refresh };

if (require.main === module) {
	main(process.argv.slice(2)).then(
		() => {},
		(error) => {
			console.error(`refresh-word-inputs: ${error.message}`);
			process.exitCode = 1;
		}
	);
}
