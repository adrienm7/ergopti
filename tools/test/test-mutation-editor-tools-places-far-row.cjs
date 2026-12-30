// tools/test/test-mutation-editor-tools-places-far-row.cjs

/**
 * ==============================================================================
 * MODULE: Editor — Back to a Hotstring Far Down the List
 * DESCRIPTION:
 * A search or Back draws the first screenful of rows and the others a moment
 * later. Back and Forward looked for their row before it was drawn: beyond the
 * fortieth row they threw, after clearing the search and the categories, and
 * the focus stayed where it was (places-far-row).
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { openEditor, payload, section, entry } = require('./lib/mutation-editor-tools-page.cjs');

const many = Array.from({ length: 90 }, (_, i) => entry(`t${i}`, 'x'));
const page = openEditor(payload([section('one', many), section('two', [entry('z', 'x')])]));
const focused = () => page.document.activeElement.textContent;

page.run('PLACES.visit(0, 75)');
page.run('PLACES.visit(1, 0)');
assert.equal(page.run('PLACES.go(-1)'), true);
assert.equal(focused(), 't75');
assert.equal(page.run('PLACES.go(1)'), true);
assert.equal(focused(), 'z');

// A search of that place that still shows its far row is kept.
const field = page.$('#search-input');
field.value = 't';
page.input(field);
page.wait(1000);
page.run('PLACES.visit(0, 80)');
field.value = '';
page.input(field);
page.run('PLACES.visit(1, 0)');
page.click('#nav-back');
assert.equal(focused(), 't80');
assert.equal(field.value, 't');

console.log('[OK] Back and Forward reach a hotstring far down the list.');
