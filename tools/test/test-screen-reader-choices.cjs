// tools/test/test-screen-reader-choices.cjs

/**
 * ==============================================================================
 * TEST MODULE: Choices Said By The Screen Readers
 * DESCRIPTION:
 * What the walk asks of a reader in a list a field drives: the choice an arrow moves
 * to, and the list itself when Tab reaches it. Orca says the choice alone when it comes
 * from that field: on 2027-01-02 the walk took it for a list with no name.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	choiceMismatch,
	controlMismatch,
	listAfterFieldMismatch
} = require('./screen-reader/control-phrases.cjs');

let checks = 0;
const check = (condition, message) => {
	assert.ok(condition, message);
	checks++;
};

// A list reached straight from the field that drives it: Orca says its choice alone.
const results = { role: 'listbox', name: 'Search hotstrings' };
const ORCA_RESULT = ',sig Best regards Yours';
check(controlMismatch(ORCA_RESULT, results, 'orca') !== null, 'from elsewhere, the list is said');
check(
	listAfterFieldMismatch(ORCA_RESULT, results, ',sig', 'orca') === null,
	'from its field, Orca says the choice'
);
check(
	listAfterFieldMismatch('Search hotstrings, List with 3 items', results, ',sig', 'orca') === null,
	'the list itself may be said'
);
for (const spoken of ['', 'cv★ ça va Magic key'])
	check(
		listAfterFieldMismatch(spoken, results, ',sig', 'orca') !== null,
		'the active choice not said: ' + spoken
	);
for (const reader of ['nvda', 'voiceover'])
	check(
		listAfterFieldMismatch(ORCA_RESULT, results, ',sig', reader) !== null,
		reader + ' always says the list'
	);

// The choice an arrow moves to, in the list a field drives.
check(
	choiceMismatch('Actions, List with 2 items, Copy', 'combobox', 'Copy') === null,
	'the choice is said'
);
check(choiceMismatch('Copy, 1 of 2', 'combobox', 'Cut') !== null, 'another choice is said');
check(choiceMismatch('', 'combobox', 'Cut') !== null, 'nothing is said');
check(choiceMismatch('Cut', 'combobox', null) !== null, 'the field points at no choice');
check(choiceMismatch('Cut', 'combobox', ' ') !== null, 'a choice with no name');
check(choiceMismatch('Cut', 'textbox', 'Cut') === null, 'a text box may drive a list');
check(choiceMismatch('Cut', 'searchbox', 'Cut') !== null, 'a search field may not');

console.log('test-screen-reader-choices: ' + checks + ' checks passed.');
