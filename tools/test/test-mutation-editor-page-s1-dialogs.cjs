// tools/test/test-mutation-editor-page-s1-dialogs.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor — Stacked Dialogs and Their Errors
 * DESCRIPTION:
 * Closing one dialog of a stack leaves the others as they were: the page behind
 * stays unreachable, the errors of a form stay shown until that form closes,
 * and a warning is named by its heading again after a plain question.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { openPage, entry, payload } = require('./lib/mutation-editor-page.cjs');

const page = () =>
	openPage().open(
		payload([{ name: 'a', description: 'A', entries: [entry('t', 'x')], _exp: true }])
	);
const inert = (p, selector) => p.$(selector).hasAttribute('inert');
const save = (p) => p.click(p.$('#entry-modal button[onclick="saveEntry(false)"]'));
const newForm = (p) => {
	p.click(p.$('.btn-add'));
	p.tick(80);
};

// Scripts are never made inert.
{
	const p = page();
	p.run("showAlert('x')");
	const scripts = p.doc.body.children.filter((node) => node.tagName === 'SCRIPT');
	assert.ok(scripts.length > 0);
	assert.deepEqual(
		scripts.filter((node) => node.hasAttribute('inert')),
		[]
	);
	assert.equal(inert(p, 'main'), true);
}

// Closing a dialog that is not open leaves the open one in charge.
{
	const p = page();
	p.run('showAddSec()');
	p.run("showAlert('x')");
	p.run("closeModal('entry-modal')");
	assert.equal(inert(p, 'main'), true);
	assert.equal(inert(p, '#msg-modal'), false);
}

// Closing the dialog under an alert takes that one only off the stack.
{
	const p = page();
	p.run('showAddSec()');
	p.run("showAlert('x')");
	p.run("closeModal('sec-modal')");
	assert.equal(inert(p, 'main'), true, 'the alert is still open');
	assert.equal(inert(p, '#msg-modal'), false);
}

// An alert closing over a form keeps the errors of the form, which clear when it closes.
{
	const p = page();
	newForm(p);
	save(p);
	const said = p.text('trig-err');
	assert.notEqual(said, '');
	p.run("showAlert('x')");
	p.run("closeModal('msg-modal')");
	assert.equal(p.text('trig-err'), said);
	p.run("closeModal('entry-modal')");
	assert.equal(p.text('trig-err'), '');
	assert.equal(p.byId('e-trig').classList.contains('field-error'), false);
}

// The same for the section form.
{
	const p = page();
	p.run('showAddSec()');
	p.click(p.$('#sec-modal button[onclick="saveSec()"]'));
	const said = p.text('sec-id-err');
	assert.notEqual(said, '');
	p.run("showAlert('x')");
	p.run("closeModal('msg-modal')");
	assert.equal(p.text('sec-id-err'), said);
}

// The error class is a token a browser accepts.
{
	const p = page();
	newForm(p);
	const field = p.byId('e-trig');
	const list = Object.getOwnPropertyDescriptor(Object.getPrototypeOf(field), 'classList');
	Object.defineProperty(field, 'classList', {
		get() {
			const real = list.get.call(field);
			const strict =
				(method) =>
				(...names) => {
					assert.ok(!names.includes(''), 'SyntaxError: the token must not be empty');
					return real[method](...names);
				};
			return { ...real, add: strict('add'), remove: strict('remove') };
		}
	});
	save(p);
	assert.equal(field.getAttribute('class').split(' ').includes('field-error'), true);
}

// A warning after a plain question is named by its heading again.
{
	const p = page();
	const dialog = p.$('[role="alertdialog"][aria-describedby="confirm-text"]');
	p.choose(p.$('.sec-more'), 'delete');
	assert.equal(dialog.getAttribute('aria-labelledby'), null);
	p.click('confirm-cancel');
	newForm(p);
	p.type('e-trig', 't');
	p.type('e-out', 'y');
	save(p);
	assert.equal(dialog.getAttribute('aria-labelledby'), 'confirm-title');
	assert.equal(p.byId('confirm-title').hidden, false);
}

console.log('hotstring editor keeps stacked dialogs apart');
