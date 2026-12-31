// tools/test/test-hotstring-english-words.cjs

/**
 * ==============================================================================
 * MODULE: Recommended Hotstrings Leave English Alone
 * DESCRIPTION:
 * Everybody writes some English, whatever their language and layout, so the
 * recommended settings protect it (maintainer, 2026-12-23): English is one of
 * the languages also typed (hotstrings.typed_languages), and the drivers skip
 * every entry tagged with it. This gate types English through the shipped
 * engine, once per language pack with the neutral and layout packs beside it,
 * then with all of them together, the recommended sections on:
 *   - every dictionary word, its capital, its possessives and the contractions,
 *     before a space, a new line and each closing punctuation mark;
 *   - whole English books and sentences, for what follows one another.
 * No text may change, but for the spellings the register of the word lists
 * declares right in English as well (Google, SSH), each with its reason, and the
 * typographic apostrophe and ellipsis.
 *
 * The Ergopti rolls stay on: masks and repairs keep the English words they meet
 * (build-english-roll-masks.cjs), but for COLLISIONS, where the roll
 * gives a word. This gate also types the French and English words through those
 * rolls, to prove that no mask takes a roll away.
 *
 * Single quotation marks are typed as double ones: `,'` gives « j' » on
 * Ergopti, a quoting style and not a word. The letters of « P's and Q's » are
 * left out as well: they alone would cost French writers `q'` → « qu' ».
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { parse } = require('smol-toml');
const repoPaths = require('../lib/repo-paths.cjs');
const Replay = require('../lib/hotstrings/hotstring-web-replay.cjs');
const tagger = require('../build/generators/tag-hotstring-conflicts.cjs');
const wordLists = require('../lib/hotstrings/hotstring-word-lists.cjs');
const rollMasks = require('../build/generators/build-english-roll-masks.cjs');

const LANGUAGE = 'en';
const TEXTS = repoPaths.abs('corpus', 'catalog/languages/english/original');
// Don Quixote and the Wikipedia articles hold too many Spanish and French names.
const ENGLISH_TEXTS = [
	'tatoeba_eng_30k.tsv',
	'austen_pride_and_prejudice.txt',
	'carroll_alice_in_wonderland.txt',
	'doyle_adventures_of_sherlock_holmes.txt'
];
// Names no dictionary holds, that a French correction or a layout roll would change.
const NAMES = [
	'Israel',
	'Haiti',
	'Taiwan',
	'Dubai',
	'Jerome',
	'Joel',
	'Iraqi',
	'Iraqis',
	'Qatar',
	'xlsx'
];

// The possessives a roll turns into a word: « trap's » gives « tracts ».
const COLLISIONS = ["cant's", "pap's", "reap's", "strip's", "tap's", "trap's", "wont's"];

/** The languages the recommended set says are typed too. */
function recommendedLanguages() {
	const file = repoPaths.abs('ergoptia.shared', 'settings/data/features/manifest.toml');
	const rows = parse(fs.readFileSync(file, 'utf8')).features.hotstrings;
	return rows.find((row) => row.id === 'typed_languages').recommended;
}

/** The recommended rules as {trigger, rule, section, language}, in catalogue order. */
function recommendedRules() {
	const on = tagger.recommendedSections();
	return tagger.catalogueFiles().flatMap(({ file, language, group }) => {
		const document = parse(fs.readFileSync(file, 'utf8'));
		return (document._meta.sections_order ?? [])
			.filter((section) => on.has(`${group}.${section}`))
			.flatMap((section) =>
				(document[section] ?? [])
					.flatMap((block) => Object.entries(block))
					.map(([trigger, rule]) => ({ trigger, rule, section, language }))
			);
	});
}

