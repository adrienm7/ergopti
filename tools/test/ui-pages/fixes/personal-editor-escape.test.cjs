// tools/test/ui-pages/fixes/personal-editor-escape.test.cjs

/**
 * ==============================================================================
 * MODULE: Personal Information Editor Escape Key
 * DESCRIPTION:
 * Escape cancels the editor, except the Escape an input method takes to
 * dismiss its composition and the one another control has already answered:
 * those closed the window and lost the edits (personal-editor-ime-escape).
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { loadPersonalInfoEditor } = require('../support/mutation-personal-info-editor-page.cjs');

/** What the host receives from one key press, and whether the page took the key. */
function press(fields) {
	const page = loadPersonalInfoEditor();
	page.flush();
	page.messages.length = 0;
	const event = page.document.dispatch('keydown', { key: 'Escape', keyCode: 27, ...fields });
	page.flush();
	return { actions: page.messages.map(({ action }) => action), taken: event.defaultPrevented };
}

test('Escape cancels the editor and is taken', () => {
	assert.deepEqual(press({}), { actions: ['cancel'], taken: true });
});

test('the Escape of an input method stays with it', () => {
	for (const composing of [{ isComposing: true }, { keyCode: 229 }])
		assert.deepEqual(press(composing), { actions: [], taken: false });
});

test('an Escape already answered does not close the editor', () => {
	assert.deepEqual(press({ defaultPrevented: true }).actions, []);
});

test('any other key is left alone', () => {
	assert.deepEqual(press({ key: 'Enter', keyCode: 13 }), { actions: [], taken: false });
});
