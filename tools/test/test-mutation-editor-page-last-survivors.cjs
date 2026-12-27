// tools/test/test-mutation-editor-page-last-survivors.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor — Shortcuts, Templates and Places That Stay Right
 * DESCRIPTION:
 * Undo answers the keyboard, a shortcut being captured reaches nothing else, a
 * function the system lacks inserts nothing, the samples follow the caret, the
 * results swap with the field in the template language, and a hotstring far
 * down a search is reached without losing the search.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { openPage, entry, payload } = require('./lib/mutation-editor-page.cjs');

const sections = (entries) => [{ name: 'a', description: 'Alpha', entries, _exp: true }];

function open(entries = [entry('abc', 'first'), entry('xyz', 'second')], extra = {}) {
	const p = openPage().open(payload(sections(entries), extra));
	p.tick(100);
	return p;
}

function newForm(p) {
	p.click(p.$('.btn-add'));
	p.tick(100);
}

/** Ticks the template box as a click does. */
function template(p, on = true) {
	p.byId('cb-template').checked = on;
	p.run('onTemplateToggle()');
}

const field = (p) => p.read("serializeEditor(document.getElementById('e-out'), true)");
const fill = (p, text, plain) =>
	p.run(
		`setEditorContent(document.getElementById('e-out'), ${JSON.stringify(text)}, ${Boolean(plain)})`
	);

// Ctrl+Z gives back a deleted hotstring.
{
	const p = open();
	const triggers = () => p.read('D.sections[0].entries.map((e) => e.trigger)');
	p.run('delEntry(0, 0)');
	const confirm = p.$('#confirm-modal.on .btn-d') || p.$('#confirm-modal.on .btn-p');
	if (confirm) p.click(confirm);
	assert.deepEqual(triggers(), ['xyz']);
	p.press(p.doc.body, 'z', { ctrlKey: true });
	assert.deepEqual(triggers(), ['abc', 'xyz']);
}

// The key pressed for a capture is the capture's alone: Enter does not save.
{
	const p = open();
	newForm(p);
	p.type('e-trig', 'new');
	p.type('e-out', 'text');
	p.click('tpl-chord-capture');
	p.press('tpl-chord-capture', 'Enter', { code: 'Enter', ctrlKey: true });
	p.tick(100);
	assert.equal(p.byId('entry-modal').classList.contains('on'), true);
	assert.equal(p.sent('save').length, 0);
}

// The capture owns the key even while the focus stayed in the replacement, as
// where a click does not move it to the button.
{
	const p = open();
	newForm(p);
	p.type('e-out', 'text');
	p.click('tpl-chord-capture', 0);
	assert.equal(p.focused().id, 'e-out');
	const before = p.byId('e-out').innerHTML;
	p.press('e-out', 'Enter', { code: 'Enter', shiftKey: true });
	assert.equal(p.byId('e-out').innerHTML, before);
	assert.equal(p.sent('save').length, 0);
}

// A function this system cannot run is shown, and a click on it inserts nothing.
{
	let refused = 0;
	for (const platform of ['linux', 'macos', 'windows']) {
		const p = open(undefined, { platform });
		newForm(p);
		template(p);
		for (const button of p.$$('.tpl-item.tpl-off')) {
			const before = field(p);
			p.click(button);
			assert.equal(field(p), before, platform + ' ' + button.dataset.item);
			refused += 1;
		}
	}
	assert.ok(refused > 0, 'some system lacks a function');
}

// The sample of each function follows what the field now holds at the caret.
{
	const p = open();
	newForm(p);
	template(p);
	const sample = p.$('#tpl-groups [data-transform]');
	const example = sample.textContent;
	fill(p, '{date}', true);
	const text = p.byId('e-out').childNodes[0];
	p.caret(text, 3);
	p.fire(p.doc, 'selectionchange');
	p.run('refreshTemplateState()');
	assert.notEqual(sample.textContent, example, 'the variable at the caret is sampled');
	text.data = 'plain';
	p.fire('e-out', 'input');
	assert.equal(sample.textContent, example);
}

// A second result turns the field into a template, its commands respelled.
{
	const p = open();
	newForm(p);
	fill(p, 'a{Left}', false);
	p.click('results-add', 0);
	assert.equal(p.byId('cb-template').checked, true);
	assert.equal(field(p), 'a{key:left}');
	assert.equal(p.byId('e-out').querySelectorAll('.token-chip').length, 0, 'a command is text');
}

// Swapping a result with the field keeps both in the template language.
{
	const p = open();
	newForm(p);
	template(p);
	fill(p, 'one', true);
	p.byId('e-out').appendChild(p.run('makeEnterBreak()'));
	p.byId('e-out').appendChild(p.doc.createTextNode('end'));
	const first = field(p);
	p.click('results-add', 0);
	const other = p.byId('result-0');
	other.value = 'two {date}';
	p.fire(other, 'input');
	p.click('result-up-0', 0);
	assert.equal(first, 'one{enter}end');
	assert.equal(p.byId('result-0').value, 'one\nend');
	const shown = p.byId('e-out');
	assert.equal(shown.textContent, 'two {date}', 'a variable is text, not a chip');
	assert.equal(shown.querySelectorAll('.token-chip').length, 0);
}

// Back to a row that no longer matches its search reaches it far down the list.
{
	const many = Array.from({ length: 120 }, (_, i) => entry('t' + String(i).padStart(3, '0'), 'x'));
	many[100].output = 'needle';
	const p = open(many.concat(entry('z', 'x')));
	const search = p.byId('search-input');
	search.value = 'needle';
	p.run("onSearch('needle')");
	p.run('PLACES.visit(0, 100)');
	search.value = '';
	p.run("onSearch('')");
	p.run('PLACES.visit(0, 120)');
	p.run("D.sections[0].entries[100].output = 'x'");
	assert.equal(p.run('PLACES.go(-1)'), true);
	assert.equal(p.focused().textContent, 't100');
	assert.equal(search.value, '');
}

// Back to a row far down a search keeps the search that showed it.
{
	const many = Array.from({ length: 120 }, (_, i) => entry('t' + String(i).padStart(3, '0'), 'x'));
	const p = open(many.concat(entry('z', 'x')));
	const search = p.byId('search-input');
	const seek = (text) => {
		search.value = text;
		p.run(`onSearch(${JSON.stringify(text)})`);
	};
	seek('t');
	p.run('PLACES.visit(0, 100)');
	seek('');
	p.run('PLACES.visit(0, 120)');
	assert.equal(p.run('PLACES.go(-1)'), true);
	assert.equal(p.focused().textContent, 't100');
	assert.equal(search.value, 't');
}

// Leaving the template language keeps a line break typed inside an unclosed brace as the
// plain Enter, never as the template's own spelling.
{
	const p = open();
	newForm(p);
	template(p);
	fill(p, '{a{enter}', true);
	const before = field(p);
	template(p, false);
	assert.equal(
		p.read("serializeEditor(document.getElementById('e-out'), false)"),
		'{a{Enter}',
		before
	);
}

console.log('[OK] Shortcuts, templates and far places of the hotstring editor.');
