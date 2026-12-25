// tools/test/analyzer-formats/undo_offer.line.test.cjs

/**
 * ==============================================================================
 * MODULE: Undo Offer Tests
 * DESCRIPTION:
 * What undo_offer.js promises: a status line that says a section was restored,
 * puts it back once on « Undo », and withdraws its offer on a later edit.
 *
 * FEATURES & RATIONALE:
 * 1. The page is the small DOM of dom.cjs; the strings show their key and
 *    values.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { load } = require('./load.cjs');
const { createDocument } = require('./dom.cjs');

/** The script on a fresh page, with a section holding a field. */
function page() {
	const document = createDocument();
	const t = (key, values) => (values ? `${key}${JSON.stringify(values)}` : key);
	const window = { LAYOUT_ANALYSIS_INFO: { t } };
	const UNDO = load('undo_offer.js', 'LAYOUT_ANALYSIS_UNDO', { window, document });
	const section = document.createElement('section');
	const field = document.createElement('input');
	const restore = document.createElement('button');
	section.append(field, restore);
	document.body.append(section);
	const line = UNDO.create(section);
	section.append(line.node);
	return { document, UNDO, section, field, restore, line };
}

/** A recorded offer on a page's line. */
function offered(world, name = 'Weights') {
	const undone = [];
	world.line.offer({ name, undo: () => undone.push(name), focus: world.restore });
	return { undone, button: world.line.node.querySelector('button') };
}

/** The line, its offer and the undo itself. */
function offerAndUndo() {
	const world = page();
	const { node } = world.line;
	assert.equal(node.localName, 'p');
	assert.equal(node.className, 'la-undo');
	assert.equal(node.getAttribute('role'), 'status');
	assert.equal(node.textContent, '');

	const { undone, button } = offered(world);
	const restored = 'layout_analysis.undo.restored{"name":"Weights"}';
	assert.equal(node.textContent, `${restored} layout_analysis.undo.button`);
	assert.equal(button.type, 'button');
	assert.equal(button.className, 'la-undo-button');

	button.click();
	assert.deepStrictEqual(undone, ['Weights']);
	assert.equal(node.textContent, 'layout_analysis.undo.undone{"name":"Weights"}');
	assert.equal(node.querySelector('button'), null);
	assert.equal(world.document.activeElement, world.restore);
	button.click();
	assert.deepStrictEqual(undone, ['Weights'], 'one offer is undone once');

	// A restore button that cannot take the focus is left alone.
	for (const focus of [undefined, {}]) {
		let done = 0;
		world.line.offer({ name: 'Forms', undo: () => (done += 1), focus });
		node.querySelector('button').click();
		assert.equal(done, 1);
	}
}

/** A later restore or a clear makes the earlier button do nothing. */
function replaced() {
	const world = page();
	const first = offered(world, 'First');
	const second = offered(world, 'Second');
	first.button.click();
	assert.deepStrictEqual(first.undone, []);
	world.line.clear();
	assert.equal(world.line.node.textContent, '');
	second.button.click();
	assert.deepStrictEqual(second.undone, []);
}

/** An edit of the section withdraws the offer; an event of the line does not. */
function edits() {
	for (const type of ['input', 'change']) {
		const world = page();
		const { undone, button } = offered(world);
		button.fire(type);
		assert.notEqual(world.line.node.textContent, '', `${type} of the line itself`);
		world.field.fire(type);
		assert.equal(world.line.node.textContent, '', type);
		button.click();
		assert.deepStrictEqual(undone, []);
	}
}

/** What the line refuses. */
function refused() {
	const { UNDO, line } = page();
	for (const section of [undefined, null, {}])
		assert.throws(() => UNDO.create(section), /an undo line needs its section/);
	const undo = () => {};
	for (const what of [undefined, null, { name: 'x' }, { name: 'x', undo: 1 }, { undo }])
		assert.throws(() => line.offer(what), /an undo offer needs a name and an undo function/);
	assert.equal(line.node.textContent, '');
}

module.exports = async () => {
	offerAndUndo();
	replaced();
	edits();
	refused();
};
