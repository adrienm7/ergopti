// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-question.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page, the Question, the Preserved File and Details
 * DESCRIPTION:
 * How the in-page question is announced, canceled and leaves the focus, what a
 * file kept as imported says and offers, and what an edit of the details can
 * be undone as.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot } = require('../lib/mutation-layout-editor-page.cjs');
const { typeOnKey, exported } = require('../lib/mutation-layout-editor-open-save.cjs');

const attributes = (node, names) =>
	Object.fromEntries(names.map((name) => [name, node.getAttribute(name)]));

/** A page asking whether to give up its unsaved edit, « New » having asked. */
async function asked(host) {
	const page = await boot({ host });
	await typeOnKey(page, 'KeyA', 'é');
	await page.startFrom('blank');
	assert.ok(page.$('#le-confirm'));
	return page;
}

async function preserved(edit = (text) => text) {
	const file = await exported(await boot(), 'macos_iso');
	const page = await boot();
	await page.openFile('k.keylayout', edit(file.bytes.toString()));
	return page;
}

// ================================
// ======= 1/ The question ========
// ================================

test('the question is announced as an alert dialog with named buttons', async () => {
	const page = await asked();
	const dialog = page.get('#le-confirm');
	assert.deepEqual(attributes(dialog, ['class', 'role', 'aria-describedby', 'aria-label']), {
		class: 'le-confirm',
		role: 'alertdialog',
		'aria-describedby': 'le-confirm-text',
		'aria-label': 'Confirm'
	});
	const yes = page.get('#le-confirm-yes');
	const no = page.get('#le-confirm-no');
	assert.deepEqual(
		[yes.textContent, yes.getAttribute('type'), yes.getAttribute('class')],
		['Confirm', 'button', 'primary']
	);
	assert.deepEqual([no.textContent, no.getAttribute('type')], ['Cancel', 'button']);
});

test('Escape cancels the question, and no other key does', async () => {
	const page = await asked();
	const source = page.source();
	const other = page.press('#le-confirm', 'a', { code: 'KeyA' });
	assert.equal(other.defaultPrevented, false);
	assert.ok(page.$('#le-confirm'));
	const escape = page.press('#le-confirm', 'Escape', { code: 'Escape' });
	assert.equal(escape.defaultPrevented, true);
	assert.equal(page.$('#le-confirm'), null);
	assert.equal(page.source(), source);
});

test('canceling takes the question away and gives the focus back to what asked', async () => {
	const page = await preserved();
	page.click('#le-convert');
	assert.equal(page.active.id, 'le-confirm-no');
	page.click('#le-confirm-no');
	assert.equal(page.$('#le-confirm'), null);
	assert.equal(page.active.id, 'le-convert');
	assert.equal(page.active.isConnected, true);
});

test('canceling after the focus went elsewhere leaves it there', async () => {
	const page = await preserved();
	page.click('#le-convert');
	const elsewhere = page.document.createElement('button');
	page.document.body.append(elsewhere);
	page.click('#le-confirm-no', {});
	assert.equal(page.active.id, 'le-convert');
	page.click('#le-convert');
	const no = page.get('#le-confirm-no');
	elsewhere.focus();
	page.fire(no, 'click');
	assert.equal(page.active, elsewhere);
});

test('a question nothing focused asked for is canceled without moving the focus', async () => {
	const page = await preserved();
	page.active.blur();
	page.fire('#le-convert', 'click');
	page.click('#le-confirm-no');
	assert.equal(page.$('#le-confirm'), null);
	assert.equal(page.active, page.document.body);
});

test('the focus is given back without scrolling the page', async () => {
	const page = await preserved();
	page.click('#le-convert');
	const prototype = Object.getPrototypeOf(page.get('#le-confirm-no'));
	const focus = prototype.focus;
	const calls = [];
	prototype.focus = function (options) {
		calls.push([this.id, options && { ...options }]);
		return focus.call(this, options);
	};
	try {
		page.fire('#le-confirm-no', 'click');
	} finally {
		prototype.focus = focus;
	}
	assert.deepEqual(calls.at(-1), ['le-convert', { preventScroll: true }]);
});

test('a layout of this editor says its messages politely and offers no conversion', async () => {
	const page = await boot({ host: { onClose: () => {} } });
	assert.equal(page.$('#le-preserved'), null);
	await typeOnKey(page, 'KeyA', 'é');
	page.click('#le-save');
	await page.settle();
	assert.equal(page.get('#le-message').getAttribute('role'), 'status');
	assert.equal(page.get('#le-close').parentNode.getAttribute('class'), 'le-toolbar-close');
});

// ====================================
// ======= 2/ A preserved file ========
// ====================================

test('a file kept as imported says so and offers its conversion', async () => {
	const page = await preserved();
	const note = page.get('#le-preserved');
	assert.deepEqual(attributes(note, ['class', 'role']), { class: 'le-preserved', role: 'note' });
	assert.equal(note.querySelector('p').textContent, page.t('layout_editor.preserved_note'));
	const convert = page.get('#le-convert');
	assert.equal(convert.textContent, page.t('layout_editor.btn.convert'));
	assert.equal(convert.getAttribute('type'), 'button');
	page.click(convert);
	assert.equal(page.question(), page.t('layout_editor.convert_confirm'));
});

test('a refused exact conversion adds the approximate one, which asks its own question', async () => {
	const page = await preserved((text) => text.replace('defaultIndex="0"', 'defaultIndex="1"'));
	assert.equal(page.$('#le-convert-approximate'), null);
	page.click('#le-convert');
	page.answer(true);
	const approximate = page.get('#le-convert-approximate');
	assert.equal(approximate.textContent, page.t('layout_editor.btn.convert_approximate'));
	assert.equal(approximate.getAttribute('type'), 'button');
	page.click(approximate);
	assert.equal(page.question(), page.t('layout_editor.convert_approximate_confirm'));
	page.answer(true);
	assert.equal(page.get('#le-lost').getAttribute('class'), 'le-lost');
});

// ============================
// ======= 3/ Details =========
// ============================

test('a description, an author and a keyboard are each undone as their own edit', async () => {
	const edits = [
		['#le-author', 'type', 'Ada', (doc) => doc.layout.author, 'edit_history.step.details'],
		[
			'#le-description',
			'type',
			'Mine',
			(doc) => doc.layout.description,
			'edit_history.step.details'
		],
		['#le-keyboard', 'choose', null, (doc) => doc.physical.keyboard, 'edit_history.step.keyboard']
	];
	for (const [selector, how, value, read, step] of edits) {
		const page = await boot();
		await page.openTool('details');
		// The keyboard is whichever the list offers first after « standard ».
		const chosen = value ?? page.get(selector).options[1].value;
		page[how](selector, chosen);
		assert.equal(read(page.doc()), chosen, selector);
		const label = page.t(step);
		assert.notEqual(label, step);
		assert.ok(page.get('#le-undo').getAttribute('title').includes(label), selector);
	}
});
