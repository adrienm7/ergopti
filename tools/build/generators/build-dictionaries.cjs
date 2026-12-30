// tools/build/generators/build-dictionaries.cjs

/**
 * ==============================================================================
 * MODULE: Dictionary Builder
 * DESCRIPTION:
 * Builds the compact word dictionaries of the offline autocorrection and word
 * completion layer ({ergoptia.docs}/design/dictionary-autocorrect.md) and the Ergopti key
 * neighbour table its edit costs read, or checks that the committed files are
 * current (--check).
 *
 * WHY A BUILD STEP:
 * The drivers must load a dictionary in a few native string splits, without
 * folding accents or ranking words at run time (AutoHotkey would spend seconds
 * on 170,000 words). Everything a decision needs that does not depend on what
 * the user types is computed here: the frequency of every word (zipf10), the
 * accent restorations that are unambiguous, the completion buckets in
 * frequency order and the letters that sit next to each other on Ergopti.
 *
 * SOURCES (licences in {dictionary.package}/catalog/common/dictionaries/sources.json):
 *   - fr: Lexique 4.10 (CC BY-SA 4.0), word forms and subtitle frequencies.
 *     Its 33 MB table is not in the repository: pass it with --lexique (the
 *     extracted Lexique4.1.tsv, pinned by SHA-256). Without it --check verifies
 *     the committed fr.txt against its pin instead of rebuilding it.
 *   - en: 12dicts 2of12inf (public domain, AGID notice) for the words, ranked
 *     by the OpenSubtitles 2018 counts (CC BY-SA 4.0); both are in the
 *     repository, so en.txt is always rebuilt and compared.
 *   - the others, for Android alone: free lists and texts passed with --inputs and
 *     chosen by the rules of their record (inflected-words.cjs).
 *
 * USAGE:
 *     node tools/build/generators/build-dictionaries.cjs [--lexique <Lexique4.1.tsv>] [--inputs <folder>]
 *     node tools/build/generators/build-dictionaries.cjs --check [--lexique <...>] [--inputs <...>]
 * ==============================================================================
 */

'use strict';

const crypto = require('crypto');
const fs = require('fs');
const path = require('path');
const { parse } = require('smol-toml');

const { isSameJson } = require('../../lib/host/generated-file.cjs');
const { listedWords, typedAsIs } = require('../../lib/inflected-words.cjs');
const repoPaths = require('../../lib/repo-paths.cjs');

const ROOT = repoPaths.REPO_ROOT;
const SHARED = path.join(ROOT, 'apps', 'ergoptia', 'src', 'common');
const DATA = repoPaths.abs('dictionary.package', 'catalog/common');
const OUT_DIR = path.join(DATA, 'dictionaries');
const SOURCES = path.join(OUT_DIR, 'sources.json');
const LISTED = repoPaths.abs('dictionary.package', 'catalog/languages/words_sources.json');
const CHARSET = path.join(DATA, 'charset.txt');
const CONSTANTS = path.join(DATA, 'constants.toml');
const LANGUAGES = repoPaths.abs('dictionary.package', 'catalog/languages');
const LANGUAGE_FOLDER = { fr: 'french', en: 'english' };
const NEIGHBOURS = path.join(DATA, 'keyboard_neighbours.txt');
const LAYOUT = repoPaths.abs('layouts.registry', 'ergopti', 'sources', 'ergopti.toml');
const PHYSICAL_KEYS = path.join(SHARED, 'layouts', 'data', 'keycodes', 'physical_keys.json');
// The strings Ergoptia.exe must not carry (tools/test/test-windows-exe-av-surface.cjs):
// the Windows bundle embeds the dictionaries, so a word matching one of them
// (French « keylogger ») is left out rather than flagged by an antivirus.
const AV_SURFACE = path.join(ROOT, 'tools', 'ci', 'security/windows-exe-av-surface.json');

const FORMAT_VERSION = 1;
// Two keys are neighbours when their centres are at most this far apart, in
// key widths: one key across on a row, the two keys touching above or below
// on the staggered rows.
const NEIGHBOUR_DISTANCE = 1.15;

// =========================================
// =========================================
// ======= 1/ Shared inputs =================
// =========================================
// =========================================

const sha256 = (bytes) => crypto.createHash('sha256').update(bytes).digest('hex');

