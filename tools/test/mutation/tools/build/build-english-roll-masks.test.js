// tools/test/mutation/tools/build/build-english-roll-masks.test.js

/**
 * ==============================================================================
 * MODULE: English Words Under The Ergopti Rolls Behaviour Tests
 * DESCRIPTION:
 * The masks and repairs one roll needs, the lexicon they come from, the text
 * of the section, and how the pack file is written or checked, on small word
 * lists and an in-memory file.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import loader from './lib/tool-loader.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';

const { Exit, loadTool, memoryFs } = loader;
const TOOL = 'generators/build-english-roll-masks.cjs';
const FILE = repoPaths.abs('layouts.registry', 'ergopti/hotstrings/rolls.toml');
const CT = ["p'", 'ct'];

/** The word lists the tool asks for, by language. */
const LISTS = {
	en: {
		dictionary: new Set(['cap', 'cant', 'were', 'hcs']),
		common: new Map([
			['Bob', 5],
			['chat', 3],
			['thé', 2],
			['Zoe', 1],
			['zero', 0]
		]),
		forms: { endings: ["'s", "s'"], words: ["can't", "we're", 'were'] }
	},
	fr: {
		words: new Set(['acte', 'actschat', 'whsk']),
		frequency: new Map([
			['Bob', 4],
			['chat', 3],
			['thé', 9]
		])
	}
};

/**
 * The tool over a pack file and the word lists.
 * @param {object} [options] - loadTool's options, the file's text and the lists.
 * @returns {object} loadTool's result, with memory.
 */
function load({ text = '', lists = LISTS, memory = memoryFs({ [FILE]: text }), ...options } = {}) {
	const tool = loadTool(TOOL, {
		expose: ['readLexicon', 'entriesOf', 'render'],
		...options,
		stubs: {
			'node:fs': memory,
			'../../lib/hotstrings/hotstring-word-lists.cjs': { wordList: (language) => lists[language] }
		}
	});
	return { ...tool, memory };
}

/** The entries of one roll over real words and typed ones. */
const entriesOf = (roll, real, typed) =>
	load().internals.entriesOf(roll, { real: `\n${real.join('\n')}\n`, typed });
const mask = (trigger, word = false) => ({ trigger, word, output: trigger });
const repair = (trigger, output) => ({ trigger, output, word: true });

test('the rolls are those of the pack that meet English words', () => {
	assert.deepEqual(load().exports.ROLLS, [
		["p'", 'ct'],
		["nt'", "n't"],
		['hc', 'wh'],
		['qa', 'qua'],
		['qi', 'qui']
	]);
});

test('the shortest ending no word holds rolled is the mask, once for its words', () => {
	assert.deepEqual(entriesOf(CT, ['fact'], ["flagship's", "ship's", 'ship']), [mask("ip'")]);
	// « ict » is in a word, « hict » in none.
	assert.deepEqual(entriesOf(CT, ['edict'], ["ship's", "ship'll"]), [mask("hip'")]);
	// The whole start is the last ending tried.
	assert.deepEqual(entriesOf(CT, ['edicts', 'whict'], ["ship's"]), [mask("ship'")]);
	assert.deepEqual(entriesOf(CT, [], ["ap'"]), [mask("ap'")]);
});

test('a start found only inside words is masked at the word start', () => {
	assert.deepEqual(entriesOf(CT, ['fact'], ["ap's"]), [mask("ap'", true)]);
	assert.deepEqual(entriesOf(CT, ['act'], ["ap's"]), [repair('acts', "ap's")]);
});

test('a start shorter than a mask is repaired, never masked', () => {
	assert.deepEqual(entriesOf(['hc', 'wh'], [], ['hcx', 'ahcx']), [
		repair('whx', 'hcx'),
		mask('ahc')
	]);
	assert.deepEqual(entriesOf(CT, [], ["p'"]), []);
	assert.deepEqual(entriesOf(['hc', 'wh'], [], ['hc']), [], 'the start alone goes on nowhere');
});

test('a word whose rolled text is a word, or its beginning, is left out', () => {
	assert.deepEqual(entriesOf(CT, ['tract', 'tracts'], ["trap's"]), []);
	assert.deepEqual(entriesOf(CT, ['octobre', 'octsa'], ["op's", "op'm"]), [repair('octm', "op'm")]);
	// Only the text from a word's start counts.
	assert.deepEqual(entriesOf(CT, ['octobre', 'docts'], ["op's"]), [repair('octs', "op's")]);
});

test('the first roll of a word is the one that fires', () => {
	assert.deepEqual(entriesOf(CT, ['octobre'], ["op'p's"]), [repair("octp's", "op'p's")]);
	assert.deepEqual(entriesOf(CT, [], ['ship', 'sip']), []);
});

