// tools/build/build-word-context.cjs

/**
 * ==============================================================================
 * MODULE: Word Context Builder
 * DESCRIPTION:
 * Builds, per language, the words in context that next word prediction,
 * completion and correction rank with: which word follows one word (pairs) or
 * two (triples), as whole-number scores. Also writes the sentences kept aside,
 * on which the quality is measured. --check verifies the committed files.
 *
 * WHY THE SCORES ARE COMPUTED HERE:
 * An engine then only adds and compares integers, so Java, Lua and AutoHotkey
 * give the same answer. A score is a zipf10, the unit of the dictionaries: ten
 * times the log10 of the occurrences per billion words, here « per billion
 * words that follow this context ».
 *
 * WHAT NEVER SHIPS:
 * A sentence (only counts), a stock first name of the corpus, and the words of
 * never_suggested.txt, which stay known and typeable but are never offered.
 *
 * SOURCES: context_sources.json (inputs pinned by SHA-256, licenses). The
 * inputs are frozen releases, so the same command gives the same bytes.
 *
 * USAGE:
 *     npm run word-context:build -- --inputs <folder>
 *     npm run word-context:build -- --check [--inputs <folder>]
 * The folder receives the downloads and is reused when they are already there.
 * ==============================================================================
 */

'use strict';

const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const zlib = require('node:zlib');
const { parse } = require('smol-toml');

const { fold, normalise, readCharset, withLigature } = require('./build-dictionaries.cjs');
const repoPaths = require('../lib/repo-paths.cjs');

const LANGUAGES_DIR = repoPaths.abs('dictionary.package', 'catalog/languages');
const DICTIONARIES_DIR = repoPaths.abs('dictionary.package', 'catalog/common/dictionaries');
const SOURCES = path.join(LANGUAGES_DIR, 'context_sources.json');
const CONSTANTS = path.join(LANGUAGES_DIR, 'context.toml');

const FORMAT_VERSION = 1;
/** The start of a sentence, as a context. */
const START = '^';
/** A number, a quote or a bracket: the word after it is ranked without context. */
const BREAK = '#';
const INDEX_BASE = 36;

const sha256 = (data) => crypto.createHash('sha256').update(data).digest('hex');

// =========================================
// =========================================
// ======= 1/ Text to words =================
// =========================================
// =========================================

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

/**
 * Whether a sentence reads like a message: short, and between two people.
 * @param {string[]} tokens The sentence.
 * @param {{max_words: number}} rule The [chatty] table.
 * @param {Set<string>} markers The language's words of the first and second person, of greeting and of answer.
 * @returns {boolean} Whether it does.
 */
