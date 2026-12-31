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
 *     npm run word-context:build -- --inputs <folder> --learned <out folder>
 * Either takes --language <code>, to leave the other languages as they are.
 * --learned writes, instead of the data, the sentences it learns from, one a
 * line after what it counts for, and those kept aside, <language>.aside.txt:
 * train-next-word.py learns from the same and measures on the others.
 * The folder receives the downloads and is reused when they are already there.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { parse } = require('smol-toml');

const { fold, normalise, readCharset, withLigature } = require('./build-dictionaries.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
const {
	BREAK,
	START,
	bump,
	hash,
	readDictionary,
	readInput,
	readMessageShares,
	readWords,
	sha256,
	tokenise
} = require('../lib/word-context-inputs.cjs');
const { grammarSections, placesOf } = require('../lib/word-grammar.cjs');
const { nounSections } = require('../lib/word-nouns.cjs');

const LANGUAGES_DIR = repoPaths.abs('dictionary.package', 'catalog/languages');
const SOURCES = path.join(LANGUAGES_DIR, 'context_sources.json');
const CONSTANTS = path.join(LANGUAGES_DIR, 'context.toml');

/** 3: the nouns follow the grammar, where a reader of 2 would take them for more of it. */
const FORMAT_VERSION = 3;
const INDEX_BASE = 36;

// =========================================
// =========================================
// ======= 1/ Sentences =====================
// =========================================
// =========================================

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
	// A spelling no dictionary has is another one's without its accent (« Strasse ») as often as a name.
	const listed = rules.refuse_bare
		? new Set([...dictionary.words].map((word) => fold(word, charset)))
		: new Set();
	for (const [word, count] of counts.words) {
		if (count < rules.min_count || refused.has(word)) continue;
		// A foreign name may hold a letter no engine can read.
		if (normalise(word.replaceAll('’', ''), charset) === null) continue;
		const shown = spelling(word, counts, rules.capital_share);
		const elided = word.includes('’');
		const isBare = !elided && listed.has(fold(word, charset));
		const unlisted = count >= rules.min_count_unlisted && !isBare;
		const isListed = dictionary.words.has(word) || rules.forgotten?.includes(word);
		if (!isListed && !(unlisted && (elided || shown !== word))) continue;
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
 * @param {string[]} grammar What word-grammar.cjs learned, then the nouns of word-nouns.cjs.
 * @returns {string} The text.
 */
function render(language, source, vocabulary, pairs, triples, grammar) {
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
		'# @classes: the class of each word, those of the dictionary after these, two hexadecimal digits each.',
		'# @grammar: how much a class says for each other one (word-grammar.cjs), one line for each class around.',
		'# @nouns: a class of nouns (word-nouns.cjs), TAB, its words by their place in base 36.',
		`@format ${FORMAT_VERSION}`,
		`@language ${language}`,
		`@count ${vocabulary.length}`,
		'@words',
		...group(vocabulary.map(({ shown, score: value }) => [shown, value])).split(';'),
		'@pairs',
		...table(pairs),
		'@triples',
		...table(triples),
		...grammar,
		'@end',
		''
	].join('\n');
}

/**
 * The sentences one language learns from, each with what it counts for, and those kept aside to measure.
 * @param {object} chosen Its table of context.toml.
 * @param {{lines: string[], weight: number, chatty: boolean}[]} texts Its inputs; the measured sentences come from the first.
 * @param {object} constants Parsed context.toml.
 * @returns {{learned: {tokens: string[], weight: number}[], aside: string[]}} The sentences.
 */
function learnedSentences(chosen, texts, constants) {
	const { elisions, ligature, stock_names: stock } = chosen;
	const names = new Set(stock);
	const markers = new Set(chosen.chatty);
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
	return { learned, aside };
}

/**
 * Writes the sentences a language learns from, one a line after what it counts for.
 * @param {string} folder Where.
 * @param {string} language Language code.
 * @param {{lines: string[], weight: number, chatty: boolean}[]} texts Its inputs.
 * @param {object} constants Parsed context.toml.
 * @returns {void}
 */
function writeLearned(folder, language, texts, constants) {
	const chosen = constants.languages[language];
	const { learned, aside } = learnedSentences(chosen, texts, constants);
	fs.mkdirSync(folder, { recursive: true });
	const lines = learned.map(({ tokens, weight }) => `${weight}\t${tokens.join(' ')}\n`);
	fs.writeFileSync(path.join(folder, `${language}.txt`), lines.join(''));
	// The sentences kept aside, read the same way, to measure on.
	const measured = aside.map(
		(line) => `${tokenise(line, chosen.elisions, chosen.ligature).join(' ')}\n`
	);
	fs.writeFileSync(path.join(folder, `${language}.aside.txt`), measured.join(''));
}

/**
 * Builds a language from its sentences.
 * @param {string} language Language code.
 * @param {object} source Its record.
 * @param {{lines: string[], weight: number}[]} texts Its inputs; the measured sentences come from the first.
 * @param {object} constants Parsed context.toml.
 * @param {string} folder Where the downloads are kept.
 * @returns {Promise<{context: string, heldOut: string}>} The two files.
 */
async function buildLanguage(language, source, texts, constants, folder) {
	const chosen = constants.languages[language];
	const { stock_names: stock, ligature } = chosen;
	const refused = new Set([...stock, ...readWords(source.never_suggested)]);
	const { learned, aside } = learnedSentences(chosen, texts, constants);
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
	const grammar = grammarSections(learned, vocabulary, dictionary.frequent, constants.grammar);
	const places = placesOf(vocabulary, dictionary.frequent);
	grammar.push(
		...(await nounSections(source.nouns, folder, places, learned, Boolean(chosen.capital_nouns)))
	);
	aside.sort((a, b) => hash(a) - hash(b) || (a < b ? -1 : 1));
	return {
		context: render(language, source, vocabulary, pairs, triples, grammar),
		heldOut: `${aside.slice(0, constants.held_out.sentences).join('\n')}\n`
	};
}

// =========================================
// =========================================
// ======= 5/ Entry point ==================
// =========================================
// =========================================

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
	const only = argv.includes('--language') ? argv[argv.indexOf('--language') + 1] : null;
	const learnedTo = argv.includes('--learned') ? argv[argv.indexOf('--learned') + 1] : null;
	const problems = [];
	for (const source of document.languages) {
		if (only && source.language !== only) continue;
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
			if (learnedTo) {
				writeLearned(learnedTo, source.language, read, constants);
				continue;
			}
			const built = await buildLanguage(source.language, source, read, constants, folder);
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
	if (!check && !learnedTo) fs.writeFileSync(SOURCES, `${JSON.stringify(document, null, '\t')}\n`);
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
