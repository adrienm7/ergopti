// tools/test/lib/mutation-longer-hotstring.cjs

/**
 * ==============================================================================
 * MODULE: Mutation Harness, The Longer Hotstring
 * DESCRIPTION:
 * The tests test-mutation-targets.cjs runs on the Studio's expander
 * (forward_typing.js) for a longer hotstring that takes back what a shorter one
 * wrote: the shared collision corpus, when the letters are kept, the words to
 * protect, the undo, and the planner that goes back on a shorter one.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');

/** The shared corpus, and when the letters are kept. */
function register_letter_tests({ test, typing, build, tiers, sharedRel }) {
	const { word, auto, caseSensitive: cased, strict } = typing.FLAGS;

	test('replays the shared collision corpus, a longer hotstring over a shorter one included', () => {
		const corpus = JSON.parse(
			fs.readFileSync(sharedRel('tests/corpus/hotstrings/collision_priority_vectors.json'), 'utf8')
		);
		let replayed = 0;
		for (const v of corpus.vectors) {
			// No model here of an unknown start, a Backspace on a letter, or an action.
			if (v.start_unknown || v.typed.includes('\b') || v.rules.some((rule) => rule.action))
				continue;
			const own = v.rules.map((rule) => ({
				trigger: rule.trigger,
				output: rule.replacement,
				is_word: rule.word_start,
				auto_expand: rule.auto,
				is_case_sensitive: rule.case_sensitive === true,
				is_case_sensitive_strict: rule.case_sensitive === true,
				final_result: rule.final_result === true,
				priority: rule.priority
			}));
			const reg = typing.compile(typing.personalMappings(own, tiers), {
				terminators: [{ chars: [' ', '\t', '\n'], consume: false }],
				cascadeMaxArrows: v.max_arrows
			});
			assert.equal(typing.expand(v.typed, reg), v.expect_screen, v.id);
			replayed += 1;
		}
		assert.ok(replayed > 60, 'the corpus is replayed');
	});

	test('keeps the letters only while a longer hotstring can complete on them', () => {
		// « def » takes « de » back only when the record of « ab » is gone.
		const after = (longer, keys) =>
			typing.expand(
				keys,
				build([['ab', 'S', auto], longer, ['de', 'D', auto | strict], ['def', 'F', auto | strict]])
			);
		assert.equal(after(['abxyzw', 'L', auto], 'abdef'), 'SF');
		assert.equal(after(['Abdexx', 'L', auto | strict], 'abdef'), 'SF');
		assert.equal(after(['Abdexx', 'L', auto | cased], 'abdef'), 'SDf');
		assert.equal(after(['Abxexx', 'L', auto | cased], 'abdef'), 'SF');
		assert.equal(after(['abdexx', 'L', auto | word], 'qabdef'), 'qSF');
		assert.equal(after(['abdexx', 'L', auto | word], 'abdef'), 'SDf');
		assert.equal(after(['abdexx', 'L', auto | word], ' abdef'), ' SDf');
		assert.equal(after(['qabdexx', 'L', auto], 'abdef'), 'SF');
		assert.equal(after(['qABdexx', 'L', auto | cased], 'abdef'), 'SF');
		assert.equal(after(['qabdexx', 'L', auto], 'qabdef'), 'qSDf');
		assert.equal(after(['xabyab', 'L', auto], 'abdef'), 'SF');
	});

	test('forgets the letters that no longer fit the buffer', () => {
		const middle = 'x'.repeat(254);
		const rules = (length) => [
			['ab', 'S', auto],
			['ab' + 'x'.repeat(length - 2) + 'c', 'L', auto]
		];
		assert.equal(typing.expand('ab' + middle.slice(1) + 'c', build(rules(255))), 'L');
		assert.equal(typing.expand('ab' + middle + 'c', build(rules(256))), 'S' + middle + 'c');
	});
}

