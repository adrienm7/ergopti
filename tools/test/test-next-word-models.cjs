// tools/test/test-next-word-models.cjs

/**
 * ==============================================================================
 * MODULE: Next Word Models Check
 * DESCRIPTION:
 * Holds each next_word.bin of the catalog to what train-next-word.py wrote of it
 * and to the words it numbers: its record (next_word.json) names its bytes and
 * their SHA-256, it numbers the words of the context.txt beside it, its size is
 * the one of its layers, mixed with the counts it finds more next words than the
 * counts alone, and NOTICE.txt attributes it.
 *
 * WHY:
 * The model numbers the words of context.txt by their place. A context.txt built
 * again without the model trained again would leave a model that names other
 * words: an engine refuses it by the hash in its header, so the language would
 * lose its model without a word. The check fails here first. The model is learned
 * from sentences under share-alike licenses, so it travels with its attribution.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');

const TOML = require('smol-toml');
const { shared } = require('../lib/paths.cjs');
const publishedWords = require('../lib/published-words.cjs');
const repoPaths = require('../lib/repo-paths.cjs');

const CATALOG = repoPaths.abs('dictionary.package', 'catalog');
const NOTICE = path.join(CATALOG, 'common', 'dictionaries', 'NOTICE.txt');
const CASES = repoPaths.abs(
	'dictionary.package',
	'tests',
	'common',
	'unit',
	'next_word_vectors.json'
);
const PERCENT = 100;
/** The header train-next-word.py writes: its magic, the SHA-256 of the words, five numbers of four bytes. */
const MAGIC = 'ENW1';
const DIGEST_BYTES = 32;
const HEADER_NUMBERS = 5;
const FORMAT_VERSION = 3;
/** words_hash, as train-next-word.py and every reader compute it: exact in a double. */
const HASH_BASE = 257;
const HASH_PRIME = 4294967291;
/** The first numbers of the vocabulary: a word no list has, the start of a sentence, what cuts it. */
const MARKS = 3;
/** A float of a scale or a bias, and a weight, in bytes. */
const FLOAT = 4;
const WEIGHT = 1;
/** The recurrent layer holds three gates. */
const GATES = 3;

/**
 * The hash of the words a reader computes, one a line, the marks left out.
 * @param {string[]} words The words.
 * @returns {number}
 */
function wordsHash(words) {
	let value = 0;
	for (const byte of Buffer.from(words.join('\n'), 'utf8'))
		value = (value * HASH_BASE + byte) % HASH_PRIME;
	return value;
}

const sha256 = (bytes) => crypto.createHash('sha256').update(bytes).digest('hex');

/**
 * The words context.txt numbers after the marks, in their order, as train-next-word.py reads them.
 * @param {string} context The text of context.txt.
 * @returns {string[]} The words.
 */
function wordsOf(context) {
	const lines = context.split('\n');
	const from = lines.indexOf('@words');
	assert.ok(from >= 0, 'context.txt has no @words section');
	const words = [];
	for (const line of lines.slice(from + 1)) {
		if (line.startsWith('@')) break;
		if (line) words.push(...line.slice(line.indexOf(':') + 1).split(' '));
	}
	return words;
}

/**
 * The bytes of a model of these sizes: each matrix with a scale by row, then the biases.
 * @param {number} words The vocabulary.
 * @param {number} embedding The numbers of a word.
 * @param {number} hidden The numbers of the recurrent layer.
 * @returns {number} Its size, header included.
 */
function sizeOf(words, embedding, hidden) {
	const matrix = (rows, columns) => rows * FLOAT + rows * columns * WEIGHT;
	const header = MAGIC.length + DIGEST_BYTES + HEADER_NUMBERS * FLOAT;
	const matrices =
		matrix(words, embedding) +
		matrix(GATES * hidden, embedding) +
		matrix(GATES * hidden, hidden) +
		matrix(embedding, hidden);
	const biases = (GATES * hidden * 2 + embedding + words) * FLOAT;
	return header + matrices + biases;
}

/**
 * Checks the model of one language, when it has one.
 * @param {string} folder The folder of the language in the catalog.
 * @param {string} notice The text of NOTICE.txt.
 * @returns {boolean} Whether it has one.
 */
