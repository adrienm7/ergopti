// tools/test/test-mutation-editor-tools-selection.cjs

/**
 * ==============================================================================
 * MODULE: Editor — The Selected Text in a New Hotstring
 * DESCRIPTION:
 * Runs the real editor page with what the host sends when the shortcut is
 * pressed: the selection, the word at the caret, the last word typed or
 * nothing. A free form takes it; a form in progress keeps what was typed and
 * the selection becomes a draft; a text over the limit is refused in words.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { openEditor, payload, section, entry } = require('./lib/mutation-editor-tools-page.cjs');

const LIMIT = (20000).toLocaleString('fr');
const tooLong = (page) => page.t('editor.hotstrings.selection_too_long', { '{max}': LIMIT });
const intentOf = (source, output, more = {}) => ({ source, output, ...more });

const library = () => [
	section('one', [entry('abc', 'hello')]),
	section('two', [entry('xyz', 'bye')])
];

/** A page opened by the shortcut with an intent, its store read. */
function opened(intent, { sections = library(), store = '', more = {} } = {}) {
	const page = openEditor(payload(sections, { intent, open_mode: 'shortcut', ...more }));
	if (store !== null) page.context.editorStore({ ok: true, content: store });
	page.wait(1000);
	return page;
}

const out = (page) => page.run("serializeEditor(document.getElementById('e-out'), false)");
const open = (page) => page.$('#entry-modal').classList.contains('on');
const title = (page) => page.text('#entry-modal-title');
const noteShown = (page) => !page.$('#clip-note').hidden;
const drafts = (page) => {
	const writes = page.messages('store_write');
	return writes.length ? JSON.parse(writes.at(-1).content).drafts : [];
};
const addTitle = (page, name) => page.t('editor.hotstrings.add_entry_title').replace('%s', name);

// The help lines name both limits, the selection's and the clipboard's.
{
	const page = openEditor(payload(library()));
	assert.equal(page.run('SELECTED_TEXT.MAX_CHARS'), 20000);
	assert.equal(
		page.text('#new-entry-text'),
		page.t('editor.hotstrings.new_from_text_hint', {
			'{selected}': LIMIT,
			'{copied}': (5000).toLocaleString('fr')
		})
	);
	assert.equal(page.text('#new-entry-word'), page.t('editor.hotstrings.new_from_word_hint'));
}

// Only the host's four sources are this module's.
{
	const page = openEditor(payload(library()));
	for (const source of ['selection', 'word', 'typed', 'none'])
		assert.equal(page.run(`SELECTED_TEXT.handles(${JSON.stringify(source)})`), true, source);
	for (const source of ['palette', 'toString', undefined])
		assert.equal(
			page.run(`SELECTED_TEXT.handles(${JSON.stringify(source)})`),
			false,
			String(source)
		);
}

// The selection opens a new hotstring in the first section, its whole text kept,
// and the caret goes to the trigger.
{
	const page = opened(intentOf('selection', 'a{b}\nc\n'));
	assert.equal(open(page), true);
	assert.equal(title(page), addTitle(page, 'one'));
	assert.equal(out(page), 'a{{}b{}}{Enter}c{Enter}');
	assert.equal(noteShown(page), true);
	assert.equal(page.text('#clip-source'), page.t('editor.hotstrings.selection_filled'));
	assert.equal(page.$('#clip-clear').hidden, false);
	assert.equal(page.document.activeElement.id, 'e-trig');
	assert.deepEqual(page.messages('new_clipboard'), [], 'the clipboard is not asked for');
}

// The default section of the library receives it.
{
	const page = opened(intentOf('selection', 'x'), { more: { default_section: 'two' } });
	assert.equal(title(page), addTitle(page, 'two'));
}

// The form is only drawn after the window has settled.
{
	const page = openEditor(payload(library(), { intent: intentOf('selection', 'x') }));
	page.wait(299);
	assert.equal(open(page), false);
	page.wait(1);
	assert.equal(open(page), true);
}

// A word at the caret or the last word typed says which it is.
for (const [source, key] of [
	['word', 'editor.hotstrings.word_filled'],
	['typed', 'editor.hotstrings.typed_word_filled']
]) {
	const page = opened(intentOf(source, 'parce'));
	assert.equal(out(page), 'parce', source);
	assert.equal(page.text('#clip-source'), page.t(key), source);
}

// With nothing to propose the form opens empty, without a line.
{
	const page = opened(intentOf('none', ''));
	assert.equal(open(page), true);
	assert.equal(out(page), '');
	assert.equal(noteShown(page), false);
	assert.equal(page.document.activeElement.id, 'e-trig');
}

