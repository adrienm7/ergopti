// tools/test/ui-pages/pages/workflow-model-text.test.cjs

/**
 * ==============================================================================
 * MODULE: Workflow Model Text Rule Tests
 * DESCRIPTION:
 * The text rules of the workflow model: the UTF-8 length of a string, the key
 * combination grammar, and the characters and sizes a text field accepts.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const {
	CATALOGUE,
	TIMINGS,
	VOCABULARY,
	loadModel,
	plain,
	workflow
} = require('../support/mutation-user-workflows-page.cjs');

const Model = loadModel();

/** @param {*} value @returns {string|null} The canonical combination. */
const parse = (value, vocabulary = VOCABULARY) => Model.parseShortcut(value, vocabulary);

/** The refusal of one step, or null when it is accepted. */
function refusal(step, limits = {}) {
	const catalogue = { ...CATALOGUE, limits: { ...CATALOGUE.limits, ...limits } };
	const result = plain(
		Model.validateWorkflow(workflow([step]), catalogue, {
			vocabulary: VOCABULARY,
			timings: TIMINGS
		})
	);
	return result.ok ? null : `${result.reason} ${result.path}`;
}

test('utf8Bytes counts the bytes of each code point width', () => {
	const widths = [
		['', 0],
		['a', 1],
		['\u007f', 1],
		['\u0080', 2],
		['\u07ff', 2],
		['\u0800', 3],
		['\ud7ff', 3],
		['\ue000', 3],
		['\uffff', 3],
		['\ud800\udc00', 4],
		['\udbff\udfff', 4],
		['a\u00e9\u20ac\ud83d\ude00z', 11]
	];
	for (const [text, bytes] of widths)
		assert.equal(Model.utf8Bytes(text), bytes, JSON.stringify(text));
});

test('utf8Bytes refuses a lone surrogate wherever it stands', () => {
	for (const text of [
		'\ud800',
		'\udbff',
		'\udc00',
		'\udfff',
		'a\ud800b',
		'\ud800\udbff',
		'\ud800\ue000',
		'\udc00\ud800',
		'\ud83d\ude00\ude00'
	]) {
		assert.equal(Model.utf8Bytes(text), -1, JSON.stringify(text));
	}
});

test('a combination is written in the order of the vocabulary, under its own names', () => {
	const canonical = [
		['ctrl+a', 'ctrl+a'],
		['shift+ctrl+a', 'ctrl+shift+a'],
		['Control + OPTION+Return', 'ctrl+alt+enter'],
		['  win+pgup  ', 'super+page_up'],
		['cmd+Esc', 'super+escape'],
		['meta+shift+opt+control+primary+F1', 'primary+ctrl+alt+shift+super+f1'],
		['ctrl+A', 'ctrl+a'],
		['ctrl+É', 'ctrl+É'],
		['ctrl+\ud83d\ude00', 'ctrl+\ud83d\ude00'],
		['ctrl+ b ', 'ctrl+b'],
		['ctrl+!', 'ctrl+!'],
		['ctrl+-', 'ctrl+-']
	];
	for (const [value, expected] of canonical) assert.equal(parse(value), expected, value);
});

test('the plus key is written after its own separator', () => {
	assert.equal(parse('ctrl++'), 'ctrl++');
	assert.equal(parse('shift+ctrl++'), 'ctrl+shift++');
	assert.equal(parse(' ctrl++ '), 'ctrl++');
	assert.equal(parse('++'), null);
	assert.equal(parse('++a'), null);
	assert.equal(parse('+'), null);
});

test('what is not one key held with distinct modifiers is refused', () => {
	for (const value of [
		undefined,
		null,
		5,
		{},
		'',
		'  ',
		'a',
		'ctrl',
		'+a',
		'ctrl+',
		'ctrl+ ',
		'ctrl+ab',
		'nokey+a',
		'a+ctrl',
		'ctrl+control+a',
		'ctrl+ctrl+a',
		'ctrl++a',
		'ctrl+\u0001',
		'ctrl+\u001f',
		'ctrl+\u007f',
		'ctrl+\ud800'
	]) {
		assert.equal(parse(value), null, String(value));
	}
	assert.equal(parse('ctrl+\u0080'), 'ctrl+\u0080');
});

test('a vocabulary entry needs no alias, and an empty name never reads as a key', () => {
	const vocabulary = {
		modifiers: [{ id: 'hold' }, { id: 'none', aliases: ['x', ''] }],
		keys: [{ id: 'go' }, { id: 'blank', aliases: [''] }]
	};
	assert.equal(parse('hold+go', vocabulary), 'hold+go');
	assert.equal(parse('hold+', vocabulary), null);
	assert.equal(parse('hold+ ', vocabulary), null);
	assert.equal(parse('go', vocabulary), null, 'a key alone holds nothing');
	assert.equal(parse('a', vocabulary), null, 'nor does one character');
	assert.equal(parse('+go', vocabulary), 'none+go');
	assert.equal(parse('++', vocabulary), 'none++');
	assert.equal(parse('', vocabulary), null);
});

test('a line refuses every control character, an area keeps tabs and line breaks', () => {
	const line = (text) => refusal({ kind: 'focus_app', app: text });
	const area = (text) => refusal({ kind: 'notify', text });
	for (const code of [0, 1, 8, 9, 10, 11, 12, 13, 14, 31, 127]) {
		const text = 'a' + String.fromCharCode(code) + 'b';
		assert.equal(line(text), 'bad_text /steps/0/app', `line ${code}`);
		assert.equal(
			area(text),
			[9, 10, 13].includes(code) ? null : 'bad_text /steps/0/text',
			`area ${code}`
		);
	}
	for (const text of ['a b', '~', '\u0080', 'é€\ud83d\ude00']) {
		assert.equal(line(text), null);
		assert.equal(area(text), null);
	}
});

test('a text is bounded in bytes, and empty only where the field says so', () => {
	const limits = { text_bytes: 4 };
	const line = (text) => refusal({ kind: 'focus_app', app: text }, limits);
	assert.equal(line('abcd'), null);
	assert.equal(line('abcde'), 'too_long /steps/0/app');
	assert.equal(line('éé'), null);
	assert.equal(line('ééa'), 'too_long /steps/0/app');
	assert.equal(line('ab\ncde'), 'too_long /steps/0/app', 'the size is checked first');
	assert.equal(line(''), 'bad_text /steps/0/app');
	assert.equal(line('\ud800'), 'bad_text /steps/0/app');
	assert.equal(line(5), 'bad_type /steps/0/app');
	assert.equal(refusal({ kind: 'set_variable', name: 'v', value: '' }), null);
	assert.equal(
		refusal({ kind: 'set_variable', name: 'v', value: '\u0000' }),
		'bad_text /steps/0/value'
	);
});
