// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-fix-clipboard.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — An Empty Clipboard and a Copied Empty Key
 * DESCRIPTION:
 * Before any copy, pasting does nothing. After copying a key that does nothing,
 * pasting clears the target, from the keyboard and from the « Paste » button.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const keys = require('../lib/mutation-layout-editor-keys.cjs');

const { onKey, mapping, undoStep } = keys;

// An arrow key: the default layout maps nothing there.
const EMPTY = 'ArrowLeft';

test('Ctrl+V or Cmd+V before any copy leaves the focused key as it is', async () => {
	const page = await onKey('KeyD');
	const before = mapping(page, 'KeyD');
	assert.ok(before);
	for (const modifiers of [{ ctrl: true }, { meta: true }]) {
		page.press(page.key('KeyD'), 'v', modifiers);
		assert.deepEqual(mapping(page, 'KeyD'), before);
	}
	assert.equal(undoStep(page), '');
	assert.equal(page.get('#le-paste').disabled, true);
});

test('after copying a key that does nothing, « Paste » clears the target', async () => {
	const page = await onKey(EMPTY);
	assert.equal(mapping(page, EMPTY), undefined);
	page.click('#le-copy');
	await page.selectKey('KeyD');
	assert.equal(page.get('#le-paste').disabled, false);
	page.click('#le-paste');
	assert.equal(mapping(page, 'KeyD'), undefined);
});

test('after copying a key that does nothing, Ctrl+V clears the target', async () => {
	const page = await onKey(EMPTY);
	page.press(page.key(EMPTY), 'c', { ctrl: true });
	page.press(page.key('KeyD'), 'v', { ctrl: true });
	assert.equal(mapping(page, 'KeyD'), undefined);
});
