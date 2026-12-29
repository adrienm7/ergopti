// tools/test/test-mutation-editor-tools-s6-form.cjs

/**
 * ==============================================================================
 * MODULE: Editor — What the Form Shows Around a Trigger and Its Text
 * DESCRIPTION:
 * Runs the real editor page: a row without a conflict and the suggestions carry
 * no stray text, an entry that types nothing is named without a preview, a
 * chosen suggestion, a selected text and the clipboard fill the form as a user
 * expects, the other results read the field as a template and the shortcut
 * capture keeps the keys to itself.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { openEditor, payload, section, entry } = require('./lib/mutation-editor-tools-page.cjs');

const library = () => [section('one', [entry('abc', 'hello'), entry('mute', '')])];

/** A page with the form of a new hotstring and its variables panel built. */
function opened() {
	const page = openEditor(payload(library()));
	page.click('.btn-add');
	page.wait(1000);
	return page;
}

const out = (page) => page.$('#e-out');
const chips = (page) => page.all('#e-out .token-chip').length;

// A row without a conflict shows its option tags and nothing else.
{
	const page = openEditor(payload(library()));
	page.click('.sec-head');
	const lists = Array.from(page.all('.e-tags'));
	assert.equal(lists.length, 2);
	for (const list of lists)
		assert.equal(
			list.textContent,
			Array.from(list.querySelectorAll('li'), (tag) => tag.textContent).join('')
		);
}

// An entry that types nothing still takes its trigger, with nothing to preview.
{
	const page = opened();
	page.type('#e-trig', 'mute');
	const verdict = page.$('#trig-verdict');
	assert.equal(verdict.dataset.verdict, 'taken');
	assert.equal(verdict.title, '');
}

// The suggestions are the whole list, and choosing one gives the trigger the focus.
{
	const page = opened();
	page.type('#e-out', 'by the way');
	const list = page.$('#trig-suggestions');
	const buttons = Array.from(page.all('.trig-suggestion'));
	assert.ok(buttons.length > 0);
	assert.equal(list.textContent, buttons.map((button) => button.textContent).join(''));
	out(page).focus();
	page.click(buttons[0]);
	assert.equal(page.document.activeElement.id, 'e-trig');
}

// A selected text fills a new form nothing was written in, the trigger focused.
{
	const page = opened();
	out(page).focus();
	assert.equal(page.context.openIntent({ source: 'selection', output: 'picked' }), true);
	assert.equal(out(page).textContent, 'picked');
	assert.equal(page.document.activeElement.id, 'e-trig');
}

// A line break of the clipboard is a line break of the field.
{
	const page = opened();
	assert.equal(page.context.newEntryClipboard({ ok: true, text: 'one\ntwo' }), true);
	assert.equal(page.all('#e-out br').length, 1);
	assert.equal(out(page).textContent, 'onetwo');
}

/** Adds a result and writes it. */
function addResult(page, text) {
	page.click('#results-add');
	const area = page.$('#result-0');
	area.value = text;
	page.input(area);
}

// Adding a result makes the field a template: a command chip becomes its text.
{
	const page = opened();
	page.run("setEditorContent(document.getElementById('e-out'), 'x{Left}', false)");
	assert.equal(chips(page), 1);
	addResult(page, 'two');
	assert.equal(chips(page), 0);
	assert.equal(page.$('#cmd-help').hidden, true);
}

// Swapping with the field keeps line breaks and variables as the template writes them.
{
	const page = opened();
	page.tick('#cb-template', true);
	page.run("setEditorContent(document.getElementById('e-out'), 'a{enter}b', true)");
	addResult(page, '{clipboard}');
	page.click('#result-up-0');
	assert.equal(page.$('#result-0').value, 'a\nb');
	assert.equal(out(page).textContent, '{clipboard}');
	assert.equal(chips(page), 0);
}

const capture = (page) => page.$('#tpl-chord-capture');
const read = (page) => page.text('#tpl-chord-out');
const field = (page) => page.run("serializeEditor(document.getElementById('e-out'), false)");

// Escape alone gives up without reading a shortcut.
{
	const page = opened();
	page.click('#tpl-chord-capture');
	page.key('Escape', { code: 'Escape' }, '#e-out');
	assert.equal(capture(page).textContent, page.t('hotstring_template.chord_capture'));
	assert.equal(read(page), '');
	assert.equal(page.$('#tpl-chord-specific').disabled, true);
}

// A shortcut being read reaches nothing else: the field neither breaks its line
// nor saves. A click on a button does not take the focus from the field on macOS.
for (const mods of [{}, { ctrlKey: true }]) {
	const page = opened();
	page.type('#e-trig', 'zz');
	page.type('#e-out', 'kept');
	out(page).focus();
	page.click('#tpl-chord-capture');
	page.key('Enter', { code: 'Enter', ...mods }, '#e-out');
	assert.equal(field(page), 'kept', JSON.stringify(mods));
	assert.deepEqual(page.messages('save'), [], JSON.stringify(mods));
}

// A selection elsewhere keeps the caret last placed in the field.
{
	const page = opened();
	page.tick('#cb-template', true);
	page.type('#e-out', '{clipboard}');
	page.type('#e-trig', 'abc');
	const select = (node, offset) => {
		const range = page.document.createRange();
		range.setStart(node, offset);
		range.setEnd(node, offset);
		page.context.getSelection().removeAllRanges();
		page.context.getSelection().addRange(range);
		page.document.dispatchEvent(new page.context.Event('selectionchange'));
	};
	select(out(page).firstChild, 3);
	select(page.$('#e-trig').firstChild, 1);
	page.click('[data-item="filter:upper"]');
	assert.equal(out(page).textContent, '{clipboard|upper}');
}

console.log('[OK] the form shows and fills what a user expects.');
