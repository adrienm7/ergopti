// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-tab-arrows.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page, the Keys of the Tab Bar
 * DESCRIPTION:
 * The arrow keys, Home and End move the focus between the open layouts, round
 * from one end to the other; a held modifier or another key is left alone.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot } = require('../lib/mutation-layout-editor-page.cjs');

const TAB_COUNT = 4;

/** A page with four open layouts, too many for two wrong steps to agree. */
async function fourTabs() {
	const page = await boot({ host: { startFrom: undefined, workspace: undefined } });
	for (let count = 1; count < TAB_COUNT; count += 1) {
		page.click('#le-tab-add');
		await page.settle();
	}
	assert.equal(page.$$('.le-layout-tab').length, TAB_COUNT);
	return page;
}

/** Presses a key on a focused tab; says which tab has the focus and if the key was taken. */
function pressOn(page, index, key, held) {
	const tab = page.get(`.le-layout-tab[data-tab="${index}"]`);
	tab.focus();
	let taken = null;
	tab.addEventListener('keydown', (event) => {
		taken = event.defaultPrevented;
	});
	page.press(tab, key, held);
	return [page.active.getAttribute('data-tab'), taken];
}

test('the arrows go round the open layouts, Home and End go to the ends', async () => {
	const page = await fourTabs();
	for (const [from, key, to] of [
		[0, 'ArrowRight', '1'],
		[1, 'ArrowRight', '2'],
		[3, 'ArrowRight', '0'],
		[2, 'ArrowLeft', '1'],
		[0, 'ArrowLeft', '3'],
		[2, 'Home', '0'],
		[1, 'End', '3']
	]) {
		assert.deepEqual(pressOn(page, from, key), [to, true], `${key} on ${from}`);
	}
});

test('a held modifier or another key leaves the focus on its tab', async () => {
	const page = await fourTabs();
	for (const modifier of ['alt', 'ctrl', 'meta', 'shift']) {
		assert.deepEqual(pressOn(page, 1, 'ArrowRight', { [modifier]: true }), ['1', false], modifier);
	}
	assert.deepEqual(pressOn(page, 1, 'ArrowDown'), ['1', false]);
});
