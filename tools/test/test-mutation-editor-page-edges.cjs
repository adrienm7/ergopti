// tools/test/test-mutation-editor-page-edges.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor — Unusual Fields and Entries
 * DESCRIPTION:
 * Runs the whole editor page on the less traveled paths: a line break typed at
 * the very end of a field, empty triggers, a list row deleted from the keyboard,
 * several results and text functions of a template, and a host without the
 * usual translations or clipboard event.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { openPage, entry, payload, strings } = require('./lib/mutation-editor-page.cjs');

const page = (entries = [], extra, options) =>
	openPage(options).open(payload([{ name: 'a', entries, _exp: true }], extra));
const add = (p) => p.click(p.$('.btn-add'));
const save = (p) => p.click(p.$('#entry-modal button[onclick="saveEntry(false)"]'));
const saved = (p) => p.sent('save').at(-1).sections.a.entries;
const tail = (p, id) => {
	const field = p.byId(id);
	p.caret(field, field.childNodes.length);
	return field;
};
const lastIsEmptyText = (field) => {
	const last = field.childNodes.filter((n) => !n.dataset?.filler).at(-1);
	return last.nodeType === 3 && last.data === '';
};

// A line break at the very end leaves somewhere to type after it.
{
	const p = page();
	add(p);
	const field = p.byId('e-out');
	field.replaceChildren(p.doc.createTextNode('ab'));
	tail(p, 'e-out');
	p.press('e-out', 'Enter');
	assert.equal(field.childNodes[1].tagName, 'BR');
	assert.ok(lastIsEmptyText(field), 'after Enter');
	assert.equal(p.doc.selection.getRangeAt(0).startOffset, 2);
}
{
	const p = page();
	add(p);
	const field = p.byId('e-out');
	const node = p.doc.createTextNode('{enter}');
	field.replaceChildren(node);
	p.caret(node, 7);
	p.fire('e-out', 'input', {});
	assert.ok(lastIsEmptyText(field), 'after a typed {enter}');
}
// The same from a suggestion.
{
	const p = page();
	add(p);
	p.type('e-out', '{ent');
	const field = p.byId('e-out');
	p.press('e-out', 'Tab');
	assert.equal(field.childNodes.filter((n) => !n.dataset?.filler).at(-2).tagName, 'BR');
	assert.ok(lastIsEmptyText(field), 'after the suggestion');
}

// An entry without a trigger or a replacement opens empty, and is refused.
{
	const p = page([{ trigger: '', output: '' }]);
	assert.equal(p.$('.trig-lbl').innerHTML, '');
	assert.equal(p.$('.e-out').innerHTML, '');
	p.click(p.$('.trig-lbl'), 0);
	assert.equal(p.byId('e-trig').childNodes.length, 0);
	assert.equal(p.byId('e-out').textContent, '');
	assert.deepEqual(
		['cb-word', 'cb-auto', 'cb-case', 'cb-final'].map((id) => p.byId(id).checked),
		[false, false, false, false]
	);
	save(p);
	assert.equal(p.sent('save').length, 0);
}
// Text the browser wrapped in the trigger is part of it.
{
	const p = page([], { trigger_char: 'ù' });
	add(p);
	const wrap = p.doc.createElement('span');
	wrap.textContent = 'aù';
	p.byId('e-trig').replaceChildren(wrap, p.doc.createElement('br'));
	p.byId('e-out').textContent = 'y';
	save(p);
	assert.equal(saved(p)[0].trigger, 'a★');
}
// A chip the template language has no tag for keeps its braces; Tab has one.
{
	const p = page([entry('t', '{Tab}{foo}{Up}')]);
	p.click(p.$('.trig-lbl'), 0);
	p.click('cb-template', 0);
	assert.equal(p.byId('e-out').textContent, '{tab}{foo}{key:up}');
}

