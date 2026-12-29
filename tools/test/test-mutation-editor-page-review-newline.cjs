// tools/test/test-mutation-editor-page-review-newline.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor — A Line Break at the End Stays There
 * DESCRIPTION:
 * A browser draws no line after a last BR and puts the next typed text before
 * it: « ab », Enter, « cd » was saved as « abcd{Enter} ». The field therefore
 * keeps a filler BR after a final break, and the filler is never saved, even
 * once something follows it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { openPage, entry, payload } = require('./lib/mutation-editor-page.cjs');

const section = (entries) => payload([{ name: 'a', description: 'Alpha', entries, _exp: true }]);
const save = (p) => p.click(p.$('#entry-modal button[onclick="saveEntry(false)"]'));
const lastSaved = (p) => p.sent('save').at(-1).sections.a.entries.at(-1);
const lastChild = (field) =>
	field.childNodes.filter((n) => n.nodeType !== 3 || n.data !== '').at(-1);
const isFiller = (node) => !!node && node.tagName === 'BR' && !node.dataset.enter;

/** A new hotstring « t », its replacement typed up to a final Enter. */
function typedThenEnter() {
	const p = openPage().open(section([]));
	p.click(p.$('.btn-add'));
	p.tick(80);
	p.type('e-trig', 't');
	p.type('e-out', 'ab');
	p.press('e-out', 'Enter');
	return p;
}

// Enter at the end leaves something after the break for the caret to sit on.
{
	const p = typedThenEnter();
	const field = p.byId('e-out');
	assert.ok(isFiller(lastChild(field)), 'a filler follows the final break');
	const range = p.doc.selection.getRangeAt(0);
	assert.equal(range.startContainer, field);
	assert.equal(
		field.childNodes[range.startOffset - 1].dataset.enter,
		'true',
		'the caret is between the break and the filler'
	);
	save(p);
	assert.equal(lastSaved(p).output, 'ab{Enter}', 'the filler is not saved');
}

// Whatever ends up after the filler, it is never a second line break.
{
	const p = typedThenEnter();
	const field = p.byId('e-out');
	field.appendChild(p.doc.createTextNode('cd'));
	save(p);
	assert.equal(lastSaved(p).output, 'ab{Enter}cd');
}

// A stored replacement that ends with a break opens with the same room, and
// saves unchanged.
{
	for (const [output, template] of [
		['ab{Enter}', false],
		['ab{enter}', true]
	]) {
		const p = openPage().open(section([entry('t', output, { template })]));
		p.click(p.$$('.trig-lbl')[0]);
		assert.ok(isFiller(lastChild(p.byId('e-out'))), output);
		save(p);
		assert.equal(lastSaved(p).output, output);
	}
}

// No filler where the replacement does not end with a break.
{
	const p = openPage().open(section([entry('t', 'a{Enter}b')]));
	p.click(p.$$('.trig-lbl')[0]);
	assert.equal(p.$$('#e-out br').length, 1);
}

// A suggestion picked with the mouse sends no key or input event after it: the
// filler has to come with the break itself.
{
	const p = openPage().open(section([]));
	p.click(p.$('.btn-add'));
	p.tick(80);
	p.type('e-out', 'ab{ent');
	p.fire(p.$('.ac-item'), 'mousedown', {});
	assert.ok(isFiller(lastChild(p.byId('e-out'))), 'after a clicked suggestion');
}

console.log('hotstring editor keeps a final line break final');
