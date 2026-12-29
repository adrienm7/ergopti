// tools/test/test-mutation-editor-tools-s6-places.cjs

/**
 * ==============================================================================
 * MODULE: Editor — Two Categories and a Far Hidden Row
 * DESCRIPTION:
 * Runs the real editor page: two categories are enough for the chips, and Back
 * reaches a row far down the list even when the search of its place no longer
 * shows it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { openEditor, payload, section, entry } = require('./lib/mutation-editor-tools-page.cjs');

const two = () => [section('one', [entry('a', 'x')]), section('two', [entry('b', 'y')])];

{
	const page = openEditor(payload(two()));
	assert.equal(page.$('#category-chips').hidden, false);
	assert.equal(page.all('.chip').length, 2);
}

{
	const many = Array.from({ length: 90 }, (_, i) => entry(`t${i}`, 'needle'));
	const page = openEditor(payload([section('one', many), section('two', [entry('z', 'x')])]));
	const field = page.$('#search-input');
	field.value = 'needle';
	page.input(field);
	page.wait(1000);
	page.run('PLACES.visit(0, 80)');
	field.value = '';
	page.input(field);
	page.run('PLACES.visit(1, 0)');
	page.run("D.sections[0].entries[80].output = 'changed'");
	page.click('#nav-back');
	assert.equal(page.document.activeElement.textContent, 't80');
	assert.equal(field.value, '');
}

console.log('[OK] two categories have chips and Back reaches a far hidden row.');
