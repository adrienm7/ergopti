// tools/lib/word-context-inputs.cjs

/**
 * ==============================================================================
 * MODULE: Words In Context, Their Texts
 * DESCRIPTION:
 * Reads what build-word-context.cjs counts: the frozen texts, pinned by their
 * SHA-256, the committed dictionaries and the word counts of real messages, and
 * cuts a sentence into words the way the engines do.
 * ==============================================================================
 */

'use strict';

const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const zlib = require('node:zlib');

const { fold, readCharset, withLigature } = require('../build/build-dictionaries.cjs');
const repoPaths = require('./repo-paths.cjs');

/** The records of the words: those the desktop ships, and those only Android reads. */
const DICTIONARIES = ['common/dictionaries/sources.json', 'languages/words_sources.json'].map(
	(file) => repoPaths.abs('dictionary.package', `catalog/${file}`)
);

/** The start of a sentence, as a context. */
const START = '^';
/** A number, a quote or a bracket: the word after it is ranked without context. */
const BREAK = '#';

/**
 * A stable 32-bit hash (FNV-1a with a final mix).
 * @param {string} text The text.
 * @returns {number} The hash.
 */
function hash(text) {
	let value = 0x811c9dc5;
	for (let i = 0; i < text.length; i++) {
		value = Math.imul(value ^ text.charCodeAt(i), 0x01000193);
	}
	value ^= value >>> 13;
	value = Math.imul(value, 0x5bd1e995);
	return (value ^ (value >>> 15)) >>> 0;
}

const sha256 = (data) => crypto.createHash('sha256').update(data).digest('hex');

/**
 * The addresses whose content is fixed by their version: a dated OPUS release, a Hugging Face commit, an asset
 * of a release of this repository. An address that moves (a branch, a file replaced each week) is copied into
 * such a release first; its origin stays recorded beside it.
 */
const FIXED_ADDRESSES = Object.freeze([
	/^https:\/\/object\.pouta\.csc\.fi\/OPUS-[\w-]+\/v\d{4}(?:-\d{2}-\d{2}|q\d)\//,
	/^https:\/\/huggingface\.co\/datasets\/[\w.-]+\/[\w.-]+\/resolve\/[0-9a-f]{40}\//,
	/^https:\/\/github\.com\/adrienm7\/ergopti\/releases\/download\/[\w.-]+\/[\w.-]+$/
]);

/**
 * Whether an address can only ever serve one content.
 * @param {string} url The address of an input.
 * @returns {boolean} True when it names a version.
 */
const isFixedAddress = (url) => FIXED_ADDRESSES.some((address) => address.test(url));

/** Adds to the number a map holds for a key. */
const bump = (map, key, by) => map.set(key, (map.get(key) || 0) + by);

/**
 * Splits a text into words and context marks.
 * @param {string} text The text.
 * @param {string[]} elisions What stands before an apostrophe as a word of its own.
 * @param {boolean} ligature Whether the language writes « œ ».
 * @returns {string[]} Words with their capitals, START and BREAK marks; starts with START.
 */
