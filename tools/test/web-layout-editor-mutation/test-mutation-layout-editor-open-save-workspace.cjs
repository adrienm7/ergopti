// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-open-save-workspace.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page, Autosave and Restore
 * DESCRIPTION:
 * The tabs are saved on the device as the user types and come back on reload; a
 * stored workspace that does not read is said, kept and never written over.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot } = require('../lib/mutation-layout-editor-page.cjs');
const { typeOnKey } = require('../lib/mutation-layout-editor-open-save.cjs');

const SAVED = 'Every tab is saved on this device';
const SAVING = 'Saving on this device…';
const RESTORE_FAILED =
	'Your saved tabs could not be restored; they are kept as they are and nothing is saved over them: ';

const status = (page) => ({
	text: page.text('#le-autosave'),
	kind: page.get('#le-autosave').className
});

/** A host store that records what it is given; `behave` answers each save. */
function store(behave = {}) {
	const saved = [];
	return {
		saved,
		load: behave.load || (() => Promise.resolve(null)),
		save: (text) => {
			saved.push(text);
			return behave.save ? behave.save(saved.length) : Promise.resolve();
		},
		persist: behave.persist
	};
}

/** A page whose second save, the one of its first edit, waits for release(). */
async function withSecondSaveHeld() {
	let release;
	const slow = new Promise((resolve) => (release = resolve));
	let calls = 0;
	const workspace = store({ save: () => (++calls === 2 ? slow : Promise.resolve()) });
	const page = await boot({ host: { workspace } });
	await page.advance(1000);
	await typeOnKey(page, 'KeyA', 'é');
	await page.advance(1000);
	return { workspace, page, release };
}

// ================================
// ======= 1/ Saving ==============
// ================================

test('a change is saved after a short delay, and the status says so', async () => {
	const workspace = store();
	const page = await boot({ host: { workspace } });
	await page.advance(1000);
	assert.deepEqual(status(page), { text: SAVED, kind: 'le-autosave saved' });
	const before = workspace.saved.length;
	await page.selectKey('KeyA');
	page.type('#le-text', 'é');
	page.click('#le-apply');
	assert.deepEqual(status(page), { text: SAVING, kind: 'le-autosave saving' });
	await page.advance(299);
	assert.equal(workspace.saved.length, before);
	await page.advance(1);
	assert.equal(workspace.saved.length, before + 1);
	assert.deepEqual(status(page), { text: SAVED, kind: 'le-autosave saved' });
	const stored = JSON.parse(workspace.saved.at(-1));
	assert.deepEqual(
		stored.tabs.map((tab) => tab.dirty),
		[true]
	);
	assert.equal(stored.active, 0);
	assert.equal(stored.tabs[0].text, page.source());
});

test('editing again within the delay writes once', async () => {
	const workspace = store();
	const page = await boot({ host: { workspace } });
	await page.advance(1000);
	const before = workspace.saved.length;
	await typeOnKey(page, 'KeyA', 'é');
	await page.advance(200);
	await typeOnKey(page, 'KeyS', 'ŝ');
	await page.advance(1000);
	assert.equal(workspace.saved.length, before + 1);
});

test('nothing changed, nothing written: a render alone saves nothing', async () => {
	const workspace = store();
	const page = await boot({ host: { workspace } });
	await page.advance(1000);
	const before = workspace.saved.length;
	page.editor.render();
	await page.selectKey('KeyA');
	await page.advance(1000);
	assert.equal(workspace.saved.length, before);
	assert.equal(status(page).text, SAVED);
});

test('a change undone before the delay is not written again', async () => {
	const workspace = store();
	const page = await boot({ host: { workspace } });
	await page.advance(1000);
	await typeOnKey(page, 'KeyA', 'é');
	await page.advance(1000);
	const before = workspace.saved.length;
	await typeOnKey(page, 'KeyA', 'á');
	page.click('#le-undo');
	await page.advance(1000);
	assert.equal(workspace.saved.length, before);
	assert.deepEqual(status(page), { text: SAVED, kind: 'le-autosave saved' });
});