/** The words to protect and the undo. */
function register_edit_tests({ test, typing, build }) {
	const { auto, strict, final } = typing.FLAGS;

	test('undoes a longer hotstring to the letters typed, and one that gave them back too', () => {
		const rules = build([
			['ab', 'S', auto],
			['abc', 'L', auto],
			['abd', 'abd', auto]
		]);
		assert.equal(typing.expand('xabc', rules, [3]), 'xabc');
		assert.equal(typing.expand('xabd', rules, [3]), 'xabd');
		assert.equal(typing.expand('xabcab', rules, [3]), 'xabcS');
	});

	test('settles the words to protect beside a longer hotstring', () => {
		const three = { cascadeMaxArrows: 3 };
		// A mask ends the keystroke: nothing chains on it, taken back or not.
		const chained = [
			['abc', 'abc', auto],
			['bc', 'Z', auto]
		];
		assert.equal(typing.expand('abc', build(chained, three)), 'abc');
		assert.equal(typing.expand('abc', build([['ab', 'S', auto], ...chained], three)), 'abc');
		// Only an immediate final one claims its text, for one key.
		const once = { terminators: [{ chars: [' '], consume: false }] };
		assert.equal(
			typing.expand(
				'ab  ',
				build(
					[
						['ab', 'ab', final],
						['b ', 'Z', 0]
					],
					once
				)
			),
			'aZ '
		);
		assert.equal(
			typing.expand(
				'ab ',
				build(
					[
						['ab', 'ab', auto],
						['b', 'Z', 0]
					],
					once
				)
			),
			'aZ '
		);
		const claimed = [
			['ab', 'S', auto],
			['Sc', 'Sc', auto | strict | final],
			['abcd', 'L', auto],
			['L', 'W', strict]
		];
		assert.equal(typing.expand('abcd ', build(claimed, once)), 'W ');
	});

	test('keeps no letters for a trigger of the same length', () => {
		const once = { terminators: [{ chars: [' '], consume: false }] };
		const twins = [
			['ab', 'now', auto],
			['ab', 'end', 0, 1]
		];
		assert.equal(typing.expand('ab ', build(twins, once)), 'now ');
	});
}

/** The start of the text, the script's loading and the planner. */
function register_planner_tests({ test, typing, build, sharedRel }) {
	const { word, auto, strict, final } = typing.FLAGS;

	test('takes back a text that begins after a final one', () => {
		const rules = [
			['q', 'Q', auto | final],
			['ab', 'S', auto],
			['xSd', 'T', auto | strict],
			['abde', 'L', auto]
		];
		assert.equal(typing.expand('qxabde', build(rules)), 'QxL');
		// A failed trial puts the text back even where a final hotstring moved the start.
		const reg = build([
			['ab', 'short text', auto | final],
			['abc', 'LONG', auto],
			['cq', 'zzz', auto]
		]);
		const text = 'short textzzz';
		const out = typing.toTyped(text, reg);
		assert.equal(typing.expand(out.typed, reg, out.undos), text);
		assert.equal(out.typed, 'abzzz');
	});

	test('loads the expander as a classic script where there is no module', () => {
		const source = fs.readFileSync(
			sharedRel('ui/layout_analysis/shortcut_typing/forward_typing.js'),
			'utf8'
		);
		assert.doesNotThrow(() => new Function(source)());
		const scope = {};
		vm.createContext(scope);
		vm.runInContext('var module = {};', scope);
		vm.runInContext(source, scope);
		assert.equal(typeof vm.runInContext('LAYOUT_FORWARD_TYPING.typeChar', scope), 'function');
		assert.equal(vm.runInContext('Object.keys(module).length', scope), 0);
	});

	test('goes back on a shorter hotstring that a longer one would take back', () => {
		const rules = [
			['ab', 'short text', auto],
			['abc', 'LONG', auto],
			['w', 'a word', auto | word]
		];
		const text = 'a word, short textc, short text, a word';
		const reg = build(rules);
		const out = typing.toTyped(text, reg);
		assert.equal(out.typed, 'w, short textc, ab, w');
		assert.deepEqual(
			out.report.triggers.map((use) => [use.trigger, use.count]),
			[
				['w', 2],
				['ab', 1]
			]
		);
		assert.equal(typing.expand(out.typed, reg, out.undos), text);
		// Two replacements typed before the letter that would take the first back.
		const two = build([
			['ab', 'short text', auto],
			['q', 'xyz', auto],
			['abqc', 'LONG', auto]
		]);
		const both = 'short textxyzc';
		const typed = typing.toTyped(both, two);
		assert.equal(typing.expand(typed.typed, two, typed.undos), both);
		assert.equal(typed.typed, 'short textqc');
	});
}

/**
 * Registers the tests in the harness's current suite.
 * @param {object} harness - { test, typing: the module under test, build: its
 *   registry of [trigger, output, flags, priority] entries, tiers, sharedRel }.
 */
function register_longer_hotstring_tests(harness) {
	register_letter_tests(harness);
	register_edit_tests(harness);
	register_planner_tests(harness);
}

module.exports = { register_longer_hotstring_tests };
