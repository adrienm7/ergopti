// tools/test/test-mutation-editor-page-escape.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor — Escape Closes One Thing at a Time
 * DESCRIPTION:
 * With the command suggestions open in the replacement field, Escape closes the
 * suggestions only: the key also reached the form, which closed and lost
 * everything typed in it, on the three systems that show this page.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { openPage, payload } = require('./lib/mutation-editor-page.cjs');

const p = openPage().open(payload([{ name: 'a', description: 'Alpha', entries: [], _exp: true }]));
p.click(p.$('.btn-add'));
p.tick(80);
p.type('e-trig', 'x');
p.type('e-out', 'typed {le');
const open = (id) => p.byId(id).classList.contains('on');
assert.equal(open('ac-popup'), true);

p.press('e-out', 'Escape');
assert.equal(open('ac-popup'), false, 'the suggestions close');
assert.equal(open('entry-modal'), true, 'the form stays open');
assert.equal(p.byId('e-out').textContent, 'typed {le', 'with what was typed');

p.press('e-out', 'Escape');
assert.equal(open('entry-modal'), false, 'a second Escape closes the form');

console.log('hotstring editor closes one thing per Escape');
