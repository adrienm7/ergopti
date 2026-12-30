// tools/test/test-mutation-editor-tools-clipboard.cjs

/**
 * ==============================================================================
 * MODULE: Editor — The Clipboard in a New Hotstring
 * DESCRIPTION:
 * Runs the real editor page: the form of a new hotstring asks the host for the
 * clipboard, takes it only while nothing was written, says where the text came
 * from and empties the field on demand. A late, refused or empty answer changes
 * nothing.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { openEditor, payload, section, entry } = require('./lib/mutation-editor-tools-page.cjs');

/** A page with one hotstring and the form of a new one open. */
function opened() {
	const page = openEditor(payload([section('one', [entry('abc', 'hello')])]));
	page.click('.btn-add');
	page.wait(1000);
	return page;
}

const out = (page) => page.run("serializeEditor(document.getElementById('e-out'), false)");
const give = (page, text) => page.context.newEntryClipboard({ ok: true, text });
const noteShown = (page) => !page.$('#clip-note').hidden;

/** Saves the open form under a trigger and returns the saved output. */
function savedOutput(page, trigger) {
	page.type('#e-trig', trigger);
	page.run('saveEntry(false)');
	const saved = page.messages('save').at(-1).sections.one.entries;
	return saved.find((e) => e.trigger === trigger).output;
}

// The « + » of a section asks for the clipboard, with its size limit.
{
	const page = opened();
	assert.deepEqual(page.messages('new_clipboard'), [{ max_chars: 5000 }]);
	assert.equal(page.run('CLIPBOARD_PREFILL.MAX_CHARS'), 5000);
	assert.equal(noteShown(page), false, 'no line before the answer');
}

// Editing an entry, or duplicating it, asks for nothing.
{
	const page = openEditor(payload([section('one', [entry('abc', 'hello')])]));
	page.click('.trig-lbl');
	page.wait(1000);
	page.run('LIST_KEYS.duplicate(0, 0)');
	assert.deepEqual(page.messages('new_clipboard'), []);
}

// The text arrives literally: braces stay braces, line breaks are Enter and tabs
// are Tab; the line under the field says so, and it is read out a moment later.
{
	const page = opened();
	assert.equal(give(page, 'a{b}\r\nc\rd\ne\tf\n\n'), true);
	assert.equal(out(page), 'a{{}b{}}{Enter}c{Enter}d{Enter}e{Tab}f');
	assert.equal(noteShown(page), true);
	const filled = page.t('editor.hotstrings.clipboard_filled');
	assert.equal(page.text('#clip-source'), filled);
	assert.equal(page.$('#clip-clear').hidden, false, 'it can be emptied');
	page.wait(1000);
	assert.equal(page.text('#form-status'), filled);
	assert.equal(savedOutput(page, 'zz'), 'a{{}b{}}{Enter}c{Enter}d{Enter}e{Tab}f');
}

// The verdict of the trigger is judged again from the new text: suggestions appear.
{
	const page = opened();
	assert.equal(page.$('#trig-suggestions').hidden, true);
	give(page, 'bonjour tout le monde');
	assert.equal(page.$('#trig-suggestions').hidden, false);

	// « Empty » empties the field, hides the line and the suggestions, and keeps
	// the keyboard in the field.
	page.click('#clip-clear');
	assert.equal(out(page), '');
	assert.equal(noteShown(page), false);
	assert.equal(page.text('#clip-source'), '');
	assert.equal(page.$('#trig-suggestions').hidden, true);
	assert.equal(page.document.activeElement.id, 'e-out');
}

// Emptying a template field empties it as a template.
{
	const page = opened();
	give(page, 'text');
	page.tick('#cb-template', true);
	page.click('#clip-clear');
	assert.equal(page.$('#e-out').textContent, '');
}

// Nothing is taken from a refusal, a blank text or an answer of no kind.
for (const answer of [
	null,
	{ ok: false, text: 'secret', reason: 'concealed' },
	{ text: 'no flag' },
	{ ok: 'yes', text: 'truthy' },
	{ ok: true, text: '  \n\t ' },
	{ ok: true, text: '' }
]) {
	const page = opened();
	assert.equal(page.context.newEntryClipboard(answer), false, JSON.stringify(answer));
	assert.equal(out(page), '', JSON.stringify(answer));
	assert.equal(noteShown(page), false);
}

// A number is a text too.
{
	const page = opened();
	assert.equal(give(page, 42), true);
	assert.equal(out(page), '42');
}

// A second answer is ignored: the first one already served the form.
{
	const page = opened();
	give(page, 'first');
	page.click('#clip-clear');
	assert.equal(give(page, 'second'), false);
	assert.equal(out(page), '');
}

// A refused answer also ends the wait.
{
	const page = opened();
	page.context.newEntryClipboard({ ok: false });
	assert.equal(give(page, 'later'), false);
}

// What the user typed, a template form or a closed form keeps its field.
{
	const page = opened();
	page.type('#e-out', 'mine');
	assert.equal(give(page, 'theirs'), false);
	assert.equal(out(page), 'mine');

	const template = opened();
	template.tick('#cb-template', true);
	assert.equal(give(template, 'theirs'), false);
	assert.equal(template.$('#e-out').textContent, '');

	const closed = opened();
	closed.run("closeModal('entry-modal')");
	assert.equal(give(closed, 'theirs'), false);
}

// A late answer never fills another form than the one that asked.
{
	const page = opened();
	page.run("closeModal('entry-modal')");
	page.click('.trig-lbl');
	page.wait(1000);
	assert.equal(give(page, 'late'), false);
	assert.equal(out(page), 'hello');
}

// An answer to no request changes nothing.
{
	const page = openEditor(payload([section('one', [])]));
	assert.equal(give(page, 'unasked'), false);
}

// The line of a previous filling does not stay on the next form.
{
	const page = opened();
	give(page, 'text');
	page.run("closeModal('entry-modal')");
	page.click('.trig-lbl');
	page.wait(1000);
	assert.equal(noteShown(page), false);
	assert.equal(page.text('#clip-source'), '');
}

console.log('[OK] the clipboard fills only a new, untouched form and can be emptied.');