test('flushAutosave writes at once, and so does leaving the page', async () => {
	const workspace = store();
	const page = await boot({ host: { workspace } });
	await page.advance(1000);
	const before = workspace.saved.length;
	await typeOnKey(page, 'KeyA', 'é');
	page.editor.flushAutosave();
	await page.settle();
	assert.equal(workspace.saved.length, before + 1);
	page.window.dispatchEvent(new page.window.Event('pagehide'));
	assert.equal(workspace.saved.length, before + 1);
	await typeOnKey(page, 'KeyS', 'ŝ');
	page.window.dispatchEvent(new page.window.Event('pagehide'));
	assert.equal(workspace.saved.length, before + 2);
});

test('a change made while a save runs is written after it', async () => {
	const { workspace, page, release } = await withSecondSaveHeld();
	await typeOnKey(page, 'KeyS', 'ŝ');
	await page.advance(1000);
	assert.equal(workspace.saved.length, 2);
	assert.equal(status(page).text, SAVING);
	release();
	await page.settle();
	assert.equal(workspace.saved.length, 3);
	assert.equal(JSON.parse(workspace.saved[2]).tabs[0].text, page.source());
	assert.equal(status(page).text, SAVED);
});

test('a change taken back while its save runs writes the former text again', async () => {
	const { workspace, page, release } = await withSecondSaveHeld();
	page.click('#le-undo');
	await page.advance(100);
	release();
	await page.advance(1000);
	assert.equal(JSON.parse(workspace.saved.at(-1)).tabs[0].text, page.source());
});

test('a store that refuses a save says why, and a later save goes through', async () => {
	let refuse = true;
	const workspace = store({
		save: () =>
			refuse ? Promise.reject({ code: 'workspace_store_failed', path: 'quota' }) : Promise.resolve()
	});
	const page = await boot({ host: { workspace } });
	await page.advance(1000);
	assert.equal(status(page).kind, 'le-autosave failed');
	assert.match(status(page).text, /^Not saved on this device: .*\(quota\)$/);
	refuse = false;
	await typeOnKey(page, 'KeyA', 'é');
	assert.equal(status(page).kind, 'le-autosave failed');
	await page.advance(1000);
	assert.deepEqual(status(page), { text: SAVED, kind: 'le-autosave saved' });
});

test('the status warns when the browser may clear the tabs', async () => {
	for (const persist of [
		() => Promise.resolve(false),
		() => Promise.resolve('yes'),
		() => Promise.reject(new Error('no'))
	]) {
		const page = await boot({ host: { workspace: store({ persist }) } });
		await page.advance(1000);
		assert.equal(
			status(page).text,
			`${SAVED} (the browser may clear them when it runs out of space: export a backup)`
		);
	}
	const granted = await boot({
		host: { workspace: store({ persist: () => Promise.resolve(true) }) }
	});
	await granted.advance(1000);
	assert.equal(status(granted).text, SAVED);
});

test('a host that keeps no tabs shows no status', async () => {
	const page = await boot({ host: { workspace: undefined } });
	await typeOnKey(page, 'KeyA', 'é');
	await page.advance(1000);
	assert.equal(page.text('#le-autosave'), '');
});

test('while the stored tabs are read the status says so and nothing is written', async () => {
	let give;
	const workspace = store({ load: () => new Promise((resolve) => (give = resolve)) });
	const page = await boot({ host: { workspace, startFrom: undefined } });
	assert.deepEqual(status(page), { text: 'Restoring your tabs…', kind: 'le-autosave loading' });
	await typeOnKey(page, 'KeyA', 'é');
	page.editor.flushAutosave();
	assert.equal(workspace.saved.length, 0);
	give(null);
	await page.settle();
	await page.advance(1000);
	assert.equal(workspace.saved.length, 1);
});

// ================================
// ======= 2/ Restoring ===========
// ================================

/** A stored workspace made by the page itself: two tabs, the second shown, unsaved. */
async function twoTabs() {
	const page = await boot();
	page.click('#le-tab-add');
	await typeOnKey(page, 'KeyA', 'é');
	await page.advance(1000);
	return { page, text: page.stored() };
}

