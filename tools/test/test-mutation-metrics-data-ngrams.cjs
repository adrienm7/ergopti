// tools/test/test-mutation-metrics-data-ngrams.cjs

/**
 * ==============================================================================
 * MODULE: Typing Metrics N-Gram Merging
 * DESCRIPTION:
 * Feeds stored n-gram dictionaries to the real page and reads the rows it
 * counts: case grouping, control keys, spaces, sources and corrections.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { typingPage, item } = require('./support/metrics-data-page.cjs');

let passed = 0;
let failed = 0;

function test(name, callback) {
	try {
		callback();
		passed++;
		console.log(`ok ${name}`);
	} catch (error) {
		failed++;
		console.error(`FAIL ${name}: ${error.message}`);
	}
}

const page = typingPage();

/** Merges one stored dictionary with the given choices and returns plain rows. */
function merged(source, options = {}) {
	const {
		tab = 'c',
		sensitive = false,
		spaces = true,
		hs = true,
		llm = true,
		manual = true,
		into = {}
	} = options;
	page.context.merge_dict(into, source, sensitive, spaces, hs, llm, manual, tab);
	return JSON.parse(JSON.stringify(into));
}

const counts = (rows) =>
	Object.fromEntries(Object.entries(rows).map(([key, row]) => [key, row.count]));

test('letters typed in either case count as one row unless case matters', () => {
	const source = { E: item(2), e: item(3) };
	assert.deepEqual(counts(merged(source)), { e: 5 });
	assert.deepEqual(counts(merged(source, { sensitive: true })), { E: 2, e: 3 });
});

test('accented letters group with their small form in every table', () => {
	for (const tab of ['c', 'bg', 'tg', 'qg', 'pg', 'hx', 'hp', 'w', 'sc']) {
		assert.deepEqual(counts(merged({ É: item(1) }, { tab })), { é: 1 }, tab);
	}
});

test('a capital that lowercases to two characters keeps its own spelling in a sequence', () => {
	// « İ » lowercases to « i » and a combining dot: that would invent a keystroke.
	for (const tab of ['c', 'bg', 'tg', 'qg', 'pg', 'hx', 'hp']) {
		assert.deepEqual(counts(merged({ İÉ: item(1) }, { tab })), { İé: 1 }, tab);
	}
	// Words and shortcuts are text, not keystrokes: they follow plain lowercase.
	assert.deepEqual(counts(merged({ İÉ: item(1) }, { tab: 'w' })), { i̇é: 1 });
	assert.deepEqual(counts(merged({ İÉ: item(1) }, { tab: 'sc' })), { i̇é: 1 });
});

test('the final Greek sigma keeps its word form beside a two-character capital', () => {
	assert.deepEqual(counts(merged({ İΟΔΟΣ: item(1) }, { tab: 'bg' })), { İοδος: 1 });
	assert.deepEqual(counts(merged({ ΟΔΟΣİ: item(1) }, { tab: 'bg' })), { οδοσİ: 1 });
});

test('a sequence already in small letters is left exactly as stored', () => {
	assert.deepEqual(counts(merged({ é‿x: item(1) }, { tab: 'bg' })), { é‿x: 1 });
});

test('control characters read as their key markers', () => {
	const source = {
		'\x08\x08': item(1),
		'a\x09b\x09': item(2),
		'\x0A': item(3),
		'\x0D': item(4),
		'\x1B\x1B': item(5),
		'x\x1Ey\x1E': item(6)
	};
	assert.deepEqual(counts(merged(source)), {
		'[BS][BS]': 1,
		'a[TAB]b[TAB]': 2,
		'[ENTER]': 7,
		'[ESC][ESC]': 5,
		'x y ': 6
	});
});

test('hiding spaces removes typed spaces but not word separators or French spaces', () => {
	const source = { 'a b': item(1), 'a\u00A0b': item(2), 'a\u202Fb': item(3), ab: item(4) };
	const hidden = counts(merged(source, { spaces: false, tab: 'tg' }));
	assert.deepEqual(hidden, { 'a\u00A0b': 2, 'a\u202Fb': 3, ab: 4 });
	for (const tab of ['w_bg', 'w_tg', 'w_qg', 'w_pg']) {
		assert.deepEqual(counts(merged({ 'un mot': item(1) }, { spaces: false, tab })), {
			'un mot': 1
		});
	}
	assert.deepEqual(counts(merged({ 'un mot': item(1) }, { spaces: false, tab: 'w' })), {});
	assert.deepEqual(counts(merged({ 'un mot': item(1) }, { tab: 'w' })), { 'un mot': 1 });
});