function isChatty(tokens, rule, markers) {
	return (
		tokens.length <= rule.max_words && tokens.some((token) => markers.has(token.toLowerCase()))
	);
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
 * Whether a sentence is kept aside. Sentences that differ only by short words
 * or by a stock name share a key, so a variant of a measured sentence is never
 * learned from.
 * @param {string[]} tokens The sentence.
 * @param {{key_word_min_length: number, one_in: number}} rule The [held_out] table.
 * @param {Set<string>} names Stock first names.
 * @returns {boolean} Whether it is kept aside.
 */
function isHeldOut(tokens, rule, names) {
	const words = tokens
		.map((token) => token.toLowerCase())
		.filter((word) => word.length >= rule.key_word_min_length && !names.has(word));
	return hash([...new Set(words)].sort().join(' ')) % rule.one_in === 0;
}

// =========================================
// =========================================
// ======= 2/ Counts =======================
// =========================================
// =========================================

const bump = (map, key, by) => map.set(key, (map.get(key) || 0) + by);

/** Counts what follows each context. */
class Followers {
	constructor() {
		this.totals = new Map();
		this.words = new Map();
	}

	/**
	 * @param {string} context One or two words.
	 * @param {string} word The word that follows.
	 * @param {number} weight What one occurrence counts for.
	 * @returns {void}
	 */
	add(context, word, weight) {
		bump(this.totals, context, weight);
		if (!this.words.has(context)) this.words.set(context, new Map());
		bump(this.words.get(context), word, weight);
	}
}

/**
 * Counts the words, pairs and triples of the learned sentences.
 * @param {{tokens: string[], weight: number}[]} sentences Tokenized sentences.
 * @returns {object} The counts.
 */
function countWords(sentences) {
	const counts = {
		total: 0,
		words: new Map(),
		inside: new Map(),
		capitals: new Map(),
		pairs: new Followers(),
		triples: new Followers()
	};
	for (const { tokens, weight } of sentences) {
		for (let i = 1; i < tokens.length; i++) {
			const token = tokens[i];
			if (token === START || token === BREAK) continue;
			const word = token.toLowerCase();
			const before = tokens[i - 1].toLowerCase();
			counts.total += weight;
			bump(counts.words, word, weight);
			if (before !== START) {
				if (!counts.inside.has(word)) counts.inside.set(word, new Map());
				bump(counts.inside.get(word), token, weight);
				if (token !== word) bump(counts.capitals, word, weight);
			}
			counts.pairs.add(before, word, weight);
			if (i > 1 && before !== START && before !== BREAK) {
				counts.triples.add(`${tokens[i - 2].toLowerCase()} ${before}`, word, weight);
			}
		}
	}
	return counts;
}

// =========================================
// =========================================
// ======= 3/ Scores =======================
// =========================================
// =========================================

const PER_BILLION = 1e9;
const score = (probability) => Math.round(10 * Math.log10(probability * PER_BILLION));
const byScore = (a, b) => b[1] - a[1] || (a[0] < b[0] ? -1 : a[0] > b[0] ? 1 : 0);

/**
 * The most frequent spelling of a word inside a sentence, for the words nearly
 * always written with a capital (« I », « Paris »).
 * @param {string} word Lower-case word.
 * @param {object} counts The counts.
 * @param {number} share The share of capitals that makes it the spelling.
 * @returns {string} The spelling to show.
 */
function spelling(word, counts, share) {
	const seen = counts.inside.get(word);
	if (!seen) return word;
	const total = [...seen.values()].reduce((sum, count) => sum + count, 0);
	if ((counts.capitals.get(word) || 0) / total < share) return word;
	return [...seen].sort(byScore)[0][0];
}

/**
 * Chooses the words that may be predicted and scores them without context.
 * @param {object} counts The counts.
 * @param {{words: Set<string>, frequent: Map<string, number>}} dictionary The language's dictionary.
 * @param {Set<string>} refused Words never offered.
 * @param {object} rules The [vocabulary] table.
 * @param {Map<string, number>} inMessages The share of messages' words each frequent one takes.
 * @returns {{word: string, shown: string, score: number}[]} Most frequent first.
 */
function chooseVocabulary(counts, dictionary, refused, rules, inMessages) {
	const chosen = [];
	const charset = readCharset();
	for (const [word, count] of counts.words) {
		if (count < rules.min_count || refused.has(word)) continue;
		// A foreign name may hold a letter no engine can read.
		if (normalise(word.replaceAll('’', ''), charset) === null) continue;
		const shown = spelling(word, counts, rules.capital_share);
		const unlisted = count >= rules.min_count_unlisted;
		const elided = word.includes('’');
		if (!dictionary.words.has(word) && !(unlisted && (elided || shown !== word))) continue;
		const here = count / counts.total;
		const there = dictionary.frequent.has(word)
			? 10 ** (dictionary.frequent.get(word) / 10) / PER_BILLION
			: here;
		const written = (here + there) / 2;
		const alone = inMessages.has(word)
			? written + rules.message_share * (inMessages.get(word) - written)
			: written;
		chosen.push({ word, shown, count, score: score(alone) });
	}
	chosen.sort((a, b) => b.count - a.count || (a.word < b.word ? -1 : 1));
	return chosen
		.slice(0, rules.max_words)
		.sort((a, b) => b.score - a.score || (a.word < b.word ? -1 : 1));
}

/**
 * Keeps, for each context, the words it makes clearly more likely.
 * @param {Followers} followers The counts.
 * @param {object} rules The [pairs] or [triples] table.
 * @param {(word: string) => boolean} known Whether a word may be predicted.
 * @param {(context: string, word: string) => number} fallback The score without this context.
 * @returns {Map<string, [string, number][]>} Context → words, best first.
 */
function chooseFollowers(followers, rules, known, fallback) {
	const chosen = new Map();
	for (const [context, words] of followers.words) {
		const total = followers.totals.get(context);
		const readable = context.split(' ').every((w) => w === START || w === BREAK || known(w));
		if (total < rules.min_context || !readable) continue;
		const kept = [];
		for (const [word, count] of words) {
			if (count < rules.min_count || !known(word)) continue;
			// Absolute discounting: a small count promises less than it shows.
			const value = score((count - rules.discount) / (total + rules.doubt));
			if (value >= fallback(context, word) + rules.min_gain) kept.push([word, value]);
		}
		if (kept.length) chosen.set(context, kept.sort(byScore).slice(0, rules.max_words));
	}
	return chosen;
}

// =========================================
// =========================================
// ======= 4/ The file =====================
// =========================================
// =========================================

/**
 * Groups entries of equal score: « 72:a b;70:c ».
 * @param {[string, number][]} entries Entries, best first.
 * @returns {string} The groups.
 */
function group(entries) {
	const groups = [];
	for (const [text, value] of entries) {
		const last = groups.at(-1);
		if (last?.value === value) last.texts.push(text);
		else groups.push({ value, texts: [text] });
	}
	return groups.map(({ value, texts }) => `${value}:${texts.join(' ')}`).join(';');
}

/**
 * Renders a language's file.
 * @param {string} language Language code.
 * @param {object} source Its context_sources.json record.
 * @param {object[]} vocabulary The words.
 * @param {Map} pairs Words after one word.
 * @param {Map} triples Words after two.
 * @returns {string} The text.
 */
function render(language, source, vocabulary, pairs, triples) {
	const index = new Map(vocabulary.map(({ word }, i) => [word, i.toString(INDEX_BASE)]));
	const table = (contexts) =>
		[...contexts]
			.sort((a, b) => (a[0] < b[0] ? -1 : 1))
			.map(([context, words]) => `${context}\t${group(words.map(([w, v]) => [index.get(w), v]))}`);
	return [
		'# Words in context. Generated by build-word-context.cjs; do not edit.',
		`# License: ${source.spdx}. ${source.attribution}.`,
		'# @words: score:words, best first; a word is named below by its place, in base 36.',
		'# @pairs and @triples: one or two words, TAB, score:words that follow.',
		'# ^ is the start of a sentence, # a number or a quote.',
		`@format ${FORMAT_VERSION}`,
		`@language ${language}`,
		`@count ${vocabulary.length}`,
		'@words',
		...group(vocabulary.map(({ shown, score: value }) => [shown, value])).split(';'),
		'@pairs',
		...table(pairs),
		'@triples',
		...table(triples),
		'@end',
		''
	].join('\n');
}

/**
 * Builds a language from its sentences.
 * @param {string} language Language code.
 * @param {object} source Its record.
 * @param {{lines: string[], weight: number}[]} texts Its inputs; the measured sentences come from the first.
 * @param {object} constants Parsed context.toml.
 * @returns {{context: string, heldOut: string}} The two files.
 */
function buildLanguage(language, source, texts, constants) {
	const chosen = constants.languages[language];
	const { elisions, ligature, stock_names: stock } = chosen;
	const names = new Set(stock);
	const markers = new Set(chosen.chatty);
	const refused = new Set([...stock, ...readWords(source.never_suggested)]);
	const learned = [];
	const aside = [];
	for (const [i, { lines, weight, chatty }] of texts.entries()) {
		for (const line of lines) {
			const tokens = tokenise(line, elisions, ligature);
			const twice = isChatty(tokens, constants.chatty, markers) ? constants.chatty.weight : 1;
			if (!isHeldOut(tokens, constants.held_out, names))
				learned.push({ tokens, weight: weight * (chatty ? twice : 1) });
			else if (i === 0) aside.push(ligature ? line.replace(/\p{L}+/gu, withLigature) : line);
		}
	}
	const counts = countWords(learned);
	const rules = { ...constants.vocabulary, ...chosen.vocabulary };
	const dictionary = readDictionary(language);
	const messages = readMessageShares(
		source.message_words,
		rules.message_coverage,
		chosen,
		dictionary.frequent.keys()
	);
	const vocabulary = chooseVocabulary(counts, dictionary, refused, rules, messages);
	const alone = new Map(vocabulary.map(({ word, score: value }) => [word, value]));
	const known = (word) => alone.has(word);
	const step = constants.ranking.fallback_cost;
	const pairs = chooseFollowers(
		counts.pairs,
		{ ...constants.pairs, ...chosen.pairs },
		known,
		(_context, word) => alone.get(word) - step
	);
	const pairScore = new Map([...pairs].map(([context, words]) => [context, new Map(words)]));
	const kept = { ...constants.triples, ...chosen.triples };
	const triples = chooseFollowers(counts.triples, kept, known, (context, word) => {
		const pair = pairScore.get(context.slice(context.indexOf(' ') + 1))?.get(word);
		return Math.max(pair ?? 0, alone.get(word) - step) - step;
	});
	aside.sort((a, b) => hash(a) - hash(b) || (a < b ? -1 : 1));
	return {
		context: render(language, source, vocabulary, pairs, triples),
		heldOut: `${aside.slice(0, constants.held_out.sentences).join('\n')}\n`
	};
}

// =========================================
// =========================================
// ======= 5/ Inputs and entry point =======
// =========================================
// =========================================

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
	const text = fs.readFileSync(path.join(DICTIONARIES_DIR, `${language}.txt`), 'utf8');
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
 * The sentences of an input, downloaded once and refused unless its digest is the pinned one.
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
	if (sha256(bytes) !== input.sha256) {
		throw new Error(`${file}: SHA-256 ${sha256(bytes)}, pinned ${input.sha256}`);
	}
	const text = (file.endsWith('.gz') ? zlib.gunzipSync(bytes) : bytes).toString('utf8');
	const lines = input.transcript ? spokenLines(text) : text.split('\n').filter(Boolean);
	return [...new Set(lines)];
}