/** What is typed, one line each: words with what surrounds them, then texts. */
function englishLines(list) {
	const { endings, punctuation, words: contractions } = list.forms;
	const capital = (word) => word[0].toUpperCase() + word.slice(1);
	const lines = [];
	const add = (word) => lines.push(`${word} `, `${capital(word)}\n`, `${word.toUpperCase()} `);
	// A lone apostrophe marks the owners: parents', never ship'.
	const owns = (word, ending) => ending !== "'" || word.endsWith('s');
	for (const word of [...list.dictionary, ...contractions, ...NAMES]) add(word);
	for (const word of list.dictionary)
		for (const ending of endings.filter((one) => owns(word, one))) {
			add(word + ending);
			lines.push(`${word}${ending}, `);
		}
	// Layouts give either apostrophe.
	for (const line of [...lines]) if (line.includes("'")) lines.push(line.replaceAll("'", '’'));
	for (const word of [...list.common.keys()].filter((common) => list.dictionary.has(common)))
		for (const mark of punctuation) lines.push(`${word}${mark} `);
	for (const file of ENGLISH_TEXTS)
		for (const line of fs.readFileSync(path.join(TEXTS, file), 'utf8').split(/\r?\n/)) {
			const sentence = (file.endsWith('.tsv') ? (line.split('\t')[1] ?? '') : line)
				.replace(/[’‘]/g, "'")
				.replace(/[“”]/g, '"')
				.replace(/_/g, '')
				.replace(/([,.!?;:-])'/g, '$1"')
				.replace("P's and Q's", 'Ps and Qs');
			if (sentence) lines.push(`${sentence}\n`);
		}
	return lines;
}

/** Text with the typographic apostrophe and ellipsis read as typed. */
const plain = (text) => text.replaceAll('’', "'").replaceAll('…', '...');

async function main() {
	assert.ok(
		recommendedLanguages().includes(LANGUAGE),
		'the recommended set chooses English (maintainer, 2026-12-23)'
	);
	const Matcher = await Replay.matcherClass();
	const list = wordLists.wordList(LANGUAGE);
	const right = new RegExp(`\\b(?:${Object.keys(list.forms.same_word).join('|')})\\b`, 'gi');
	const same = (text) => plain(text).replace(right, (word) => word.toLowerCase());
	const lines = englishLines(list);
	assert.ok(lines.length > 400000, `${lines.length} English lines typed`);
	const changedBy = (rules) => {
		const matcher = new Matcher(rules.map((one) => Replay.hotstringOf(one.trigger, one.rule)));
		return lines
			.map((line) => [line, Replay.type(matcher, line)])
			.filter(([line, typed]) => same(typed) !== same(line))
			.map(([line, typed]) => `${line.trim()} → ${typed.trim()}`);
	};

	const rules = recommendedRules();
	const isTagged = ({ rule }) => rule.conflicts?.includes(LANGUAGE) === true;
	const languages = [...new Set(rules.map((one) => one.language))].filter((one) => one !== null);
	const sets = languages.map((language) => [
		language,
		rules.filter((one) => one.language === null || one.language === language)
	]);
	if (languages.length > 1) sets.push(['all languages', rules]);
	for (const [name, set] of sets) {
		const collides = (text) => COLLISIONS.some((word) => text.toLowerCase().startsWith(word));
		const changed = changedBy(set.filter((one) => !isTagged(one))).filter(
			(text) => !collides(text)
		);
		assert.deepEqual(changed.slice(0, 400), [], `${name}: ${changed.length} English texts change`);
		console.log(
			`[OK] ${name}: ${lines.length} English lines stay as typed; ` +
				`${set.filter(isTagged).length} of ${set.length} recommended rules are off for English.`
		);
	}

	// The probe can fail: the same lines, without the choice or the masks, change.
	const isMask = ({ section }) => section === 'english_words';
	const unprotected = changedBy(rules.filter((one) => !isMask(one))).join('\n');
	for (const sample of ['theatre → théâtre', 'ram → RAM', "ship's → shicts", 'Israel → Israël'])
		assert.ok(unprotected.includes(sample), `without the choice: ${sample}`);
	for (const word of COLLISIONS) assert.ok(unprotected.includes(`${word} → `), `${word} collides`);

	assert.ok(rollMasks.run({ check: true }), 'run build-english-roll-masks.cjs');
	const kept = rules.filter((one) => !isTagged(one));
	const [withMasks, without] = [kept, kept.filter((one) => !isMask(one))].map(
		(set) => new Matcher(set.map((one) => Replay.hotstringOf(one.trigger, one.rule)))
	);
	let rolled = 0;
	for (const word of new Set([
		...list.dictionary,
		...list.forms.words,
		...wordLists.wordList('fr').words
	]))
		for (const [keys, output] of rollMasks.ROLLS) {
			if (!word.includes(output)) continue;
			const typed = `${word.replaceAll(output, keys)} `;
			rolled += 1;
			assert.equal(
				Replay.type(withMasks, typed),
				Replay.type(without, typed),
				`a mask stops ${typed}`
			);
		}
	assert.ok(rolled > 4000, `${rolled} words typed through a roll`);
	console.log(`[OK] ${rolled} French and English words still come out of the Ergopti rolls.`);
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