/**
 * The charset: lower → { upper, base }, in file order.
 * @returns {Map<string, {upper: string, base: string}>} The letters.
 */
function readCharset() {
	const letters = new Map();
	for (const line of fs.readFileSync(CHARSET, 'utf8').split('\n')) {
		if (line === '' || line.startsWith('#')) continue;
		const [lower, upper, base] = line.split(' ');
		if (!lower || !upper || !base) throw new Error(`charset.txt: malformed line « ${line} »`);
		letters.set(lower, { upper, base });
	}
	return letters;
}

/**
 * The lower-case form of a word, or null when it holds a character the
 * charset does not know.
 * @param {string} word Raw word.
 * @param {Map<string, {upper: string, base: string}>} charset Letters.
 * @returns {string|null} The word in lower case.
 */
function normalise(word, charset) {
	const lower = word.normalize('NFC').toLowerCase();
	for (const ch of lower) if (!charset.has(ch)) return null;
	return lower;
}

/**
 * The accent-folded key of a lower-case word.
 * @param {string} word Lower-case word.
 * @param {Map<string, {upper: string, base: string}>} charset Letters.
 * @returns {string} The folded key.
 */
function fold(word, charset) {
	let out = '';
	for (const ch of word) out += charset.get(ch).base;
	return out;
}

/**
 * Zipf times ten from occurrences per million, as an integer; 0 for a word
 * never counted.
 * @param {number} perMillion Occurrences per million words.
 * @returns {number} zipf10.
 */
function zipf10(perMillion) {
	if (!(perMillion > 0)) return 0;
	return Math.max(1, Math.round(10 * (Math.log10(perMillion) + 3)));
}

// ======================================
// ======================================
// ======= 2/ Word sources ===============
// ======================================
// ======================================

// Where French writes « œ » and Lexique « oe »: before « u » (cœur), in « œil »,
// at the start of a word (œdème, œnologie) and in the Greek roots below.
// « moelle », « coexister » and « poème » keep their two letters.
const FRENCH_LIGATURE = /oe(?=u|il)|^oe|(?<=^f)oe(?=t)|(?<=^c)oe(?=l)|(?<=^st)oe(?=c)|(?<=^myx)oe/g;

/**
 * Writes a French word with its « œ ».
 * @param {string} word Lower-case word.
 * @returns {string} The word as French spells it.
 */
const withLigature = (word) => word.replace(FRENCH_LIGATURE, 'œ');

/**
 * French: every single-word form of Lexique 4.10 with its orthographic
 * frequency (11_FreqOrtho, per million).
 * @param {string} tsvPath Lexique4.1.tsv.
 * @param {Map} charset Letters.
 * @returns {Map<string, number>} word → zipf10.
 */
function frenchWords(tsvPath, charset) {
	const lines = fs.readFileSync(tsvPath, 'utf8').split(/\r?\n/);
	const header = lines[0].split('\t');
	const wordColumn = header.indexOf('1_Mot');
	const freqColumn = header.indexOf('11_FreqOrtho');
	if (wordColumn < 0 || freqColumn < 0)
		throw new Error('Lexique: 1_Mot or 11_FreqOrtho column missing');
	const words = new Map();
	for (const line of lines.slice(1)) {
		if (line === '') continue;
		const cells = line.split('\t');
		const listed = normalise(cells[wordColumn], charset);
		if (!listed) continue;
		const word = withLigature(listed);
		const z = zipf10(Number(cells[freqColumn]));
		if (!words.has(word) || words.get(word) < z) words.set(word, z);
	}
	return words;
}

/**
 * English: the 12dicts 2of12inf words, ranked by the OpenSubtitles 2018
 * counts (a word the subtitles never use gets 0).
 * @param {string} wordsPath 2of12inf list.
 * @param {string} countsPath FrequencyWords `word count` list.
 * @param {Map} charset Letters.
 * @returns {Map<string, number>} word → zipf10.
 */
function englishWords(wordsPath, countsPath, charset) {
	const counts = new Map();
	let total = 0;
	for (const line of fs.readFileSync(countsPath, 'utf8').split('\n')) {
		const [word, count] = line.split(' ');
		if (!word || !count) continue;
		total += Number(count);
		const lower = word.toLowerCase();
		counts.set(lower, (counts.get(lower) || 0) + Number(count));
	}
	const words = new Map();
	for (const raw of fs.readFileSync(wordsPath, 'utf8').split('\n')) {
		const word = normalise(raw.replace(/[%!+]+$/, ''), charset);
		if (!word) continue;
		const count = counts.get(word) || 0;
		const z = zipf10((count / total) * 1e6);
		if (!words.has(word) || words.get(word) < z) words.set(word, z);
	}
	return words;
}

