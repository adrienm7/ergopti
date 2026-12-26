// tools/test/test-hotstring-english-misspellings.cjs

/**
 * ==============================================================================
 * MODULE: English Misspellings Are Corrected Without Breaking Correct Text
 * DESCRIPTION:
 * English autocorrection section `misspellings` replaces a common misspelling
 * with its word (maintainer request of 2026-12-23). This gate holds its
 * selection rule and its effect on the shipped data:
 *   - no trigger is an English word, nor a French one typed with or without its
 *     accents, nor what precedes the apostrophe of a contraction (« wouldn »);
 *   - none is a word of another language with a word list: English texts quote
 *     its names (« Liga Profesional »);
 *   - every correction is made of known words;
 *   - every entry waits for the end of a whole word and keeps its case, so
 *     nothing happens while a longer word is typed;
 *   - typed through the engine, the section changes NOTHING in correct English,
 *     French or source code.
 * An American list and the subtitle one, which holds British spellings and
 * names, say what English is: a British spelling is never a misspelling.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { parse } = require('smol-toml');
const { catalogueFile } = require('../lib/hotstrings/hotstring-catalogue.cjs');
const replay = require('../lib/hotstrings/hotstring-web-replay.cjs');
const { fold, wordList } = require('../lib/hotstrings/hotstring-word-lists.cjs');
const repoPaths = require('../lib/repo-paths.cjs');

const CORPUS = repoPaths.abs('corpus', 'catalog');
const FRENCH = repoPaths.abs('dictionary.package', 'catalog/common/dictionaries/fr.txt');
const SUBTITLES = 'languages/english/frequency/opensubtitles_2018/en_50k.txt';
const SECTION = 'misspellings';
// Subtitles hold misspellings too: one is a word only when it is not this much
// rarer than its correction.
const RARER_THAN_CORRECTION = 0.05;
// Misspellings the corpus texts themselves hold, each read in its sentence: the
// section corrects them. Any other change to a sample is a wrong correction.
const SOURCE_MISSPELLINGS = new Set(['errror', 'milion', 'preceeding', 'sofware']);
// Correct words outside the two lists.
const KNOWN_WORDS = new Set([
	'apologises',
	'entrepreneurship',
	'identifier',
	'identifiers',
	"would've"
]);
// Asked for by name although the German list holds it, an old past of « weichen ».
const ALLOWED_CONFLICTS = new Set(['wich']);
const CONTRACTION_ENDINGS = ["'t", "'s", "'re", "'ll", "'ve", "'d", "'m"];
const EXAMPLES = [
	['recieve', 'receive'],
	['definately', 'definitely'],
	['seperate', 'separate'],
	['occured', 'occurred'],
	['untill', 'until'],
	['wich', 'which'],
	['teh', 'the'],
	['adress', 'address'],
	['begining', 'beginning'],
	['beleive', 'believe'],
	['didnt', 'didn’t'],
	['alot', 'a lot']
];

const read = (...parts) => fs.readFileSync(path.join(CORPUS, ...parts), 'utf8');
const { type } = replay;
const strip = (text) => text.normalize('NFD').replace(/\p{Mn}/gu, '');

/**
 * Every French word form of Lexique, with and without its accents.
 * @returns {Set<string>} Lowercase forms.
 */
function frenchForms() {
	const lines = fs.readFileSync(FRENCH, 'utf8').split('\n');
	const forms = new Set();
	const lexicon = lines.slice(lines.indexOf('@lexicon') + 1, lines.indexOf('@accents'));
	for (const line of lexicon)
		for (const word of line.split('\t')[1].split(' ')) forms.add(word).add(strip(word));
	return forms;
}

/**
 * The distinct words of every text of a corpus folder, as typed.
 * @param {string} folder Folder under the corpus catalog.
 * @returns {Set<string>} Words.
 */
function wordsOf(folder) {
	const words = new Set();
	// One book writes its circumflexes apart (« adress^at »): no word ends there.
	for (const name of fs.readdirSync(path.join(CORPUS, folder)))
		for (const word of read(folder, name).match(/[\p{L}\p{N}_]+(?![\p{L}\p{N}_^])/gu) ?? [])
			words.add(word);
	return words;
}

/**
 * How often each word is said in the English subtitles.
 * @returns {Map<string, number>} Word → occurrences.
 */
function subtitleCounts() {
	const rows = read(SUBTITLES).trim().split('\n');
	return new Map(rows.map((row) => row.split(' ')).map(([word, times]) => [word, Number(times)]));
}

