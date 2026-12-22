// tools/test/test-hotstring-forgotten-accents.cjs

/**
 * ==============================================================================
 * MODULE: Forgotten Accents Are Repaired Without Breaking Correct Text
 * DESCRIPTION:
 * French autocorrection section `forgotten_accents` puts back é, è, à and ç on
 * a word typed without them (maintainer request of 2026-12-22). This gate holds
 * its selection rule and its two measures on the shipped data:
 *   - every trigger is no French word and no English word, and its output is the
 *     only usual accented reading of it;
 *   - typed through the engine, the section changes NOTHING in correct French,
 *     English or source code;
 *   - it repairs a floor share of the accented words of a French text typed
 *     without its accents.
 * A word shared with English or Portuguese belongs to the separate section
 * `forgotten_accents_shared`, which the recommended set leaves off.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { parse } = require('smol-toml');
const repoPaths = require('../lib/repo-paths.cjs');
const { CATALOGUE, load, type, matcherClass } = require('../lib/hotstring-web-replay.cjs');

const ROOT = repoPaths.REPO_ROOT;
const CORPUS = path.join(repoPaths.abs('corpus'), 'catalog');
const DICTIONARY = path.join(ROOT, 'apps/ergoptia/_shared/dictionary/data/dictionaries/fr.txt');
const ON = 'forgotten_accents';
const SHARED = 'forgotten_accents_shared';
// A second accented reading is ignored when it is this much rarer (Zipf times
// ten, so 15 is thirty times): Lexique lists typos such as « aprés ».
const DOMINANCE = 15;
// Accents the corpus texts themselves leave out (capitals such as « Etat », and
// typos): the section repairs them. Any other change to a French sample is a
// wrong correction, and a new omission is added here after reading it.
const SOURCE_OMISSIONS = new Set([
	'academie',
	'apres',
	'armee',
	'communaute',
	'considerer',
	'developpement',
	'ecole',
	'economie',
	'ecoutez',
	'egalement',
	'eglise',
	'energie',
	'epoux',
	'etaient',
	'etais',
	'etait',
	'etant',
	'etat',
	'etats',
	'ete',
	'eteignez',
	'eteins',
	'etions',
	'etoile',
	'etrange',
	'etrangers',
	'francaise',
	'humanite',
	'independance',
	'legitime',
	'memoire',
	'particulierement',
	'phenomene',
	'refugies',
	'serie',
	'speciaux'
]);
// Names and brands a sample may hold, which no rule may rewrite.
const NAMES = 'NES Peres Societe Generale Depeche';
// The measured share is 24.8 %; « à », the commonest, stays typed by hand.
const COVERAGE_FLOOR = 0.24;

const strip = (text) => text.normalize('NFD').replace(/\p{Mn}/gu, '');
const read = (...parts) => fs.readFileSync(path.join(CORPUS, ...parts), 'utf8');

/**
 * Lexique's word forms and the Zipf value of the frequent ones.
 * @returns {{forms: Set<string>, readings: Map<string, string[]>, zipf: Map<string, number>}}
 */
function frenchLexicon() {
	const lines = fs.readFileSync(DICTIONARY, 'utf8').split('\n');
	const frequent = lines.indexOf('@frequent');
	const lexicon = lines.indexOf('@lexicon');
	const zipf = new Map();
	for (const line of lines.slice(frequent + 1, lexicon)) {
		const [value, words] = line.split('\t');
		for (const word of words.split(' ')) zipf.set(word, Number(value));
	}
	const forms = new Set();
	const readings = new Map();
	for (const line of lines.slice(lexicon + 1, lines.indexOf('@accents'))) {
		for (const word of line.split('\t')[1].split(' ')) {
			forms.add(word);
			const key = strip(word);
			if (!readings.has(key)) readings.set(key, []);
			readings.get(key).push(word);
		}
	}
	return { forms, readings, zipf };
}

/**
 * Every English word the two repository lists know, names included.
 * @returns {Set<string>} Lowercase words.
 */
function englishWords() {
	const words = new Set();
	const dicts = path.join(ROOT, 'tools/data/wordlists/en_12dicts_2of12inf.txt');
	for (const line of fs.readFileSync(dicts, 'utf8').split('\n'))
		words.add(
			line
				.trim()
				.replace(/[%!+]+$/, '')
				.toLowerCase()
		);
	const subtitles = read('languages/english/frequency/opensubtitles_2018/en_50k.txt');
	for (const line of subtitles.split('\n')) words.add(line.split(' ')[0]);
	return words;
}