test('a repair behind a sooner one never fires and is dropped', () => {
	assert.deepEqual(entriesOf(CT, ['octobre'], ["op'sy", "op's", "op'm"]), [
		repair('octs', "op's"),
		repair('octm', "op'm")
	]);
	// A mask at a word start is dropped the same way; one inside words is not.
	assert.deepEqual(entriesOf(CT, ['actsct'], ["p's", "ctsp'"]), [repair('cts', "p's")]);
	assert.deepEqual(entriesOf(CT, ['btsct'], ["p's", "ctsp'"]), [
		repair('cts', "p's"),
		mask("ctsp'")
	]);
	// A mask inside words comes before no repair.
	assert.deepEqual(entriesOf(['ab', 'xab'], [], ['xab', 'abz']), [
		mask('xab'),
		repair('xabz', 'abz')
	]);
});

test('the lexicon holds the English words, more English than French names, and endings', () => {
	const { real, typed } = load().internals.readLexicon();
	assert.equal(real, "\ncap\ncant\nwere\nhcs\nacte\nactschat\nwhsk\ncan't\nwe're\nwere\n");
	const words = ['cap', 'were', 'hcs', 'Bob', 'Zoe', "can't", "we're", 'were'];
	assert.deepEqual(typed, [...words, ...words.flatMap((word) => [`${word}'s`, `${word}s'`])]);
});

const line = (trigger, output, word, strict = false) =>
	`"${trigger}" = { output = "${output}", is_word = ${word}, auto_expand = true, is_case_sensitive = ${strict}, final_result = ${trigger === output}${strict ? ', is_case_sensitive_strict = true' : ''} }\n`;
// Each roll's typed form, once masked, once repaired, once with its capital.
const SMALL = {
	en: {
		dictionary: new Set(['op', 'hip', 'actsp', 'hcs', 'qat']),
		common: new Map(),
		forms: { endings: ["'s"], words: ["can't"] }
	},
	fr: { words: new Set(['octobre', 'edict', 'actsct']), frequency: new Map() }
};
const SECTION = [
	line('actscts', "actsp's", true),
	line('ACTSCtS', "ACTSP'S", true, true),
	line("hip'", "hip'", false),
	line('octs', "op's", true),
	line('OCtS', "OP'S", true, true),
	line('quat', 'qat', true),
	line('whs', 'hcs', true)
].join('');
const HEADER = '[[english_words]]\n';

test('the section is sorted caseless, each repair before its capitals', () => {
	assert.equal(load({ lists: SMALL }).internals.render(), SECTION);
});

test('a run writes the section between the others, and only when it differs', () => {
	const stale = `before\n\n${HEADER}old\nolder\n\nafter\n\nlast\n`;
	const current = `before\n\n${HEADER}${SECTION}\nafter\n\nlast\n`;
	const { exports, memory } = load({ lists: SMALL, text: stale });
	assert.equal(exports.run({ check: true }), false);
	assert.deepEqual(memory.written, []);
	assert.equal(exports.run({ check: false }), false);
	assert.equal(memory.store.get(FILE), current);
	assert.deepEqual([memory.written, memory.encodings], [[FILE], ['utf8']]);
	assert.equal(exports.run({ check: false }), true);
	assert.equal(exports.run({ check: true }), true);
	assert.equal(memory.written.length, 1);
});

test('the section may be first, last or empty, but not missing', () => {
	const after = (text) => {
		const { exports, memory } = load({ lists: SMALL, text });
		exports.run({ check: false });
		return memory.store.get(FILE);
	};
	assert.equal(after(`${HEADER}old\n`), HEADER + SECTION);
	assert.equal(after(`${HEADER}\n[[next]]\n`), `${HEADER}${SECTION}\n[[next]]\n`);
	assert.throws(() => after('[[other]]\n'), {
		message: `${FILE} has no [[english_words]] section.`
	});
});

test('the command writes, and --check fails on a stale section only', () => {
	const command = (text, argv, main = true) => load({ lists: SMALL, text, argv, main });
	const stale = `${HEADER}old\n`;
	const current = HEADER + SECTION;
	assert.deepEqual(command(stale, []).memory.written, [FILE]);
	const checked = command(current, ['--check']);
	assert.deepEqual([checked.memory.written, checked.err], [[], []]);
	assert.throws(
		() => command(stale, ['--check']),
		(error) => {
			assert.ok(error instanceof Exit);
			assert.equal(error.code, 1);
			assert.deepEqual(error.err, [
				'The english_words section is stale. Run this script without --check.'
			]);
			return true;
		}
	);
	assert.deepEqual(command(stale, [], false).memory.written, []);
});

test('--check never writes, not even a stale section', () => {
	const memory = memoryFs({ [FILE]: `${HEADER}old\n` });
	assert.throws(() => load({ lists: SMALL, memory, argv: ['--check'], main: true }), Exit);
	assert.deepEqual(memory.written, []);
});