/**
 * The selection rule: each check returns what is wrong with an entry, or a
 * falsy value.
 * @param {{english: Set<string>, french: Set<string>, count: Map<string, number>}} lists Lists.
 * @returns {((trigger: string, rule: object, words: string[]) => string|false|undefined)[]} Checks.
 */
function selectionChecks({ english, french, count }) {
	const known = (word) => english.has(word) || count.has(word) || KNOWN_WORDS.has(word);
	const said = (word) => count.get(word) ?? 0;
	// The subtitle list cuts a contraction at its apostrophe, so it cannot rank one.
	const usual = (words) =>
		words.some((word) => word.includes("'")) ? Infinity : Math.min(...words.map(said));
	return [
		(_trigger, _rule, words) => !words.every(known) && 'its correction is no known word',
		(trigger) => english.has(trigger) && 'is an English word',
		(trigger, _rule, words) =>
			said(trigger) > usual(words) * RARER_THAN_CORRECTION &&
			'is as usual as its correction in the subtitles',
		(trigger) => french.has(trigger) && 'is a French word',
		(trigger, rule) =>
			!ALLOWED_CONFLICTS.has(trigger) &&
			rule.conflicts &&
			`is a word in ${rule.conflicts.join(', ')}`,
		(trigger) =>
			CONTRACTION_ENDINGS.some((ending) => english.has(trigger + ending)) && 'starts a contraction',
		(_trigger, rule) => (!rule.is_word || rule.auto_expand) && 'must wait for the end of a word',
		(_trigger, rule) => rule.is_case_sensitive && 'must keep the case typed'
	];
}

/**
 * Fails when the section changes a correct word.
 * @param {object} matcher Matcher holding the section alone.
 * @param {Record<string, Set<string>>} samples Name → correct words.
 */
function assertUnchanged(matcher, samples) {
	for (const [name, words] of Object.entries(samples)) {
		assert.ok(words.size > 1000, `${name}: ${words.size} distinct words`);
		const changed = [...words]
			.filter((word) => !SOURCE_MISSPELLINGS.has(word.toLowerCase()))
			.filter((word) => type(matcher, `${word} `) !== `${word} `);
		assert.deepEqual(changed, [], `${name}: a correct word is changed`);
	}
}

async function main() {
	const document = parse(fs.readFileSync(catalogueFile('english/autocorrection.toml'), 'utf8'));
	const rows = document[SECTION].flatMap(Object.entries);
	assert.ok(rows.length >= 2000, `the section holds ${rows.length} entries`);

	// 1/ The selection rule.
	const english = wordList('en').words;
	const french = frenchForms();
	const checks = selectionChecks({ english, french, count: subtitleCounts() });
	const offences = rows.flatMap(([trigger, rule]) =>
		checks
			.map((check) => check(trigger, rule, fold(rule.output).split(' ')))
			.filter(Boolean)
			.map((offence) => `${trigger} → ${rule.output}: ${offence}`)
	);
	assert.deepEqual(offences, []);

	// 2/ Correct text is left alone.
	const HotstringMatcher = await replay.matcherClass();
	const matcher = new HotstringMatcher(
		replay.load((id) => id === `english_autocorrection.${SECTION}`)
	);
	assertUnchanged(matcher, {
		'English dictionary': english,
		'French dictionary': french,
		'English texts': wordsOf('languages/english/original'),
		'French texts': wordsOf('languages/french/original'),
		code: wordsOf('common/code')
	});

	// 3/ The misspelling gives its word in the case typed, a longer word stays.
	const capital = (word) => word[0].toUpperCase() + word.slice(1);
	for (const [typed, expected] of EXAMPLES) {
		assert.equal(type(matcher, `${typed} `), `${expected} `);
		assert.equal(type(matcher, `${capital(typed)}, `), `${capital(expected)}, `);
	}
	assert.equal(type(matcher, 'RECIEVE '), 'RECEIVE ');
	assert.equal(type(matcher, 'febuary '), 'February ');
	assert.equal(type(matcher, 'recieve'), 'recieve', 'nothing changes before the word ends');
	assert.equal(type(matcher, 'adresse sandwich colour '), 'adresse sandwich colour ');

	console.log(
		`\x1b[32m[OK] ${rows.length} English misspellings; no change to correct English, ` +
			'French or code.\x1b[0m'
	);
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