/**
 * The distinct words of some texts, as typed.
 * @param {string[]} texts Texts.
 * @returns {Set<string>} Words.
 */
function wordsOf(texts) {
	const words = new Set();
	for (const text of texts)
		for (const word of text.match(/[\p{L}\p{N}_]+/gu) ?? []) words.add(word);
	return words;
}

/**
 * The texts of one corpus folder.
 * @param {string} folder Folder under the corpus catalog.
 * @returns {string[]} Contents.
 */
function textsOf(folder) {
	const names = fs.readdirSync(path.join(CORPUS, folder));
	assert.ok(names.length > 0, `${folder} holds samples`);
	return names.map((name) => read(folder, name));
}

async function main() {
	const HotstringMatcher = await matcherClass();
	const file = path.join(CATALOGUE, 'french', 'autocorrection.toml');
	const document = parse(fs.readFileSync(file, 'utf8'));
	const rows = (section) => document[section].flatMap((block) => Object.entries(block));
	const on = rows(ON);
	const shared = rows(SHARED);
	assert.ok(on.length >= 900, `the section holds ${on.length} entries`);
	assert.ok(shared.length > 0, 'the shared-word section holds entries');

	// 1/ The selection rule.
	const french = frenchLexicon();
	const english = englishWords();
	const offences = [];
	for (const [trigger, rule] of [...on, ...shared]) {
		if (strip(rule.output) !== trigger) offences.push(`${trigger}: not ${rule.output} unaccented`);
		if (french.forms.has(trigger)) offences.push(`${trigger}: is a French word`);
		const rivals = french.readings
			.get(trigger)
			.filter((word) => word !== rule.output)
			.filter(
				(word) => (french.zipf.get(rule.output) ?? 0) - (french.zipf.get(word) ?? 0) < DOMINANCE
			);
		if (rivals.length) offences.push(`${trigger}: also reads ${rivals.join(', ')}`);
	}
	for (const [trigger, rule] of on)
		if (english.has(trigger) || rule.conflicts?.includes('en'))
			offences.push(`${trigger}: is an English word, it belongs to ${SHARED}`);
	assert.deepEqual(offences, []);

	// 2/ Correct text is left alone.
	const matcher = new HotstringMatcher(load((id) => id === `french_autocorrection.${ON}`));
	const samples = {
		French: textsOf('languages/french/original'),
		English: textsOf('languages/english/original'),
		code: textsOf('common/code')
	};
	for (const [name, texts] of Object.entries(samples)) {
		const words = wordsOf(texts);
		assert.ok(words.size > 1000, `${name}: ${words.size} distinct words`);
		const changed = [...words].filter(
			(word) =>
				type(matcher, `${word} `) !== `${word} ` &&
				!(name === 'French' && SOURCE_OMISSIONS.has(word.toLowerCase()))
		);
		assert.deepEqual(changed, [], `${name} text is changed`);
	}

	assert.equal(type(matcher, `${NAMES} `), `${NAMES} `);

	// 3/ The share of forgotten accents it repairs.
	const text = read('languages/french/original/wikipedia_fr_20_articles.txt');
	const accented = (text.match(/\p{L}+/gu) ?? []).filter((word) => strip(word) !== word);
	const results = new Map();
	for (const word of accented)
		if (!results.has(word)) results.set(word, type(matcher, `${strip(word)} `) === `${word} `);
	const share = accented.filter((word) => results.get(word)).length / accented.length;
	assert.ok(share >= COVERAGE_FLOOR, `repairs ${(share * 100).toFixed(1)} %`);

	// 4/ Casing follows the typed word, and « apres » gives « après », not « âpres ».
	assert.equal(type(matcher, 'apres Apres APRES '), 'après Après APRÈS ');

	console.log(
		`\x1b[32m[OK] ${on.length} + ${shared.length} forgotten-accent entries; ` +
			`${(share * 100).toFixed(1)} % of ${accented.length} accented words repaired, ` +
			'no change to correct French, English or code.\x1b[0m'
	);
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
