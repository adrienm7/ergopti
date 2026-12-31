// tools/test/mutation/tools/test_runners/screen_reader_states.test.js

/**
 * ==============================================================================
 * MODULE: The States A Screen Reader Must Say
 * DESCRIPTION:
 * A control that is checked, pressed, expanded or disabled is announced as such.
 *
 * ROOT CAUSE ENCODED:
 * « not pressed » holds the word « pressed » and « not selected » the word
 * « selected »: a control announced in the opposite state passed as announced.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import test from 'node:test';

const require = createRequire(import.meta.url);
const { controlMismatch } = require('../../../screen-reader/phrases.cjs');

const STATES = [
	[{ role: 'button', pressed: true }, 'button', ['pressed', 'selected', 'on'], 'not said pressed'],
	[{ role: 'radio', checked: true }, 'radio', ['checked', 'selected', 'on'], 'not said checked'],
	[
		{ role: 'checkbox', checked: false },
		'check box',
		['not checked', 'unchecked', 'off', 'not selected'],
		'not said unchecked'
	],
	[{ role: 'button', expanded: true }, 'button', ['expanded'], 'not said expanded'],
	[{ role: 'button', expanded: false }, 'button', ['collapsed'], 'not said collapsed'],
	[
		{ role: 'button', disabled: true },
		'button',
		['unavailable', 'dimmed', 'disabled', 'grayed', 'greyed'],
		'not said unavailable'
	]
];

for (const [state, role, words, problem] of STATES)
	test(`a control is not ${problem.slice(4)} in silence`, () => {
		const control = { name: 'Save', ...state };
		const heard = (word) => controlMismatch(`Save, ${role}, ${word}`, control);
		for (const word of words) assert.equal(heard(word), null, word);
		assert.equal(heard(''), problem);
		assert.equal(controlMismatch(`Save, ${role}`, { name: 'Save', role: state.role }), null);
	});

test('a state said the other way round is no announcement of it', () => {
	const pressed = { name: 'Bold', role: 'button', pressed: true };
	for (const word of ['not pressed', 'not selected'])
		assert.equal(controlMismatch(`Bold, toggle button, ${word}`, pressed), 'not said pressed');
	const checked = { name: 'Dark', role: 'radio', checked: true };
	for (const word of ['not checked', 'unchecked', 'not selected'])
		assert.equal(controlMismatch(`Dark, radio, ${word}`, checked), 'not said checked');
	assert.equal(controlMismatch('Dark, radio, not checked, on', checked), 'not said checked');
	assert.equal(controlMismatch('Bold, button, not pressed, on', pressed), 'not said pressed');
});

test('a control without the state is not asked for it', () => {
	const box = { name: 'Dark', role: 'checkbox', checked: 'mixed', pressed: false };
	assert.equal(controlMismatch('Dark, check box', box), null);
});
