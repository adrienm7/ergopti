// tools/test/lib/mutation-editor-page-s1-form.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor — A New Hotstring's Form in the Small Page
 * DESCRIPTION:
 * Opens the form of a new hotstring and reads its two rich fields: what they
 * hold, and where the caret is.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { openPage, payload } = require('./mutation-editor-page.cjs');

/** @returns {object} A page with the form of a new hotstring open. */
function newForm() {
	const p = openPage().open(payload([{ name: 'a', description: 'A', entries: [], _exp: true }]));
	p.click(p.$('.btn-add'));
	p.tick(80);
	return p;
}

/** A field's content as texts and tag names. */
const shape = (p, id) =>
	p
		.byId(id)
		.childNodes.filter((n) => !n.dataset?.filler)
		.map((n) => (n.nodeType === 3 ? n.textContent : n.tagName));

/** The one caret of the page, as [container, offset]. */
function caret(p) {
	assert.equal(p.doc.selection.rangeCount, 1, 'the page has a caret');
	const range = p.doc.selection.getRangeAt(0);
	assert.equal(range.collapsed, true);
	return [range.startContainer, range.startOffset];
}

module.exports = { newForm, shape, caret };
