// tools/test/ui-pages/fixes/studio-tabs-keyboard-return.test.cjs

/**
 * ==============================================================================
 * MODULE: Studio Tabs Keyboard Return
 * DESCRIPTION:
 * The analyser tab holds the Comparer and the Optimiser. Its keys come back to
 * the page last shown there, as a click does (studio-tab-keys-optimiser).
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { loadPage } = require('../support/mutation-layout-editor-window-page.cjs');

const PANELS = {
	edit: 'layout-editor',
	compare: 'studio-comparer',
	optimize: 'studio-optimizer'
};

/** The names of the panels a page shows. */
const visible = (page) =>
	Object.keys(PANELS).filter((name) => page.elements[PANELS[name]].hidden === false);

/** A page that showed `analyser`, then came back to the editor tab. */
function returned(analyser) {
	const page = loadPage();
	page.flush();
	page.window.studioTab(analyser);
	page.elements['studio-tab-edit'].dispatch('click');
	assert.deepEqual(visible(page), ['edit']);
	return page;
}

/** Presses a key on a tab. */
const press = (page, tab, key) =>
	page.elements['studio-tab-' + tab].dispatch('keydown', { key, preventDefault() {} });

for (const analyser of ['optimize', 'compare'])
	test(`the keys come back to ${analyser} where the analyser tab was left`, () => {
		const clicked = returned(analyser);
		clicked.elements['studio-tab-compare'].dispatch('click');
		assert.deepEqual(visible(clicked), [analyser]);
		for (const key of ['ArrowRight', 'ArrowLeft', 'End']) {
			const page = returned(analyser);
			press(page, 'edit', key);
			assert.deepEqual(visible(page), [analyser], key);
			assert.equal(page.elements['studio-tab-compare'].focused, 1, key);
			assert.equal(page.elements['studio-tab-compare'].attributes['aria-selected'], 'true', key);
		}
	});

test('End on the analyser tab keeps the page it shows', () => {
	const page = loadPage();
	page.flush();
	page.window.studioTab('optimize');
	press(page, 'compare', 'End');
	assert.deepEqual(visible(page), ['optimize']);
	press(page, 'compare', 'Home');
	assert.deepEqual(visible(page), ['edit']);
});