// A text over the limit is refused in words and never cut.
{
	const page = opened(intentOf('selection', '', { too_long: true }));
	assert.equal(out(page), '');
	assert.equal(page.text('#clip-source'), tooLong(page));
	assert.equal(page.$('#clip-clear').hidden, true, 'there is nothing to empty');
	assert.equal(page.document.activeElement.id, 'e-trig');
	assert.deepEqual(drafts(page), []);
}

// A form the user has not begun takes it, even over the clipboard's text.
{
	const page = openEditor(payload(library()));
	page.context.editorStore({ ok: true, content: '' });
	page.click('.btn-add');
	page.wait(1000);
	page.context.newEntryClipboard({ ok: true, text: 'from the clipboard' });
	assert.equal(page.context.openIntent(intentOf('selection', 'selected')), true);
	assert.equal(out(page), 'selected');
	assert.equal(page.text('#clip-source'), page.t('editor.hotstrings.selection_filled'));
	assert.deepEqual(drafts(page), []);
	// A second selection may replace the first one, which the page wrote itself.
	page.context.openIntent(intentOf('selection', 'newer'));
	assert.equal(out(page), 'newer');
}

/** A page with a form in progress, which the busy() step has made the user's. */
function busy(step) {
	const page = openEditor(payload(library()));
	page.context.editorStore({ ok: true, content: '' });
	step(page);
	page.wait(1000);
	return page;
}
const addForm = (page) => {
	page.click('.btn-add');
	page.wait(1000);
};

// A form in progress keeps what was typed; the selection is kept as a draft.
for (const [name, step] of [
	[
		'a trigger',
		(page) => {
			addForm(page);
			page.type('#e-trig', 'mine');
		}
	],
	[
		'a replacement',
		(page) => {
			addForm(page);
			page.type('#e-out', 'mine');
		}
	],
	[
		'a ticked template box',
		(page) => {
			addForm(page);
			page.tick('#cb-template', true);
		}
	],
	['an edited entry', (page) => page.click('.trig-lbl')],
	[
		'a confirmation over the form',
		(page) => {
			addForm(page);
			page.run("showConfirm('?', () => {})");
		}
	],
	['another dialog', (page) => page.run('showAddSec()')]
]) {
	const page = busy(step);
	const before = page.$('#e-out').textContent;
	assert.equal(page.context.openIntent(intentOf('selection', 'a{b}')), true, name);
	assert.equal(page.$('#e-out').textContent, before, `${name}: the form is untouched`);
	const kept = drafts(page);
	assert.equal(kept.length, 1, name);
	assert.equal(kept[0].section, 'one', name);
	assert.equal(kept[0].entry.output, 'a{{}b{}}', name);
	assert.equal(page.text('#msg-text'), page.t('editor.hotstrings.selection_kept'), name);
}

// The draft goes to the default section.
{
	const page = openEditor(payload(library(), { default_section: 'two' }));
	page.context.editorStore({ ok: true, content: '' });
	page.click('.trig-lbl');
	page.wait(1000);
	page.context.openIntent(intentOf('selection', 'x'));
	assert.equal(drafts(page)[0].section, 'two');
}

// An unreadable draft file says that the selection is not kept.
{
	const page = openEditor(payload(library()));
	page.context.editorStore({ ok: false });
	page.click('.trig-lbl');
	page.wait(1000);
	page.context.openIntent(intentOf('selection', 'x'));
	assert.deepEqual(drafts(page), []);
	assert.equal(page.text('#msg-text'), page.t('editor.hotstrings.selection_not_kept'));
}

// Over the limit beside a form in progress: said in an alert, nothing kept.
{
	const page = busy(addForm);
	page.type('#e-trig', 'mine');
	assert.equal(page.context.openIntent(intentOf('selection', '', { too_long: true })), true);
	assert.equal(page.text('#msg-text'), tooLong(page));
	assert.deepEqual(drafts(page), []);
}

// A word is only a proposal: a form in progress is left alone, nothing is kept.
for (const source of ['word', 'typed', 'none']) {
	const page = busy(addForm);
	page.type('#e-trig', 'mine');
	assert.equal(page.context.openIntent(intentOf(source, 'word')), false, source);
	assert.deepEqual(drafts(page), [], source);
	assert.equal(out(page), '', source);
	assert.equal(page.$('#msg-modal').classList.contains('on'), false, source);
}

// Without any section the selection is kept aside, for no section yet.
{
	const page = opened(intentOf('selection', 'kept'), { sections: [] });
	assert.equal(open(page), false);
	assert.equal(drafts(page)[0].section, '');
	assert.equal(drafts(page)[0].entry.output, 'kept');
	assert.equal(page.text('#msg-text'), page.t('editor.hotstrings.selection_kept'));
}
{
	const page = opened(intentOf('word', 'kept'), { sections: [] });
	assert.equal(open(page), false);
	assert.deepEqual(drafts(page), []);
}

console.log('[OK] the selected text starts a new hotstring and never overwrites typed text.');