// ==============================================
// ==============================================
// ======= 3/ The dictionary file ===============
// ==============================================
// ==============================================

/**
 * Orders words by frequency, most frequent first, then by code point.
 * @param {[string, number]} a Entry.
 * @param {[string, number]} b Entry.
 * @returns {number} Sort order.
 */
const byFrequency = (a, b) => b[1] - a[1] || (a[0] < b[0] ? -1 : a[0] > b[0] ? 1 : 0);

/**
 * Renders one language's dictionary file.
 * @param {string} language Language code.
 * @param {Map<string, number>} words word → zipf10.
 * @param {object} source The language's sources.json record.
 * @param {Map} charset Letters.
 * @param {object} constants Parsed constants.toml.
 * @returns {string} The file's text.
 */
function renderDictionary(language, words, source, charset, constants) {
	const build = constants.build;
	const completion = constants.completion;
	if (build.completion_bucket_length > completion.min_prefix_length) {
		throw new Error('[build] completion_bucket_length exceeds [completion] min_prefix_length');
	}
	const entries = [...words.entries()].sort(byFrequency);

	// The alphabet: the letters the language's words use, in charset order.
	const used = new Set();
	for (const [word] of entries) for (const ch of word) used.add(ch);
	const alphabet = [...charset.keys()].filter((ch) => used.has(ch)).join('');

	// The frequent words, grouped by zipf10, most frequent group first: the
	// only words a correction or a completion may produce, hashed at load.
	if (
		build.frequent_min_zipf10 > constants.correction.min_candidate_zipf10 ||
		build.frequent_min_zipf10 > completion.min_zipf10
	) {
		throw new Error('[build] frequent_min_zipf10 exceeds a correction or completion threshold');
	}
	const groups = new Map();
	for (const [word, z] of entries) {
		if (z < build.frequent_min_zipf10) continue;
		if (!groups.has(z)) groups.set(z, []);
		groups.get(z).push(word);
	}

	// Every word, sharded by its first two letters: the « is it a word? »
	// guard parses one shard the first time a word of it is typed.
	const shards = new Map();
	for (const word of [...words.keys()].sort()) {
		const shard = [...word].slice(0, 2).join('');
		if (!shards.has(shard)) shards.set(shard, []);
		shards.get(shard).push(word);
	}

	// Unambiguous accent restorations, keyed by the folded spelling.
	const byKey = new Map();
	for (const [word, z] of entries) {
		const key = fold(word, charset);
		if (key === word) continue;
		if (!byKey.has(key)) byKey.set(key, []);
		byKey.get(key).push([word, z]);
	}
	const accents = [];
	for (const [key, forms] of [...byKey.entries()].sort((a, b) => (a[0] < b[0] ? -1 : 1))) {
		if (words.has(key)) continue;
		forms.sort(byFrequency);
		const [best, second] = forms;
		if (best[1] < build.accent_min_zipf10) continue;
		if (second && best[1] - second[1] < build.accent_margin_zipf10) continue;
		accents.push(`${key}\t${best[0]}`);
	}

	// Completion buckets: the most frequent long-enough words, by folded prefix.
	const minLength = completion.min_prefix_length + completion.min_extra_letters;
	const vocabulary = entries
		.filter(([word, z]) => z >= completion.min_zipf10 && [...word].length >= minLength)
		.slice(0, build.completion_vocabulary_size);
	const buckets = new Map();
	for (const [word] of vocabulary) {
		const key = fold(word, charset);
		const prefix = key.slice(0, build.completion_bucket_length);
		if (!buckets.has(prefix)) buckets.set(prefix, { keys: [], words: [] });
		buckets.get(prefix).keys.push(key);
		buckets.get(prefix).words.push(word);
	}
	const completions = [...buckets.entries()]
		.sort((a, b) => (a[0] < b[0] ? -1 : 1))
		.map(([prefix, bucket]) => `${prefix}\t${bucket.keys.join(' ')}\t${bucket.words.join(' ')}`);

	const lines = [
		`# ${source.rules ? path.posix.basename(source.path) : `common/dictionary/data/dictionaries/${language}.txt`}`,
		`# Generated by ${source.rules ? '' : 'tools/build/generators/'}build-dictionaries.cjs; do not edit.`,
		`# ${source.title}. Licence: ${source.spdx}. ${source.attribution}.`,
		'# Sections: @frequent (zipf10 TAB words), @lexicon (first two letters TAB',
		'# every word), @accents (folded TAB word), @completions (folded prefix TAB',
		'# folded words TAB words, most frequent first).',
		`@format ${FORMAT_VERSION}`,
		`@language ${language}`,
		`@alphabet ${alphabet}`,
		`@count ${words.size}`,
		'@frequent',
		...[...groups.entries()].map(([z, list]) => `${z}\t${list.join(' ')}`),
		'@lexicon',
		...[...shards.entries()].map(([shard, list]) => `${shard}\t${list.join(' ')}`),
		'@accents',
		...accents,
		'@completions',
		...completions,
		'@end'
	];
	return lines.join('\n') + '\n';
}

