// tools/build/generators/build-english-roll-masks.cjs

/**
 * ==============================================================================
 * MODULE: English Words Under The Ergopti Rolls
 * DESCRIPTION:
 * Four rolls of the Ergopti layout change letters that some English words type
 * for themselves: `p'` gives « ct », and « ship's » came out as « shicts ».
 * Turning such a roll off would cost every French and English writer the roll,
 * so this writes the section `english_words` of the rolls pack instead
 * (maintainer, 2026-12-23: a targeted repair before turning a useful rule off).
 *
 * FEATURES & RATIONALE:
 * 1. A mask first: `hip'` types itself, because no French or English word holds
 *    « hict ». The roll never fires there, so nothing flickers or is undone. It
 *    is the shortest such ending, which covers « flagship's » and « Philip's »
 *    in one entry, and names no list ever held.
 * 2. A repair when the roll might be wanted: `op'` starts « octobre », so « op's »
 *    is put back once « octs » shows that no word goes on that way.
 * 3. Neither when the result is a word: « trap's » gives « tracts ». The gate
 *    names those (test-hotstring-english-words.cjs).
 *
 * USAGE:
 *     node build-english-roll-masks.cjs           write the section
 *     node build-english-roll-masks.cjs --check   fail when stale
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const wordLists = require('../../lib/hotstrings/hotstring-word-lists.cjs');
const repoPaths = require('../../lib/repo-paths.cjs');

const FILE = repoPaths.abs('layouts.registry', 'ergopti/hotstrings/rolls.toml');
const HEADER = '[[english_words]]\n';
// A shorter ending would also hide the roll in words no list holds.
const MIN_MASK = 3;

/** The rolls that meet English words: what is typed, and what it gives. */
const ROLLS = [
	["p'", 'ct'],
	["nt'", "n't"],
	['hc', 'wh'],
	['qa', 'qua'],
	['qi', 'qui']
];

/** The words the rolls exist for, and the English forms they meet. */
function readLexicon() {
	const english = wordLists.wordList('en');
	const french = wordLists.wordList('fr');
	const { endings, words } = english.forms;
	// The frequent words hold French ones too: those are not English to protect.
	const names = [...english.common]
		.filter(([word, frequency]) => frequency > (french.frequency.get(word) ?? 0))
		.map(([word]) => word);
	// « didnt » in subtitles, and « cant » and « wont » anywhere, are the contraction.
	const contractions = new Set(words.map((word) => word.replace("'", '')));
	const typed = [...english.dictionary, ...names, ...words].filter(
		(word) => !contractions.has(word) || words.includes(word)
	);
	return {
		real: `\n${[...english.dictionary, ...french.words, ...words].join('\n')}\n`,
		typed: [...typed, ...typed.flatMap((word) => endings.map((ending) => word + ending))]
	};
}

/**
 * The entries one roll needs.
 * @param {[string, string]} roll What is typed and what it gives.
 * @param {{real: string, typed: string[]}} lexicon Words, as readLexicon gives them.
 * @returns {{trigger: string, output: string, word: boolean}[]} Masks and repairs.
 */
function entriesOf([keys, output], { real, typed }) {
	const entries = new Map();
	const starts = new Map();
	for (const word of typed) {
		const at = word.indexOf(keys);
		if (at >= 0) starts.set(word, word.slice(0, at + keys.length));
	}
	const rolled = (text) => text.slice(0, -keys.length) + output;
	const maskOf = new Map();
	for (const start of new Set(starts.values())) {
		let mask = null;
		for (let length = MIN_MASK; !mask && length <= start.length; length += 1) {
			const ending = start.slice(-length);
			if (!real.includes(rolled(ending))) mask = { trigger: ending, word: false };
		}
		if (!mask && start.length >= MIN_MASK && !real.includes(`\n${rolled(start)}`))
			mask = { trigger: start, word: true };
		maskOf.set(start, mask);
	}
	for (const [word, start] of starts) {
		const mask = maskOf.get(start);
		const broken = rolled(start) + word.slice(start.length);
		if (mask) entries.set(mask.trigger, { ...mask, output: mask.trigger });
		else if (word.length > start.length && !real.includes(`\n${broken}`))
			entries.set(broken, { trigger: broken, output: word, word: true });
	}
	// A repair fires on its last letter, before a longer one could: « quatar's ».
	const sooner =
		({ trigger }) =>
		(other) =>
			other.word && other.trigger !== trigger && trigger.startsWith(other.trigger);
	const all = [...entries.values()];
	return all.filter((entry) => !entry.word || !all.some(sooner(entry)));
}

/** The section's entries, sorted as the catalogue formatter sorts them. */
function render() {
	const lexicon = readLexicon();
	const entries = ROLLS.flatMap((roll) => entriesOf(roll, lexicon));
	// `P'` is one capital, so in « CAP'S » the roll gives « Ct »: CACtS.
	const capitals = entries
		.filter(({ trigger, output }) => trigger !== output && output.includes("p'"))
		.map(({ trigger, output, word }) => ({
			trigger: trigger.toUpperCase().replace(/CTS$/, 'CtS'),
			output: output.toUpperCase(),
			word,
			strict: true
		}));
	// In the order of format_toml.py: caseless, the capitals after.
	const key = ({ trigger }) => trigger.toLowerCase();
	const ordered = [...entries, ...capitals].sort((a, b) =>
		key(a) < key(b) ? -1 : Number(key(a) > key(b))
	);
	const lines = ordered.map(
		({ trigger, output, word, strict = false }) =>
			`"${trigger}" = { output = "${output}", is_word = ${word}, auto_expand = true, is_case_sensitive = ${strict}, final_result = ${trigger === output}${strict ? ', is_case_sensitive_strict = true' : ''} }`
	);
	return `${lines.join('\n')}\n`;
}

/**
 * Writes the section, or checks it.
 * @param {{check: boolean}} options Mode.
 * @returns {boolean} Whether the file was current.
 */
function run({ check }) {
	const text = fs.readFileSync(FILE, 'utf8');
	const start = text.indexOf(HEADER);
	if (start < 0) throw new Error(`${FILE} has no ${HEADER.trim()} section.`);
	const from = start + HEADER.length;
	const blank = text.indexOf('\n\n', from - 1);
	const next = text.slice(0, from) + render() + (blank < 0 ? '' : text.slice(blank + 1));
	if (!check && next !== text) fs.writeFileSync(FILE, next, 'utf8');
	return next === text;
}

if (require.main === module) {
	const check = process.argv.includes('--check');
	if (!run({ check }) && check) {
		console.error('The english_words section is stale. Run this script without --check.');
		process.exit(1);
	}
}

module.exports = { ROLLS, run };