function checkModel(folder, notice) {
	const at = (file) => path.join(CATALOG, 'languages', folder, file);
	const hasModel = fs.existsSync(at('next_word.bin'));
	assert.equal(
		fs.existsSync(at('next_word.json')),
		hasModel,
		`${folder}: next_word.bin and next_word.json go together`
	);
	if (!hasModel) return false;
	const model = fs.readFileSync(at('next_word.bin'));
	const record = JSON.parse(fs.readFileSync(at('next_word.json'), 'utf8'));
	const words = wordsOf(fs.readFileSync(at('context.txt'), 'utf8'));
	// A model reads the words alone: the other sections of context.txt may be built again without it.
	const pin = sha256(words.join('\n'));
	assert.equal(record.bytes, model.length, `${folder}: next_word.json names another size`);
	assert.equal(record.sha256, sha256(model), `${folder}: next_word.json names other bytes`);
	assert.equal(
		record.words_sha256,
		pin,
		`${folder}: context.txt numbers other words, the model must be trained again`
	);
	assert.equal(model.subarray(0, MAGIC.length).toString('latin1'), MAGIC, `${folder}: not a model`);
	const digest = model.subarray(MAGIC.length, MAGIC.length + DIGEST_BYTES).toString('hex');
	assert.equal(digest, pin, `${folder}: the model numbers other words`);
	const numbers = MAGIC.length + DIGEST_BYTES;
	const [count, embedding, hidden, version, hashed] = [0, 1, 2, 3, 4].map((i) =>
		model.readUInt32LE(numbers + i * FLOAT)
	);
	assert.equal(version, FORMAT_VERSION, `${folder}: a format this check does not know`);
	assert.equal(count, MARKS + words.length, `${folder}: another vocabulary`);
	assert.equal(
		hashed,
		wordsHash(words),
		`${folder}: the hash of the header is not that of its words`
	);
	assert.equal(record.words_hash, hashed, `${folder}: next_word.json names another hash`);
	assert.equal(model.length, sizeOf(count, embedding, hidden), `${folder}: cut short or too long`);
	const { counts, mixed } = record.figures;
	for (const part of ['first', 'three'])
		assert.ok(
			mixed[part] > counts[part],
			`${folder}: mixed with the counts, the model finds no more ${part} words than the counts alone`
		);
	assert.ok(
		notice.includes(`${folder}/next_word.bin (`),
		`NOTICE.txt does not attribute ${folder}/next_word.bin`
	);
	return true;
}

/**
 * Holds the cases every reader replays to the format they test: the model they carry is whole and of these words,
 * and they mix it with the counts as context.toml says.
 */
function checkCases() {
	const cases = JSON.parse(fs.readFileSync(CASES, 'utf8'));
	const model = Buffer.from(cases.model, 'hex');
	assert.equal(
		sha256(model),
		cases.sha256,
		'next_word_vectors.json: its model is not the one it names'
	);
	const numbers = MAGIC.length + DIGEST_BYTES;
	assert.equal(
		model.readUInt32LE(numbers + 3 * FLOAT),
		FORMAT_VERSION,
		'next_word_vectors.json: another format'
	);
	assert.equal(
		model.readUInt32LE(numbers + 4 * FLOAT),
		wordsHash(cases.words),
		'next_word_vectors.json: its model numbers other words'
	);
	const rules = fs.readFileSync(path.join(CATALOG, 'languages', 'context.toml'), 'utf8');
	const mixed = /^\[next_word\][^[]*?^mixed = (\d+)$/m.exec(rules);
	assert.ok(mixed, 'context.toml: no [next_word] mixed');
	assert.equal(
		cases.mixed * PERCENT,
		Number(mixed[1]),
		'next_word_vectors.json: mixed otherwise than context.toml'
	);
}

/**
 * Holds the menu row of the models to its setting: drawn where the setting is, and grayed elsewhere with the reason
 * the setting gives, so no system builds a row of its own for a model it cannot read.
 */
function checkMenu() {
	const features = TOML.parse(
		fs.readFileSync(shared('settings/data/features/manifest.toml'), 'utf8')
	);
	// [[features.hotstrings.dictionary]] belongs to the last [[features.hotstrings]] table before it.
	const setting = features.features.hotstrings
		.flatMap(({ dictionary }) => dictionary ?? [])
		.find(({ id }) => id === 'next_word');
	assert.ok(setting, 'the manifest has no hotstrings.dictionary.next_word');
	const menu = JSON.parse(fs.readFileSync(shared('menu/data/menu_manifest.json'), 'utf8'));
	const row = menu.hotstrings_dictionary_group.find(
		({ id }) => id === 'hotstring_dictionary_next_word'
	);
	assert.ok(row, 'the dictionary group has no next-word row');
	assert.deepEqual(row.platforms, setting.platforms, 'the row is drawn where the setting is not');
	assert.equal(row.unavailable, 'grey', 'a system without the setting hides the row');
	assert.equal(row.reason_key, setting.reason_key, 'the row gives another reason than its setting');
}

const notice = fs.readFileSync(NOTICE, 'utf8');
checkCases();
checkMenu();
const trained = Object.values(publishedWords.LANGUAGES).filter((folder) =>
	checkModel(folder, notice)
);
console.log(
	`next word models: ${trained.length} checked (${trained.join(', ')}), the cases of the readers and the menu row.`
);