// ==============================================
// ==============================================
// ======= 4/ Ergopti key neighbours ============
// ==============================================
// ==============================================

/**
 * The letters next to each letter on Ergopti's base layer, on an ISO board.
 * @param {Map} charset Letters.
 * @returns {string} The neighbour file's text.
 */
function renderNeighbours(charset) {
	const layout = parse(fs.readFileSync(LAYOUT, 'utf8'));
	const base = layout.layers.find((layer) => layer.id === 'base');
	const physical = JSON.parse(fs.readFileSync(PHYSICAL_KEYS, 'utf8')).keys;
	const placed = [];
	for (const [code, binding] of Object.entries(base.keys)) {
		const text = typeof binding.text === 'string' ? binding.text : null;
		const geometry = physical[code] && physical[code].geometry && physical[code].geometry.iso;
		if (!text || !charset.has(text) || !geometry) continue;
		placed.push({ text, row: geometry.row, x: geometry.col + (geometry.width || 1) / 2 });
	}
	const neighbours = new Map();
	for (const a of placed) {
		for (const b of placed) {
			if (a === b) continue;
			const dy = a.row - b.row;
			const distance = Math.hypot(a.x - b.x, dy);
			if (Math.abs(dy) > 1 || distance > NEIGHBOUR_DISTANCE) continue;
			if (!neighbours.has(a.text)) neighbours.set(a.text, new Set());
			neighbours.get(a.text).add(b.text);
		}
	}
	const order = [...charset.keys()];
	const lines = [
		'# common/dictionary/data/keyboard_neighbours.txt',
		`# Generated by tools/build/generators/build-dictionaries.cjs from ${repoPaths.rel('layouts.registry', 'ergopti', 'sources', 'ergopti.toml')}`,
		'# (base layer, ISO geometry of physical_keys.json); do not edit.',
		'# Each line: a letter, one space, the letters on the keys touching it. A',
		'# substitution between neighbours costs [correction] cost_adjacent_substitution.'
	];
	for (const letter of order) {
		if (!neighbours.has(letter)) continue;
		const list = [...neighbours.get(letter)].sort((a, b) => order.indexOf(a) - order.indexOf(b));
		lines.push(`${letter} ${list.join('')}`);
	}
	return lines.join('\n') + '\n';
}

// ==================================
// ==================================
// ======= 5/ Entry point ===========
// ==================================
// ==================================

/**
 * Reads a flag's value from argv.
 * @param {string[]} argv Arguments.
 * @param {string} flag Flag name.
 * @returns {string|null} Its value.
 */
function option(argv, flag) {
	const index = argv.indexOf(flag);
	return index >= 0 ? argv[index + 1] : null;
}

/**
 * The words of a language from the inputs of its record.
 * @param {object} source The language's sources.json record.
 * @param {{lexique: string|null, folder: string|null, charset: Map, problems: string[]}} given
 *   Where the inputs out of the repository are, the letters, and the problems to add to.
 * @returns {Map<string, number>|null|undefined} word → zipf10; null when an input was not
 *   given; undefined when the record cannot be read, which is then a problem.
 */
