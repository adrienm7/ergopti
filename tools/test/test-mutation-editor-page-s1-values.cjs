// tools/test/test-mutation-editor-page-s1-values.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor — Values Read Back From the Form
 * DESCRIPTION:
 * The text a save sends for the odd contents of a field: a doubled closing brace
 * of a template turned back into commands, a magic key typed twice, an empty
 * wrapper the browser left, the placeholder line break of an empty field, and
 * the magic key shown before any data arrived.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { openPage, entry, payload } = require('./lib/mutation-editor-page.cjs');

const save = (p) => p.click(p.$('#entry-modal button[onclick="saveEntry(false)"]'));
const saved = (p) => p.sent('save').at(-1).sections.a.entries;
const page = (entries, extra) =>
	openPage().open(payload([{ name: 'a', description: 'A', entries, _exp: true }], extra));
const newForm = (extra) => {
	const p = page([], extra);
	p.click(p.$('.btn-add'));
	p.tick(80);
	return p;
};

// A preference pushed before the data keeps the ★ the page starts with.
{
	const p = openPage();
	p.win.updatePreferences({});
	assert.equal(p.byId('magic-btn').textContent, '★');
}

// Clearing the template box turns both doubled braces into the commands typing them.
{
	const p = page([entry('t', 'a}}b{{c', { template: true })]);
	p.click(p.$('.trig-lbl'));
	p.click('cb-template');
	save(p);
	assert.equal(saved(p)[0].output, 'a{}}b{{}c');
}

// Every magic key of a replacement is stored as ★, not only the first one.
{
	const p = newForm({ trigger_char: 'ù' });
	p.type('e-trig', 'x');
	p.type('e-out', 'ùaùbù');
	save(p);
	assert.equal(saved(p)[0].output, '★a★b★');
}

// An empty wrapper a browser leaves in the field adds no text.
{
	const p = newForm();
	p.type('e-trig', 'x');
	p.byId('e-out').replaceChildren(p.doc.createTextNode('a'), p.doc.createElement('span'));
	save(p);
	assert.equal(saved(p)[0].output, 'a');
}

// The lone line break a browser keeps in an empty field is not a replacement.
{
	const p = newForm();
	p.type('e-trig', 'x');
	p.byId('e-out').replaceChildren(p.doc.createElement('br'));
	save(p);
	assert.equal(p.sent('save').length, 0);
	assert.equal(p.byId('out-err').classList.contains('on'), true);
}

console.log('hotstring editor saves the odd contents of a field');