// Delete on a row asks, deletes and moves the focus to the next one.
{
	const p = page([entry('aa', '1'), entry('bb', '2'), entry('cc', '3')]);
	p.$$('.trig-lbl')[1].focus();
	p.press(p.focused(), 'Delete');
	p.click('confirm-ok', 0);
	assert.deepEqual(
		saved(p).map((e) => e.trigger),
		['aa', 'cc']
	);
	assert.equal(p.focused().textContent, 'cc');
}

// The titles of the forms read in English without their translations.
{
	const bare = Object.fromEntries(
		Object.entries(strings).filter(([key]) => !/_entry_title$/.test(key))
	);
	const p = page([entry('t', 'x')], undefined, { strings: bare });
	add(p);
	assert.equal(p.byId('entry-modal-title').textContent, 'New hotstring — Section « a »');
	p.run("closeModal('entry-modal')");
	p.click(p.$('.trig-lbl'), 0);
	assert.equal(p.byId('entry-modal-title').textContent, 'Edit hotstring — Section « a »');
}

// A host whose paste event carries no data gives it on the window.
for (const id of ['e-trig', 'e-out']) {
	const p = page();
	add(p);
	p.win.clipboardData = { getData: () => 'old host' };
	p.doc.selection.removeAllRanges();
	p.fire(id, 'paste', {});
	assert.equal(p.byId(id).textContent, 'old host', id);
}

// Several results make a template: the box is ticked and held.
{
	const p = page();
	add(p);
	p.byId('e-trig').textContent = 'x';
	p.byId('e-out').textContent = 'first';
	p.click('results-add', 0);
	assert.equal(p.byId('cb-template').checked, true);
	assert.equal(p.byId('cb-template').disabled, true);
	assert.equal(
		p.byId('desc-template').textContent,
		strings['editor.hotstrings.results.needs_template']
	);
	save(p);
	assert.equal(p.sent('save').length, 0, 'an empty result is refused');
	const second = p.byId('result-0');
	second.value = 'second';
	p.fire(second, 'input', {});
	save(p);
	assert.deepEqual(
		[saved(p)[0].alternatives, saved(p)[0].pick, saved(p)[0].template],
		[['second'], 'choose', true]
	);
	p.click(p.$('.trig-lbl'), 0);
	assert.equal(p.byId('result-0').value, 'second');
	p.run("closeModal('entry-modal')");
	add(p);
	assert.equal(p.byId('results-list').childNodes.length, 0, 'a new form starts without any');
}
// A result that cannot be one of several is refused on the replacement field.
{
	const p = page([entry('t', '{random_choice:a|b}', { template: true, alternatives: ['z'] })]);
	p.click(p.$('.trig-lbl'), 0);
	p.byId('e-out').textContent = '{upper:ab}';
	save(p);
	assert.equal(p.sent('save').length, 0);
	assert.ok(p.byId('out-err').textContent.length > 0);
}

// A text function of the panel wraps the variable at the caret.
{
	const p = page();
	add(p);
	const upper = () => p.$('#tpl-groups [data-item="filter:upper"]');
	const needs = strings['hotstring_template.transform_needs'];
	p.click(upper(), 0);
	assert.equal(p.byId('tpl-count').textContent, needs, 'no variable to work on');
	assert.equal(p.byId('cb-template').checked, false);
	p.click('cb-template', 0);
	p.byId('tpl-panel').open = true;
	const node = p.doc.createTextNode('{clipboard}');
	p.byId('e-out').replaceChildren(node);
	p.caret(node, 3);
	p.fire(p.doc, 'selectionchange', {});
	const line = () => upper().querySelector('.tpl-sample');
	assert.ok(line().textContent.includes('→'));
	assert.notEqual(line().textContent, line().dataset.example);
	// The samples follow a new search.
	const box = p.byId('tpl-search');
	box.value = 'upper';
	p.fire(box, 'input', {});
	assert.notEqual(line().textContent, line().dataset.example);
	p.click(upper(), 0);
	assert.equal(p.byId('e-out').textContent, '{clipboard|upper}');
}

console.log('hotstring editor holds up on unusual fields');