function readWords(source, { lexique, folder, charset, problems }) {
	if (source.language === 'fr') {
		if (!lexique) return null;
		const digest = sha256(fs.readFileSync(lexique));
		if (digest === source.inputs[0].sha256) return frenchWords(lexique, charset);
		problems.push(
			`fr: ${lexique} has SHA-256 ${digest}, sources.json pins ${source.inputs[0].sha256}`
		);
		return undefined;
	}
	if (source.language === 'en') {
		// An input names its file as a template of the paths manifest ({corpus}/...).
		const files = source.inputs.map((input) => path.join(ROOT, repoPaths.expand(input.path)));
		source.inputs.forEach((input, i) => {
			const digest = sha256(fs.readFileSync(files[i]));
			if (digest !== input.sha256)
				problems.push(`en: ${input.path} has SHA-256 ${digest}, pinned ${input.sha256}`);
		});
		return englishWords(files[0], files[1], charset);
	}
	if (!source.rules) {
		problems.push(`${source.language}: no reader for this language`);
		return undefined;
	}
	if (!folder) return null;
	const lists = listedWords(source, folder, (word) => normalise(word, charset));
	return new Map([...lists].map(([word, perMillion]) => [word, zipf10(perMillion)]));
}

/**
 * Builds or checks every output.
 * @param {string[]} argv Command-line arguments.
 * @returns {number} Exit code.
 */
function main(argv) {
	const check = argv.includes('--check');
	const lexique = option(argv, '--lexique');
	const folder = option(argv, '--inputs');
	const charset = readCharset();
	const lower = (word) => normalise(word, charset);
	const constants = parse(fs.readFileSync(CONSTANTS, 'utf8'));
	const records = [SOURCES, LISTED].map((file) => [
		file,
		JSON.parse(fs.readFileSync(file, 'utf8'))
	]);
	const problems = [];
	const outputs = [];

	outputs.push([NEIGHBOURS, renderNeighbours(charset)]);
	const forbidden = Object.values(
		JSON.parse(fs.readFileSync(AV_SURFACE, 'utf8')).bundle.forbidden
	).map((pattern) => new RegExp(pattern, 'i'));

	for (const source of records.flatMap(([, record]) => record.dictionaries)) {
		const target = path.join(ROOT, repoPaths.expand(source.path));
		const words = readWords(source, { lexique, folder, charset, problems });
		if (words === undefined) continue;
		if (words) {
			// Known, so never corrected; without a frequency, so not offered from here.
			const named = LANGUAGE_FOLDER[source.language];
			const beside = named ? path.join(LANGUAGES, named) : path.dirname(target);
			const list = path.join(beside, 'typed_as_is.txt');
			for (const word of typedAsIs(list, fs.readFileSync(list, 'utf8'), lower))
				if (!words.has(word)) words.set(word, 0);
			for (const word of [...words.keys()])
				if (forbidden.some((re) => re.test(word))) words.delete(word);
			const text = renderDictionary(source.language, words, source, charset, constants);
			outputs.push([target, text]);
			source.output = {
				sha256: sha256(Buffer.from(text, 'utf8')),
				bytes: Buffer.byteLength(text, 'utf8'),
				words: words.size
			};
		} else if (!fs.existsSync(target) || sha256(fs.readFileSync(target)) !== source.output.sha256) {
			problems.push(
				`${source.path} does not match its pinned SHA-256 (rebuild with --lexique or --inputs)`
			);
		}
	}
	for (const [file, record] of records)
		outputs.push([file, JSON.stringify(record, null, '\t') + '\n']);

	for (const [target, text] of outputs) {
		const current = fs.existsSync(target) ? fs.readFileSync(target, 'utf8') : null;
		if (current === text || (current && target.endsWith('.json') && isSameJson(current, text)))
			continue;
		if (check)
			problems.push(
				`${path.relative(ROOT, target)} is stale: run node tools/build/generators/build-dictionaries.cjs`
			);
		else fs.writeFileSync(target, text, 'utf8');
	}
	for (const problem of problems) console.error(`build-dictionaries: ${problem}`);
	if (!problems.length)
		console.log(
			check ? 'build-dictionaries: every dictionary is current.' : 'build-dictionaries: written.'
		);
	return problems.length ? 1 : 0;
}

if (require.main === module) process.exitCode = main(process.argv.slice(2));

module.exports = { fold, normalise, readCharset, withLigature, zipf10 };
