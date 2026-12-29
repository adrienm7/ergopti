// tools/test/test-mutation-metrics-figures-typing-parts.cjs

/**
 * ==============================================================================
 * MODULE: Stored Keys, Finger Names And Typing Answer Parts
 * DESCRIPTION:
 * The real typing page splits a stored n-gram key into what was typed, names
 * each finger with its hand, and reads the days and sentences of its answers.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const vm = require('node:vm');
const { loadMetricsTypingPage } = require('./support/metrics-apps-page.cjs');

const { context } = loadMetricsTypingPage();
const run = (code) => vm.runInContext(code, context);
const own = (value) => JSON.parse(JSON.stringify(value));

assert.equal(context.is_key_marker('[BS]'), true);
assert.equal(context.is_key_marker('['), false, 'a typed bracket is no marker');
assert.equal(context.is_key_marker('ab'), false);

const tokens = (key) => own(context.key_tokens(key));
assert.deepEqual(tokens(''), []);
assert.deepEqual(tokens('a😀b'), ['a', '😀', 'b']);
assert.deepEqual(tokens('[[BS]'), ['[', 'B', 'S', ']']);
assert.deepEqual(tokens('a[BS][bs]c'), ['a', '[BS]', '[bs]', 'c']);
assert.deepEqual(tokens('[x]'), ['[', 'x', ']'], 'an unknown name was typed');
assert.deepEqual(tokens('[BS'), ['[', 'B', 'S'], 'an unclosed bracket was typed');
assert.deepEqual(tokens('['), ['[']);
assert.deepEqual(own(context.key_chars('[[😀[BS]')), ['[', '😀', '[', 'B', 'S', ']']);

// The keycode data calls "r_" the keys on the left of the keyboard (A, Q…).
const fingers = {
	r_pinky: 'Auriculaire gauche',
	r_ring: 'Annulaire gauche',
	r_mid: 'Majeur gauche',
	r_idx: 'Index gauche',
	r_thumb: 'Pouce gauche',
	l_thumb: 'Pouce droit',
	l_idx: 'Index droit',
	l_mid: 'Majeur droit',
	l_ring: 'Annulaire droit',
	l_pinky: 'Auriculaire droit'
};
for (const [finger, name] of Object.entries(fingers))
	assert.equal(context.finger_full_name(finger), name, finger);

const sentence = (key) => context._t(`ui_typing.answer.${key}`);
assert.equal(context.answer_text('nothing'), sentence('nothing'));
assert.notEqual(sentence('nothing'), 'ui_typing.answer.nothing', 'the catalogue has the sentence');
assert.deepEqual(own(run('answer_nothing')()), { title: sentence('nothing') });
assert.equal(
	context.answer_text('nothing', { [sentence('nothing')]: 'x' }),
	sentence('nothing'),
	'only the names in braces are filled'
);
context._i18n_strings['ui_typing.answer.probe'] = '{count} jours';
assert.equal(context.answer_text('probe', { count: 3 }), '3 jours');

run(`app_state.time_series = {
	'2026-03-03': { wpm: 60 },
	'2026-03-01': { wpm: 40 },
	'2026-03-02': { wpm: null },
	'2026-03-04': { wpm: NaN },
	'2026-03-05': { wpm: Infinity },
	'2026-03-06': { wpm: 0 }
}`);
const days = context.answer_days((entry) => entry.wpm);
assert.deepEqual(own(days), [
	{ day: '2026-03-01', value: 40 },
	{ day: '2026-03-03', value: 60 },
	{ day: '2026-03-06', value: 0 }
]);
assert.deepEqual(own(context.answer_day_points(days)), [
	{ name: '1 mars', value: 40 },
	{ name: '3 mars', value: 60 },
	{ name: '6 mars', value: 0 }
]);
assert.deepEqual(
	own(
		context.answer_day_points([
			{ day: '2025-03-01', value: 1 },
			{ day: '2026-03-02', value: 2 }
		])
	).map(({ name }) => name),
	['1 mars 2025', '2 mars 2026'],
	'two years of the same day are told apart'
);

console.log('PASS stored keys, finger names and typing answer parts');
