// tools/test/test-mutation-editor-tools-test-zone.cjs

/**
 * ==============================================================================
 * MODULE: Editor — The Test Zone
 * DESCRIPTION:
 * Runs the real editor page: typing the trigger in the form's test area expands
 * it as the form says (at once or on an end character, word start, case), with
 * the same text the hotstring would type; everything else is left as typed.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { openEditor, payload, section, entry } = require('./lib/mutation-editor-tools-page.cjs');

/** A page with the form of a new hotstring and its test area. */
function opened(more = {}) {
	const page = openEditor(payload([section('one', [entry('abc', 'hello')])], more));
	page.click('.btn-add');
	page.wait(1000);
	const area = page.$('#test-input');
	area.selectionStart = 0;
	area.setSelectionRange = (from, to) => {
		area.selectionStart = from;
		area.selectionEnd = to;
	};
	return page;
}

/** Fills the form: trigger, replacement and the boxes that matter. */
function form(page, trigger, output, { auto = true, word = false, strict = false } = {}) {
	page.type('#e-trig', trigger);
	page.type('#e-out', output);
	page.tick('#cb-auto', auto);
	page.tick('#cb-word', word);
	page.tick('#cb-case', strict);
}

/** Types in the area, the caret after `typed`, and returns what it then holds. */
function typeIn(page, typed, { after = '', init } = {}) {
	const area = page.$('#test-input');
	area.value = typed + after;
	area.selectionStart = typed.length;
	page.input(area, init);
	return area.value;
}

const status = (page) => page.text('#test-status');
const fired = (page) => page.t('editor.hotstrings.test_zone_fired');

// At once: the typed text ends with the trigger.
{
	const page = opened();
	form(page, 'btw', 'by the way');
	assert.equal(typeIn(page, 'bt'), 'bt');
	assert.equal(status(page), '', 'nothing said before it fires');
	assert.equal(typeIn(page, 'so btw'), 'so by the way');
	assert.equal(status(page), fired(page));
	assert.equal(page.$('#test-input').selectionStart, 'so by the way'.length, 'the caret follows');
	assert.equal(page.$('#test-input').selectionEnd, 'so by the way'.length);
}

// What follows the caret stays after it.
{
	const page = opened();
	form(page, 'btw', 'by the way');
	assert.equal(typeIn(page, 'btw', { after: ' tail' }), 'by the way tail');
	assert.equal(page.$('#test-input').selectionStart, 'by the way'.length);
}

// Not at once: only an end character fires it, and stays after the replacement.
{
	const page = opened();
	form(page, 'btw', 'by the way', { auto: false });
	for (const typed of ['btw', 'btwx', ' ', 'bt '])
		assert.equal(typeIn(page, typed), typed, JSON.stringify(typed));
	assert.equal(typeIn(page, 'btw '), 'by the way ');
	assert.equal(typeIn(page, 'btw.'), 'by the way.');
	assert.equal(typeIn(page, 'btw\n'), 'by the way\n');
	assert.equal(typeIn(page, ''), '');
}

// Word start: a letter or digit before the trigger keeps it as typed.
{
	const page = opened();
	form(page, 'tel', 'telephone', { word: true });
	assert.equal(typeIn(page, 'hotel'), 'hotel');
	assert.equal(typeIn(page, '2tel'), '2tel');
	assert.equal(typeIn(page, 'étel'), 'étel');
	// A letter written with two UTF-16 units is a letter too; an emoji is not.
	assert.equal(typeIn(page, '𝔸tel'), '𝔸tel');
	assert.equal(typeIn(page, '🙂tel'), '🙂telephone');
	assert.equal(typeIn(page, 'a tel'), 'a telephone');
	assert.equal(typeIn(page, '(tel'), '(telephone');
	assert.equal(typeIn(page, 'tel'), 'telephone');
}

// Case: ignored unless the box is ticked.
{
	const page = opened();
	form(page, 'Sru', 'SRU loi');
	assert.equal(typeIn(page, 'sru'), 'SRU loi');
	form(page, 'Sru', 'SRU loi', { strict: true });
	assert.equal(typeIn(page, 'sru'), 'sru');
	assert.equal(typeIn(page, 'Sru'), 'SRU loi');
}

// An empty trigger never fires, and a composition in progress is left alone.
{
	const page = opened();
	form(page, '', 'x');
	assert.equal(typeIn(page, 'anything'), 'anything');
	form(page, 'q', 'x');
	assert.equal(typeIn(page, 'q', { init: { isComposing: true } }), 'q');
	assert.equal(typeIn(page, 'q'), 'x');
}

// Special keys of a plain replacement: Enter and Tab act, braces are braces,
// every other key is shown by its name.
{
	const page = opened();
	form(page, 'q', 'a');
	page.run(
		"setEditorContent(document.getElementById('e-out'), 'a{Enter}b{tab}c{{}d{}}{Left}{esc}{foo}', false)"
	);
	assert.equal(typeIn(page, 'q'), 'a\nb\tc{d}[Left][Escape][foo]');
}
{
	const page = opened();
	const plain = (text) => page.run(`TEST_ZONE.plainText(${JSON.stringify(text)})`);
	assert.equal(plain('{return}{{}{}}{BS}{}'), '\n{}[BackSpace]{}');
}

// The magic key is typed as configured.
{
	const page = opened({ trigger_char: 'ù' });
	form(page, 'aù', 'à ù');
	assert.equal(typeIn(page, 'aù'), 'à ù');
	assert.equal(page.run("TEST_ZONE.match('xaù').start"), 1);
}

// A template types its preview; one that cannot be previewed types nothing.
{
	const page = opened();
	form(page, 'q', 'x');
	page.tick('#cb-template', true);
	page.type('#e-out', 'Hi{enter}there');
	const preview = page.text('#tpl-preview-text');
	assert.equal(preview, 'Hi[enter]there', 'the sample of the preview line');
	assert.equal(typeIn(page, 'q'), preview);
	page.type('#e-out', '{nope}');
	page.$('#test-status').textContent = '';
	assert.equal(typeIn(page, 'q'), 'q');
	assert.equal(status(page), '');
	// A host that cannot run templates yet types nothing either.
	page.type('#e-out', 'ok');
	page.run("HOTSTRING_TEMPLATE_REGISTRY.pending_executors = { linux: 'linux_pending' }");
	assert.equal(typeIn(page, 'q'), 'q');
}

// Opening a form empties the area and its status.
{
	const page = opened();
	form(page, 'q', 'x');
	typeIn(page, 'q');
	page.run("closeModal('entry-modal')");
	page.click('.btn-add');
	assert.equal(page.$('#test-input').value, '');
	assert.equal(status(page), '');
}

console.log('[OK] the test zone expands the trigger as the form says.');
