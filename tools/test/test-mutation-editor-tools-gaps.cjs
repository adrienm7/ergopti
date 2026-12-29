// tools/test/test-mutation-editor-tools-gaps.cjs

/**
 * ==============================================================================
 * MODULE: Editor — Cases a Sample of Mutants Left Untested
 * DESCRIPTION:
 * Runs the real editor page: the verdict stays silent until the user types, a
 * turned-off hotstring offers no other trigger, a shortcut is captured from the
 * keys pressed, a magic key typed first becomes a chip, a template that cannot
 * be previewed says why, and a result moved to the top keeps the focus.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { openEditor, payload, section, entry } = require('./lib/mutation-editor-tools-page.cjs');

/** The page with the form of a new hotstring open. */
function form(entries = [entry('abc', 'hello')]) {
	const page = openEditor(payload([section('one', entries)]));
	page.context.ThemeTokens = { color: () => '' };
	page.click('.btn-add');
	page.wait(1000);
	return page;
}

// Filling the form by itself is not read aloud.
{
	const page = openEditor(payload([section('one', [entry('abc', 'hello')])]));
	page.run('showEditEntry(0, 0)');
	page.wait(5000);
	assert.notEqual(page.text('#trig-verdict'), '');
	assert.equal(page.text('#form-status'), '');
}

// A turned-off hotstring still follows its replacement with its proposals.
{
	const page = form();
	page.tick('#cb-enabled', false);
	page.type('#e-out', 'another long replacement text');
	assert.equal(page.$('#trig-suggestions').hidden, false);
}

// The shortcut is what the user presses, not only Escape.
{
	const page = form();
	page.click('#tpl-chord-capture');
	page.key('k', { code: 'KeyK', ctrlKey: true }, page.document.body);
	assert.match(page.text('#tpl-chord-out'), /k/);
	assert.equal(page.$('#tpl-chord-specific').disabled, false);
	assert.equal(page.text('#tpl-chord-capture'), page.t('hotstring_template.chord_capture'));
}

// A magic key typed before anything else is a chip like any other.
{
	const page = form();
	const field = page.$('#e-trig');
	field.textContent = '★ab';
	const range = page.document.createRange();
	range.setStart(field.firstChild, 1);
	range.collapse(true);
	const selection = page.context.getSelection();
	selection.removeAllRanges();
	selection.addRange(range);
	page.input(field);
	assert.ok(field.querySelector('.token-chip'), 'the magic key is a chip');
}

// A template whose value cannot be shown says why instead of an empty preview.
{
	const page = form();
	page.tick('#cb-template', true);
	page.type('#e-out', '{file:other.txt}');
	page.wait(1000);
	assert.equal(page.$('#tpl-preview').hidden, true);
	assert.notEqual(page.text('#out-err'), '');
}

// The first other result moved up swaps with the replacement and keeps the focus.
{
	const page = form();
	page.tick('#cb-template', true);
	page.type('#e-out', 'main');
	for (const [index, text] of ['one', 'two'].entries()) {
		page.click('#results-add');
		page.$(`#result-${index}`).value = text;
		page.input(`#result-${index}`);
	}
	page.click('#result-up-0');
	assert.equal(page.$('#result-0').value, 'main');
	assert.equal(page.document.activeElement.id, 'result-up-0');
}

console.log('hotstring editor covers the sampled gaps');