/**
 * Builds or checks the files.
 * @param {string[]} argv Arguments.
 * @returns {Promise<string[]>} The problems.
 */
async function main(argv) {
	const check = argv.includes('--check');
	const folder = argv.includes('--inputs') ? argv[argv.indexOf('--inputs') + 1] : null;
	if (!check && !folder) throw new Error('--inputs <folder> is required to build');
	const constants = parse(fs.readFileSync(CONSTANTS, 'utf8'));
	const document = JSON.parse(fs.readFileSync(SOURCES, 'utf8'));
	const problems = [];
	for (const source of document.languages) {
		const outputs = [source.context, source.held_out, source.spoken].filter(Boolean);
		const files = outputs.map(({ path: template }) =>
			path.join(repoPaths.REPO_ROOT, repoPaths.expand(template))
		);
		const texts = [];
		if (folder) {
			const read = [];
			for (const input of source.inputs) {
				const { weight, chatty } = input;
				read.push({ lines: await readInput(input, folder), weight, chatty });
			}
			const built = buildLanguage(source.language, source, read, constants);
			texts.push(built.context, built.heldOut);
			if (source.spoken) {
				texts.push(`${(await readInput(source.spoken.input, folder)).join('\n')}\n`);
			}
		}
		outputs.forEach((output, i) => {
			if (!check) {
				fs.mkdirSync(path.dirname(files[i]), { recursive: true });
				fs.writeFileSync(files[i], texts[i]);
				output.sha256 = sha256(texts[i]);
			} else {
				const committed = fs.readFileSync(files[i], 'utf8');
				if (sha256(committed) !== output.sha256) {
					problems.push(`${output.path} is not the pinned file: rebuild it`);
				} else if (texts[i] !== undefined && texts[i] !== committed) {
					problems.push(`${output.path} is stale: rebuild it`);
				}
			}
		});
	}
	if (!check) fs.writeFileSync(SOURCES, `${JSON.stringify(document, null, '\t')}\n`);
	return problems;
}

module.exports = { main };

if (require.main === module) {
	main(process.argv.slice(2)).then(
		(problems) => {
			for (const problem of problems) console.error(`build-word-context: ${problem}`);
			process.exitCode = problems.length ? 1 : 0;
		},
		(error) => {
			console.error(`build-word-context: ${error.message}`);
			process.exitCode = 1;
		}
	);
}
