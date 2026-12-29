// tools/test/test-mutation-editor-tools-list-keys.cjs

/**
 * ==============================================================================
 * MODULE: Editor — Moving Through the List With the Keyboard
 * DESCRIPTION:
 * Runs the real editor page: Up, Down, Home, End and the modified arrows move
 * between hotstrings, Delete asks and then focuses the next one, Ctrl+D or
 * Cmd+D opens a copy with an empty trigger, and every other key is left alone.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { openEditor, payload, section, entry } = require('./lib/mutation-editor-tools-page.cjs');

const library = () => [
	section('one', [
		entry('aa', 'first{Enter}line', {
			is_word: false,
			auto_expand: false,
			is_case_sensitive: true,
			final_result: true
		}),
		entry('bb', 'second')
	]),
	section('two', [
		entry('cc', 'Hi {date}', { template: true }),
		entry('dd', '', { action: 'screenshot' })
	])
];

const opened = () => openEditor(payload(library()));
const rows = (page) => Array.from(page.all('.trig-lbl'));
const focused = (page) => rows(page).indexOf(page.document.activeElement);
const out = (page, template = false) =>
	page.run(`serializeEditor(document.getElementById('e-out'), ${template})`);
const checked = (page) =>
	['cb-word', 'cb-auto', 'cb-case', 'cb-final', 'cb-template'].map(
		(id) => page.$(`#${id}`).checked
	);
const confirmShown = (page) => page.$('#confirm-modal').classList.contains('on');

/** Presses a key on a row and says where the focus is and whether it was taken. */
function press(page, from, name, init = {}) {
	rows(page)[from].focus();
	const event = page.key(name, init);
	return { at: focused(page), taken: event.defaultPrevented };
}

// Every row answers to the chords assistive technologies are told of.
{
	const page = opened();
	for (const row of rows(page))
		assert.equal(
			row.getAttribute('aria-keyshortcuts'),
			'ArrowUp ArrowDown Home End Delete Control+D Meta+D'
		);
}

// Arrows move to the neighbor and stop at both ends, across sections.
{
	const page = opened();
	const go = (from, name, init) => press(page, from, name, init);
	assert.deepEqual(go(0, 'ArrowDown'), { at: 1, taken: true });
	assert.deepEqual(go(1, 'ArrowDown'), { at: 2, taken: true });
	assert.deepEqual(go(2, 'ArrowUp'), { at: 1, taken: true });
	assert.deepEqual(go(0, 'ArrowUp'), { at: 0, taken: true });
	assert.deepEqual(go(3, 'ArrowDown'), { at: 3, taken: true });
	// Home, End and the modified arrows go to the first and the last one.
	assert.deepEqual(go(2, 'Home'), { at: 0, taken: true });
	assert.deepEqual(go(1, 'End'), { at: 3, taken: true });
	for (const mod of [{ ctrlKey: true }, { metaKey: true }]) {
		assert.deepEqual(go(2, 'ArrowUp', mod), { at: 0, taken: true }, JSON.stringify(mod));
		assert.deepEqual(go(1, 'ArrowDown', mod), { at: 3, taken: true }, JSON.stringify(mod));
	}
}

// Other keys stay the button's own, and nothing moves.
{
	const page = opened();
	for (const [name, init] of [
		['Enter', {}],
		['a', {}],
		['d', {}],
		['Backspace', {}],
		['Backspace', { ctrlKey: true }],
		['x', { ctrlKey: true }],
		['ArrowLeft', {}]
	]) {
		assert.deepEqual(press(page, 1, name, init), { at: 1, taken: false }, name);
		assert.equal(confirmShown(page), false, name);
		assert.equal(page.$('#entry-modal').classList.contains('on'), false, name);
	}
}

// A key pressed elsewhere in the list is not taken.
{
	const page = opened();
	const box = page.$('.entry-cb');
	box.focus();
	const event = page.key('ArrowDown');
	assert.equal(event.defaultPrevented, false);
	assert.equal(page.document.activeElement, box);
}

// Delete, and Cmd+Backspace on a Mac, ask first; the next row gets the focus.
for (const [name, init] of [
	['Delete', {}],
	['Backspace', { metaKey: true }]
]) {
	const page = opened();
	assert.equal(press(page, 1, name, init).taken, true, name);
	assert.equal(confirmShown(page), true, name);
	assert.match(page.text('#confirm-text'), /bb/, name);
	assert.deepEqual(page.messages('save'), [], 'nothing is deleted before the answer');
	page.click('#confirm-ok');
	const saved = page.messages('save').at(-1).sections;
	assert.deepEqual(
		saved.one.entries.map((e) => e.trigger),
		['aa'],
		name
	);
	assert.equal(saved.two.entries.length, 2);
	assert.equal(page.document.activeElement.textContent, 'cc', name);
}

// Deleting the very last row focuses the one before it.
{
	const page = opened();
	press(page, 3, 'Delete');
	page.click('#confirm-ok');
	assert.equal(page.document.activeElement.textContent, 'cc');
	// Deleting every row leaves nothing to focus and nothing broken.
	for (let i = 0; i < 3; i += 1) {
		rows(page)[0].focus();
		page.key('Delete');
		page.click('#confirm-ok');
	}
	assert.equal(rows(page).length, 0);
}

// Ctrl+D or Cmd+D opens a copy: same text and options, an empty trigger.
for (const mod of [{ ctrlKey: true }, { metaKey: true }]) {
	for (const name of ['d', 'D']) {
		const page = opened();
		assert.equal(press(page, 0, name, mod).taken, true);
		assert.equal(page.$('#entry-modal').classList.contains('on'), true);
		assert.equal(page.text('#entry-modal-title').includes('one'), true);
		assert.equal(page.$('#e-trig').textContent, '');
		assert.equal(out(page), 'first{Enter}line');
		assert.deepEqual(checked(page), [false, false, true, true, false]);
		assert.deepEqual(page.messages('new_clipboard'), [], 'a copy brings its own text');
	}
}

// The other options and a template copy as they are; the descriptions of the
// boxes and the template preview follow.
{
	const page = opened();
	press(page, 1, 'd', { ctrlKey: true });
	assert.deepEqual(checked(page), [true, true, false, false, false]);
	assert.equal(page.$('#desc-word').innerHTML, page.t('editor.hotstrings.desc_word_on'));
	assert.equal(out(page), 'second');

	const template = opened();
	press(template, 2, 'd', { ctrlKey: true });
	assert.deepEqual(checked(template), [true, true, false, false, true]);
	assert.equal(out(template, true), 'Hi {date}');
	assert.equal(template.$('#tpl-preview').hidden, false);
	assert.equal(template.$('#cmd-help').hidden, true);

	const empty = opened();
	press(empty, 3, 'd', { ctrlKey: true });
	assert.equal(out(empty), '', 'an entry without a replacement copies an empty one');
}

// The copy is judged at once: the other options change what the boxes say.
{
	const page = opened();
	press(page, 0, 'd', { ctrlKey: true });
	assert.equal(page.$('#desc-word').innerHTML, page.t('editor.hotstrings.desc_word_off'));
	assert.equal(page.$('#trig-suggestions').hidden, false, 'suggestions for the empty trigger');
}

console.log('[OK] the hotstring list moves, deletes and duplicates from the keyboard.');