test('each source is counted only when its button asks for it', () => {
	const source = { a: item(10, { hs: 3, llm: 2, o: 1, t: 500 }) };
	const row = (options) => merged(source, options).a;
	assert.deepEqual(row({}), {
		count: 10,
		time: 500,
		errors: 0,
		accuracy_errors: 0,
		synth_hs: 3,
		synth_llm: 2,
		synth_other: 1
	});
	assert.equal(row({ hs: false, llm: false }).count, 5, 'manual and other output only');
	assert.equal(row({ hs: false, llm: false }).synth_hs, 0);
	assert.equal(row({ hs: false, llm: false }).synth_llm, 0);
	assert.equal(row({ hs: true, llm: false }).count, 8);
	assert.equal(row({ hs: false, llm: true }).count, 7);
	assert.equal(row({ manual: false }).count, 6);
	assert.equal(row({ manual: false, hs: false }).count, 3);
});

test('a row whose shown sources are all off disappears, and never counts below zero', () => {
	assert.deepEqual(merged({ a: item(2, { hs: 2 }) }, { hs: false }), {});
	assert.deepEqual(counts(merged({ a: item(1, { hs: 1 }) })), { a: 1 });
	// More synthetic than total: the manual part is zero, not negative.
	assert.equal(merged({ a: item(1, { hs: 3, llm: 0 }) }).a.count, 3);
});

test('shortcuts are always counted in full, whatever the source buttons say', () => {
	for (const tab of ['sc', 'sc_bg', 'sc_tg', 'sc_qg', 'sc_pg']) {
		const rows = merged(
			{ 'cmd+c': item(4, { hs: 4 }) },
			{ tab, hs: false, llm: false, manual: false }
		);
		assert.equal(rows['cmd+c'].count, 4, tab);
		assert.equal(rows['cmd+c'].synth_hs, 4, tab);
	}
});

test('corrected words are occurrences of the word; corrections elsewhere are not', () => {
	for (const tab of ['w', 'w_bg', 'w_tg', 'w_qg', 'w_pg']) {
		const row = merged({ salut: item(3, { e: 2 }) }, { tab }).salut;
		assert.equal(row.count, 5, tab);
		assert.equal(row.errors, 2, tab);
		assert.equal(row.accuracy_errors, 2, tab);
	}
	const bigram = merged({ es: item(3, { e: 2 }) }, { tab: 'bg' }).es;
	assert.equal(bigram.count, 3);
	assert.equal(bigram.errors, 2);
	assert.equal(bigram.accuracy_errors, 2);
});

test('erasing keys never lower the precision of the row that holds them', () => {
	for (const key of ['[BS]a', 'a\x08', 'BackSpace']) {
		const row = Object.values(merged({ [key]: item(4, { e: 2 }) }, { tab: 'bg' }))[0];
		assert.equal(row.errors, 2, JSON.stringify(key));
		assert.equal(row.accuracy_errors, 0, JSON.stringify(key));
	}
	const word = merged({ backspace: item(1, { e: 1 }) }, { tab: 'w' }).backspace;
	assert.equal(word.accuracy_errors, 1, 'a word « backspace » is ordinary text');
});

test('entries from several days add up and an empty source adds nothing', () => {
	const into = {};
	merged({ a: item(1, { e: 1, hs: 0 }) }, { into });
	const rows = merged({ a: item(3, { e: 1, o: 1, llm: 1, hs: 1 }) }, { into });
	assert.deepEqual(rows.a, {
		count: 4,
		time: 400,
		errors: 2,
		accuracy_errors: 2,
		synth_hs: 1,
		synth_llm: 1,
		synth_other: 1
	});
	for (const source of [undefined, null, 'text', 7]) assert.deepEqual(merged(source), {});
});

test('typed text that names a JavaScript member is one row like any other', () => {
	const source = JSON.parse('{"__proto__":{"c":2},"constructor":{"c":3},"toString":{"c":1}}');
	const into = {};
	page.context.merge_dict(into, source, true, true, true, true, true, 'w');
	page.context.merge_dict(into, source, true, true, true, true, true, 'w');
	assert.deepEqual(Object.keys(into).sort(), ['__proto__', 'constructor', 'toString']);
	assert.equal(into.__proto__.count, 4);
	assert.equal(into.constructor.count, 6);
	assert.equal(into.toString.count, 2);
});

test('an entry without counts or time adds neither', () => {
	assert.deepEqual(merged({ a: { t: 40 } }), {});
	assert.equal(merged({ a: { c: 2 } }).a.time, 0);
});

test('each sequence table lists only sequences of its own length', () => {
	const lengths = { bg: 2, tg: 3, qg: 4, pg: 5, hx: 6, hp: 7 };
	for (const [tab, length] of Object.entries(lengths)) {
		const shown = typingPage();
		const right = 'abcdefgh'.slice(0, length);
		shown.publish(
			{ '2026-09-07': { Editor: { chars: 1 } } },
			{
				historical: {
					[tab]: {
						[right]: item(2),
						[right.slice(1)]: item(3),
						[`${right}z`]: item(4)
					}
				}
			}
		);
		shown.state.current_tab = tab;
		shown.context.render_current_tab();
		assert.deepEqual(
			Array.from(shown.state.rendered_list, (row) => row.key),
			[right],
			tab
		);
	}
});

console.log(`typing metrics n-gram merging: ${passed} passed, ${failed} failed`);
process.exitCode = failed ? 1 : 0;
