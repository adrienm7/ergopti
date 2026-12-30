// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-tab-bar.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page, the Tab Bar
 * DESCRIPTION:
 * What each open layout's tab says and offers: which one is shown, whether it
 * has unsaved changes, how it is renamed, duplicated and closed, and the
 * buttons that add, import and paste layouts.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot } = require('../lib/mutation-layout-editor-page.cjs');
const { typeOnKey } = require('../lib/mutation-layout-editor-open-save.cjs');

const DUPLICATE_ICON =
	'M6 2.5h6.5a1 1 0 0 1 1 1V10M3.5 5.5h6a1 1 0 0 1 1 1v6a1 1 0 0 1-1 1h-6a1 1 0 0 1-1-1v-6a1 1 0 0 1 1-1z';
const CLOSE_ICON = 'M4.5 4.5l7 7M11.5 4.5l-7 7';
const ADD_ICON = 'M8 3v10M3 8h10';
const RENAME_HINT = '(double-click or F2 to rename)';

const blank = () => boot({ host: { startFrom: undefined, workspace: undefined } });

/** Two tabs, the second one shown. */
async function twoTabs() {
	const page = await blank();
	page.click('#le-tab-add');
	await page.settle();
	return page;
}

const attributes = (node, names) =>
	Object.fromEntries(names.map((name) => [name, node.getAttribute(name)]));

/** The icon a tab button draws. */
const icon = (button) => button.querySelector('svg.le-tab-icon path').getAttribute('d');

// =====================================
// ======= 1/ The open layouts =========
// =====================================

test('only the shown layout is marked, in the list and for a screen reader', async () => {
	const page = await twoTabs();
	const items = page.$$('.le-layout-tab-item');
	assert.deepEqual(
		items.map((item) => item.className),
		['le-layout-tab-item', 'le-layout-tab-item active']
	);
	assert.deepEqual(
		page.$$('.le-layout-tab').map((tab) => tab.getAttribute('aria-current')),
		['false', 'true']
	);
	assert.deepEqual(
		page.$$('.le-layout-tab').map((tab) => tab.getAttribute('type')),
		['button', 'button']
	);
});

test('a tab says whether it has unsaved changes and how to rename it', async () => {
	const page = await twoTabs();
	await typeOnKey(page, 'KeyA', 'é');
	const [clean, edited] = page.$$('.le-layout-tab');
	assert.equal(clean.getAttribute('title'), `No unsaved changes ${RENAME_HINT}`);
	assert.equal(edited.getAttribute('title'), `Unsaved changes ${RENAME_HINT}`);
	assert.equal(clean.getAttribute('aria-keyshortcuts'), 'F2');
	assert.ok(!clean.textContent.includes('•'));
	assert.ok(edited.textContent.endsWith(' •'));
});

test('F2 renames in place, another key does not', async () => {
	const page = await twoTabs();
	const other = page.press('.le-layout-tab[data-tab="1"]', 'a', { code: 'KeyA' });
	assert.equal(other.defaultPrevented, false);
	assert.equal(page.$$('.le-layout-tab').length, 2);
	const rename = page.press('.le-layout-tab[data-tab="1"]', 'F2', { code: 'F2' });
	assert.equal(rename.defaultPrevented, true);
	assert.equal(page.$$('.le-layout-tab').length, 1);
});

// ====================================
// ======= 2/ Its buttons =============
// ====================================

test('each tab can be duplicated and closed, each button named for its layout', async () => {
	const page = await twoTabs();
	const name = page.$$('.le-layout-tab')[0].textContent;
	const duplicate = page.get('[data-duplicate-tab="0"]');
	assert.deepEqual(attributes(duplicate, ['type', 'class', 'aria-label', 'title']), {
		type: 'button',
		class: 'le-tab-icon-button le-layout-tab-duplicate',
		'aria-label': page.t('layout_analysis.mine.duplicate_named', { name }),
		title: page.t('layout_analysis.mine.duplicate_named', { name })
	});
	assert.equal(icon(duplicate), DUPLICATE_ICON);
	const close = page.get('[data-close-tab="0"]');
	assert.deepEqual(attributes(close, ['type', 'class', 'aria-label', 'title']), {
		type: 'button',
		class: 'le-tab-icon-button le-layout-tab-close',
		'aria-label': page.t('layout_editor.tabs.close', { name }),
		title: page.t('layout_editor.tabs.close', { name })
	});
	assert.equal(icon(close), CLOSE_ICON);
});

test('the list of layouts ends with a button that adds one', async () => {
	const page = await blank();
	const header = page.get('#le-layout-tabs');
	assert.equal(header.localName, 'header');
	assert.equal(header.className, 'le-layout-tabs');
	const list = header.querySelector('.le-layout-tab-list');
	assert.equal(list.querySelector('ul').getAttribute('aria-label'), 'Open layouts');
	const add = page.get('#le-tab-add');
	assert.deepEqual(attributes(add, ['type', 'class', 'aria-label', 'title']), {
		type: 'button',
		class: 'le-layout-tab-add',
		'aria-label': page.t('layout_editor.tabs.add'),
		title: page.t('layout_editor.tabs.add')
	});
	assert.equal(icon(add), ADD_ICON);
});

test('import opens a file picker that accepts several layout files', async () => {
	const page = await blank();
	const input = page.get('#le-tabs-import-file');
	assert.equal(input.getAttribute('type'), 'file');
	assert.ok(input.multiple);
	assert.ok(input.hidden);
	assert.match(input.getAttribute('accept'), /\.toml/);
	assert.equal(input.getAttribute('aria-label'), page.t('layout_editor.tabs.import'));
	page.click('#le-tabs-import');
	assert.equal(page.pickers.at(-1), input);
});