test('a reload brings back every tab, its unsaved mark and the one shown', async () => {
	const { page, text } = await twoTabs();
	const reloaded = await boot({ workspace: text });
	assert.deepEqual(reloaded.tabs(), page.tabs());
	assert.equal(reloaded.source(), page.source());
	await reloaded.advance(1000);
	assert.equal(reloaded.stored(), text);
	assert.equal(reloaded.message(), null);
});

test('a tab edited before the stored ones arrive stays after them and is shown', async () => {
	const { text } = await twoTabs();
	let give;
	const workspace = store({ load: () => new Promise((resolve) => (give = resolve)) });
	const page = await boot({ host: { workspace, startFrom: undefined } });
	await typeOnKey(page, 'KeyS', 'ŝ');
	const typed = page.source();
	give(text);
	await page.settle();
	assert.equal(page.tabs().length, 3);
	assert.equal(page.tabs()[2].current, true);
	assert.equal(page.source(), typed);
	await page.advance(1000);
	assert.equal(JSON.parse(workspace.saved.at(-1)).tabs.length, 3);
});

test('a stored workspace that does not read is said, kept and never written over', async () => {
	const { text } = await twoTabs();
	const broken = JSON.parse(text);
	broken.tabs[1].text = 'format = "ergopti-layout"\nversion = 9\n';
	const cases = [
		['not json', /\(json\)$/],
		[JSON.stringify(broken), /\(2: source\.layout\)$/]
	];
	for (const [stored, path] of cases) {
		const page = await boot({ workspace: stored });
		assert.equal(page.message().kind, 'error');
		assert.equal(page.message().text.startsWith(RESTORE_FAILED), true, page.message().text);
		assert.match(page.message().text, path);
		assert.equal(status(page).kind, 'le-autosave failed');
		assert.deepEqual(page.tabs(), [{ name: 'My layout (based on Ergopti)', current: true }]);
		await typeOnKey(page, 'KeyA', 'é');
		await page.advance(1000);
		page.editor.flushAutosave();
		assert.equal(page.stored(), stored);
	}
});

test('the restore refusal is translated again when the language arrives', async () => {
	const page = await boot({ workspace: 'x' });
	page.window._i18n_strings['layout_editor.tabs.restore_failed'] = 'Broken: {reason}';
	page.document.dispatchEvent(new page.window.Event('i18n:applied'));
	assert.match(page.message().text, /^Broken: .*\(json\)$/);
});

test('a store that cannot be read at all still opens the start document', async () => {
	const workspace = store({
		load: () => Promise.reject({ code: 'workspace_store_failed', path: 'closed' })
	});
	const page = await boot({ host: { workspace } });
	assert.equal(page.message().kind, 'error');
	assert.match(page.message().text, /\(closed\)$/);
	assert.equal(page.doc().layout.id, 'ergopti_custom');
	await page.advance(1000);
	assert.equal(workspace.saved.length, 0);
});

test('a restored start copy named in another language takes this one’s name', async () => {
	const first = await boot();
	await first.advance(1000);
	const stored = JSON.parse(first.stored());
	stored.tabs[0].text = stored.tabs[0].text.replace(
		'My layout (based on Ergopti)',
		'Ma disposition'
	);
	const page = await boot({ workspace: JSON.stringify(stored) });
	assert.deepEqual(page.tabs(), [{ name: 'My layout (based on Ergopti)', current: true }]);
});

test('a restored tab with another key or an unsaved mark keeps its name', async () => {
	const first = await boot();
	await typeOnKey(first, 'KeyA', 'é');
	await first.advance(1000);
	const stored = JSON.parse(first.stored());
	const renamed = stored.tabs[0].text.replace('My layout (based on Ergopti)', 'Mine');
	for (const dirty of [true, false]) {
		stored.tabs[0] = { text: renamed, dirty };
		const page = await boot({ workspace: JSON.stringify(stored) });
		assert.deepEqual(page.tabs(), [{ name: dirty ? 'Mine •' : 'Mine', current: true }]);
	}
});
