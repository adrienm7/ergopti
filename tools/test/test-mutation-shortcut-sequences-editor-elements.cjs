// tools/test/test-mutation-shortcut-sequences-editor-elements.cjs

/**
 * ==============================================================================
 * MODULE: Shortcut Sequence Editor, The Elements Drawn
 * DESCRIPTION:
 * Checks that the editor page draws real controls (a label is a label, a list
 * item a list item), that a list is emptied before it is filled again, and
 * what its word helpers answer for the values the page never writes itself.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { hostState, binding, loadEditor } = require('./support/shortcut-sequences-page.cjs');

const tags = (nodes) => nodes.map((node) => node.tagName);

test('one composed step is a fieldset of legend, check boxes and a labeled list', () => {
	const page = loadEditor(hostState());
	const [item] = page.el('steps').children;
	assert.equal(item.tagName, 'LI');
	const [box] = item.children;
	assert.equal(box.tagName, 'FIELDSET');
	assert.deepEqual(tags(box.children), ['LEGEND', 'P', 'P']);
	const [, modifiers, keys] = box.children;
	assert.deepEqual(tags(modifiers.children), ['SPAN', 'SPAN', 'SPAN', 'SPAN']);
	assert.deepEqual(tags(modifiers.children[0].children), ['INPUT', 'LABEL']);
	assert.deepEqual(tags(keys.children), ['LABEL', 'SELECT']);
	assert.equal(keys.children[1].children[0].tagName, 'OPTION');
});

test('the two keys of a release are list items with a labeled list each', () => {
	const page = loadEditor(hostState());
	page.choose('kind', 'release');
	for (const item of page.el('steps').children) {
		assert.equal(item.tagName, 'LI');
		assert.deepEqual(tags(item.children), ['LABEL', 'SELECT']);
		assert.deepEqual(tags(item.children[1].children), ['OPTION', 'OPTION', 'OPTION']);
	}
});

test('a list drawn again holds only its new content', () => {
	const page = loadEditor(hostState({ bindings: [binding('double-shift')] }));
	page.send(hostState());
	assert.equal(page.text('bindings'), '');
	assert.equal(page.text('draft-problems'), '');
});

test('an element takes a role as an attribute', () => {
	const page = loadEditor(hostState());
	const node = page.window.ShortcutSequenceWords.make('div', {
		role: 'alert',
		'aria-live': 'polite',
		className: 'note'
	});
	assert.equal(node.getAttribute('role'), 'alert');
	assert.equal(node.getAttribute('aria-live'), 'polite');
	assert.equal(node.className, 'note');
});

test('a step the grammar refuses is named as written', () => {
	const page = loadEditor(hostState());
	const { stepsLabel } = page.window.ShortcutSequenceWords;
	assert.equal(stepsLabel(['hyper_k', 'w']), 'hyper_k, W');
});

test('the applications of a shortcut that works everywhere are not read', () => {
	const page = loadEditor(hostState({ bindings: [binding('double-shift', { apps: [''] })] }));
	const problems = page.el('bindings').children[0].children[2];
	assert.deepEqual(problems.children.length, 0);
});

test('a row of the list is built of its own kinds of element', () => {
	const page = loadEditor(
		hostState({ bindings: [binding('double-primary_k', { scope: 'only', apps: ['code'] })] })
	);
	const [row] = page.el('bindings').children;
	assert.equal(row.tagName, 'LI');
	assert.deepEqual(tags(row.children), ['P', 'P', 'UL', 'P', 'DETAILS']);
	assert.deepEqual(tags(row.children[3].children), ['BUTTON', 'BUTTON']);
	const panel = row.children[4];
	assert.deepEqual(tags(panel.children), ['SUMMARY', 'P', 'P', 'P', 'BUTTON']);
	const [, swallow, scope, apps] = panel.children;
	assert.deepEqual(tags(swallow.children), ['INPUT', 'LABEL']);
	assert.deepEqual(tags(scope.children), ['LABEL', 'SELECT']);
	assert.deepEqual(tags(apps.children), ['LABEL', 'INPUT', 'SPAN']);
});

test('the problems of a row and of a draft are list items', () => {
	const page = loadEditor(hostState({ bindings: [binding('seq-primary_k')] }));
	assert.equal(page.el('bindings').children[0].children[2].children[0].tagName, 'LI');
	page.choose('step-0-key', 'a');
	assert.deepEqual(tags(page.el('draft-problems').children), ['LI']);
});

test('a group is a list item with a labeled text field', () => {
	const page = loadEditor(hostState({ bindings: [binding('seq-primary_k-w-v')] }));
	const [item] = page.el('groups').children;
	assert.equal(item.tagName, 'LI');
	assert.deepEqual(tags(item.children), ['LABEL', 'INPUT']);
});
