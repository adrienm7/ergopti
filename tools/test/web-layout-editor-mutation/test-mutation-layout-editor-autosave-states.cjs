// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-autosave-states.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page, Saving While the User Goes On
 * DESCRIPTION:
 * An edit made while a save runs is written right after it, a refused save is
 * not retried on its own, and stored tabs that arrive late keep what the user
 * was typing and show the tab that was shown, without writing it back.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot } = require('../lib/mutation-layout-editor-page.cjs');
const { typeOnKey } = require('../lib/mutation-layout-editor-open-save.cjs');

const DELAY = 300;

const status = (page) => ({
	text: page.text('#le-autosave'),
	kind: page.get('#le-autosave').className
});
const saving = (page) => ({
	text: page.t('layout_editor.tabs.autosave.saving'),
	kind: 'le-autosave saving'
});
const saved = (page) => ({
	text: page.t('layout_editor.tabs.autosave.saved'),
	kind: 'le-autosave saved'
});

/** A promise and the two ways to settle it. */
function deferred() {
	const out = {};
	out.promise = new Promise((resolve, reject) => Object.assign(out, { resolve, reject }));
	return out;
}

/** A page whose host holds every save from the second on until the test settles it. */
async function held() {
	const saves = [];
	const workspace = {
		load: () => Promise.resolve(null),
		save: (text) => {
			const wait = deferred();
			saves.push({ text, ...wait });
			if (saves.length === 1) wait.resolve();
			return wait.promise;
		}
	};
	const page = await boot({ host: { workspace } });
	await page.advance(1000);
	assert.equal(saves.length, 1);
	return { page, saves };
}

// =====================================
// ======= 1/ During a save ============
// =====================================

test('an edit made while a save runs is written as soon as it ends', async () => {
	const { page, saves } = await held();
	await typeOnKey(page, 'KeyA', 'é');
	await page.advance(DELAY);
	assert.equal(saves.length, 2);
	await typeOnKey(page, 'KeyB', 'ç');
	saves[1].resolve();
	await page.settle();
	assert.equal(saves.length, 3);
	assert.equal(saves[2].text.includes('ç'), true);
	assert.deepEqual(status(page), saving(page));
	saves[2].resolve();
	await page.settle();
	assert.deepEqual(status(page), saved(page));
});

test('a later refused save waits for the next edit instead of being retried', async () => {
	const { page, saves } = await held();
	await typeOnKey(page, 'KeyA', 'é');
	await page.advance(DELAY);
	await typeOnKey(page, 'KeyB', 'ç');
	saves[1].resolve();
	await page.settle();
	saves[2].resolve();
	await page.settle();
	await typeOnKey(page, 'KeyC', 'à');
	await page.advance(DELAY);
	assert.equal(saves.length, 4);
	saves[3].reject(new Error('quota'));
	await page.settle();
	await page.advance(1000);
	assert.equal(saves.length, 4);
	assert.equal(page.get('#le-autosave').className, 'le-autosave failed');
});

test('saving again after a refusal says so while it runs', async () => {
	const { page, saves } = await held();
	await typeOnKey(page, 'KeyA', 'é');
	await page.advance(DELAY);
	saves[1].reject(new Error('quota'));
	await page.settle();
	await typeOnKey(page, 'KeyB', 'ç');
	await page.advance(DELAY);
	assert.equal(saves.length, 3);
	assert.deepEqual(status(page), saving(page));
});

// =========================================
// ======= 2/ Tabs that arrive late ========
// =========================================

/** The workspace text of two layouts, the first one shown. */
async function storedTwoTabs() {
	const texts = [];
	const workspace = {
		load: () => Promise.resolve(null),
		save: (text) => Promise.resolve(void texts.push(text))
	};
	const page = await boot({ host: { workspace } });
	page.click('#le-tab-add');
	await page.settle();
	page.click('[data-tab="0"]');
	await page.advance(1000);
	return texts.at(-1);
}

test('restored tabs come back on the tab shown, saved, and are not written back', async () => {
	const text = await storedTwoTabs();
	const writes = [];
	const workspace = {
		load: () => Promise.resolve(text),
		save: (next) => Promise.resolve(void writes.push(next))
	};
	const page = await boot({ host: { workspace } });
	assert.deepEqual(
		page.tabs().map((tab) => tab.current),
		[true, false]
	);
	assert.deepEqual(status(page), saved(page));
	await page.advance(1000);
	assert.deepEqual(writes, []);
});

test('a name being typed when the stored tabs arrive is kept in its own tab', async () => {
	const text = await storedTwoTabs();
	const load = deferred();
	const workspace = { load: () => load.promise, save: () => Promise.resolve() };
	const page = await boot({ host: { workspace, startFrom: undefined } });
	await page.openTool('details');
	page.type('#le-name', 'Half typed', { change: false });
	// As a browser does: a changed field that loses the focus commits its value.
	const field = page.get('#le-name');
	field.addEventListener('blur', () => page.fire(field, 'change'));
	load.resolve(text);
	await page.settle();
	const names = page.tabs().map((tab) => tab.name);
	assert.equal(names.length, 3);
	assert.match(names[2], /^Half typed/);
});
