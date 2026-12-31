// tools/test/test-mutation-editor-page-markup.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor — A Section Name Holding Markup
 * DESCRIPTION:
 * The confirmation that deletes a section is written as markup: the section's
 * name, typed or imported from another application, is shown as text in it and
 * never becomes an element of the page.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { openPage, payload, strings } = require('./lib/mutation-editor-page.cjs');

const NAME = '<img src="x" onerror="x()"> & co';
const p = openPage().open(payload([{ name: 'one', description: NAME, entries: [] }]));
p.choose(p.$('.sec-more'), 'delete');

assert.equal(p.byId('confirm-text').querySelectorAll('img').length, 0, 'no element from a name');
assert.equal(
	p.byId('confirm-text').textContent,
	strings['editor.hotstrings.confirm_del_section'].replace('%s', () => NAME)
);

console.log('hotstring editor shows a section name as text');