function tokenise(text, elisions, ligature) {
	const tokens = [START];
	const pattern = /\p{L}+(?:’\p{L}+)*’?|\d+|[.!?…:;]+|[,()«»"“”–—]/gu;
	for (const [match] of text.normalize('NFC').replace(/['ʼ]/g, '’').matchAll(pattern)) {
		if (/^[.!?…:;]/.test(match)) tokens.push(START);
		else if (!/^\p{L}/u.test(match)) tokens.push(BREAK);
		else {
			// Half of the corpus writes « soeur »: both spellings are one word.
			let rest = ligature ? withLigature(match) : match;
			for (let cut = rest.indexOf('’'); cut > 0; cut = rest.indexOf('’')) {
				if (!elisions.includes(rest.slice(0, cut).toLowerCase())) break;
				tokens.push(rest.slice(0, cut + 1));
				rest = rest.slice(cut + 1);
			}
			if (rest) tokens.push(rest.replace(/’$/, ''));
		}
	}
	return tokens;
}

/**
 * The spoken lines of a transcript, without who speaks, what the transcriber
 * noted, the hesitations, the words left unfinished, and what a transcriber or
 * a speaker put twice in a row.
 * @param {string} text « [speaker001:] words (laugh) » per line.
 * @returns {string[]} The lines.
 */
function spokenLines(text) {
	return text
		.replace(/\[[^\]]*\]|\([^)]*\)/g, '')
		.replace(/(?<!\p{L})(?:euh|hum)(?!\p{L})[ ,.]*/giu, '')
		.replace(/(?<!\p{L})\p{L}+-(?= )/gu, '')
		.replace(/ {2,}/g, ' ')
		.replace(/(?<!\S)(\S+(?: \S+){1,40}?)(?: \1)+(?!\S)/g, '$1')
		.split('\n')
		.map((line) => line.trim())
		.filter(Boolean);
}

/**
 * Reads a word-per-line file named by a paths template.
 * @param {string} template The file.
 * @returns {string[]} Its words, without the comments.
 */
function readWords(template) {
	return fs
		.readFileSync(path.join(repoPaths.REPO_ROOT, repoPaths.expand(template)), 'utf8')
		.split('\n')
		.filter((line) => line && !line.startsWith('#'));
}

/**
 * The share of the words of real messages that each of the most frequent takes.
 * Messages leave accents out, so a word that only accents tell from another
 * (« a », « à ») is left to the other sources.
 * @param {string|undefined} template A count table of the corpus, or nothing.
 * @param {number} coverage The share of all the words its words make together.
 * @param {{elisions: string[], ligature: boolean}} rules How the language is cut into words.
 * @param {Iterable<string>} dictionary The frequent words of the language.
 * @returns {Map<string, number>} The shares; empty without a table.
 */
function readMessageShares(template, coverage, { elisions, ligature }, dictionary) {
	const shares = new Map();
	if (!template) return shares;
	const file = path.join(repoPaths.REPO_ROOT, repoPaths.expand(template));
	const words = Object.entries(JSON.parse(fs.readFileSync(file, 'utf8')).words);
	const total = words.reduce((sum, [, count]) => sum + count, 0) / coverage;
	for (const [word, count] of words) {
		for (const token of tokenise(word, elisions, ligature).slice(1)) {
			bump(shares, token.toLowerCase(), count / total);
		}
	}
	const charset = readCharset();
	const spellings = new Map();
	for (const word of dictionary) bump(spellings, fold(word, charset), 1);
	for (const word of shares.keys()) {
		if (spellings.get(fold(word, charset)) > 1) shares.delete(word);
	}
	return shares;
}

/**
 * Reads the words of a committed dictionary (format: build-dictionaries.cjs).
 * @param {string} language Language code.
 * @returns {{words: Set<string>, frequent: Map<string, number>}} Every word; the zipf10 of the frequent ones.
 */
function readDictionary(language) {
	const words = new Set();
	const frequent = new Map();
	let section = '';
	const records = DICTIONARIES.flatMap(
		(file) => JSON.parse(fs.readFileSync(file, 'utf8')).dictionaries
	);
	const { path: file } = records.find((record) => record.language === language);
	const text = fs.readFileSync(path.join(repoPaths.REPO_ROOT, repoPaths.expand(file)), 'utf8');
	for (const line of text.split('\n')) {
		if (line.startsWith('@')) section = line;
		const [head, list] = line.split('\t');
		if (section === '@frequent' && list) {
			for (const word of list.split(' ')) frequent.set(word, Number(head));
		} else if (section === '@lexicon' && list) {
			for (const word of list.split(' ')) words.add(word);
		}
	}
	return { words, frequent };
}

/**
 * The sentences of an input, downloaded once and refused unless its size and its digest are the pinned ones.
 * @param {object} input One input of a language.
 * @param {string} folder Where the downloads are kept.
 * @returns {Promise<string[]>} Distinct sentences, in order.
 */
async function readInput(input, folder) {
	const file = path.join(folder, input.file);
	if (!fs.existsSync(file)) {
		const response = await fetch(input.url);
		if (!response.ok) throw new Error(`${input.url}: HTTP ${response.status}`);
		fs.mkdirSync(folder, { recursive: true });
		fs.writeFileSync(file, Buffer.from(await response.arrayBuffer()));
	}
	const bytes = fs.readFileSync(file);
	if (bytes.length !== input.bytes)
		throw new Error(`${file}: ${bytes.length} bytes, pinned ${input.bytes}`);
	if (sha256(bytes) !== input.sha256) {
		throw new Error(`${file}: SHA-256 ${sha256(bytes)}, pinned ${input.sha256}`);
	}
	const text = (file.endsWith('.gz') ? zlib.gunzipSync(bytes) : bytes).toString('utf8');
	const lines = input.transcript ? spokenLines(text) : text.split('\n').filter(Boolean);
	return [...new Set(lines)];
}

module.exports = {
	BREAK,
	START,
	bump,
	hash,
	isFixedAddress,
	readDictionary,
	readInput,
	readMessageShares,
	readWords,
	sha256,
	tokenise
};
