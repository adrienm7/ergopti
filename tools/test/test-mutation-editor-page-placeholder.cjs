// tools/test/test-mutation-editor-page-placeholder.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor — Placeholder of the Replacement
 * DESCRIPTION:
 * The « type the replacement » hint shows over an empty field only. A field
 * holding only a line break, a replacement of its own, showed the hint over it
 * on the three systems that show this page.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { openPage, entry, payload } = require('./lib/mutation-editor-page.cjs');

const p = openPage().open(
	payload([{ name: 'a', description: 'Alpha', entries: [entry('nl', '{Enter}')], _exp: true }])
);
const hint = () => p.byId('e-out-ph').style.display;

p.click(p.$('.btn-add'));
assert.equal(hint(), 'block', 'an empty field shows the hint');
p.byId('e-out').replaceChildren(p.doc.createElement('br'));
p.fire('e-out', 'input', {});
assert.equal(hint(), 'block', 'the break a browser leaves in an emptied field is nothing');
p.press('e-out', 'Enter');
assert.equal(hint(), 'none', 'a line break the user typed is content');
p.click(p.$('#entry-modal button[onclick="closeModal(\'entry-modal\')"]'));

p.click(p.$('.trig-lbl'));
assert.equal(hint(), 'none', 'a stored line break is content');

console.log('hotstring editor shows the placeholder over an empty field only');
