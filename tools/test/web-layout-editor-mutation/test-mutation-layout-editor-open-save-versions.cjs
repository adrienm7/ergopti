// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-open-save-versions.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page, Versions
 * DESCRIPTION:
 * Named snapshots of a tab's layout: saved with the tab, compared key by key,
 * restored as one step Undo takes back, or deleted after a question.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot } = require('../lib/mutation-layout-editor-page.cjs');
const { typeOnKey, exported } = require('../lib/mutation-layout-editor-open-save.cjs');

/** Saves a version from the « Versions » tool, under a name or the default one. */
async function saveVersion(page, name = '') {
	await page.openTool('versions');
	if (name) page.type('#le-version-name', name);
	page.click('#le-version-save');
	await page.settle();
}

/** Each listed version: its name cell, what it was made from and its row class. */
const rows = (page) =>
	page.$$('#le-versions-table tbody tr').map((row) => {
		const [name, from, time] = row.children;
		return {
			name: name.textContent,
			depth: name.getAttribute('style'),
			from: from.textContent,
			time: time.textContent,
			kind: row.getAttribute('class')
		};
	});

const BASE = ' (the layout comes from it)';

/** A page with versions « one » and « two » (made from one), one key apart. */
async function twoVersions() {
	const page = await boot();
	await saveVersion(page, 'one');
	await typeOnKey(page, 'KeyA', 'é');
	await saveVersion(page, 'two');
	return page;
}

// ============================
// ======= 1/ Saving ==========
// ============================

test('a tab with no version says so and names the next one', async () => {
	const page = await boot();
	await page.openTool('versions');
	assert.equal(page.text('#le-versions-empty'), 'No saved version yet.');
	assert.equal(page.$('#le-versions-table'), null);
	assert.equal(page.get('#le-version-name').getAttribute('placeholder'), 'Version 1');
	assert.equal(page.get('#le-version-name').getAttribute('maxlength'), '80');
	assert.match(page.text('#le-versions'), /kept with this tab on this device, at most 20\./);
});

test('a host that keeps no tabs says the versions last this session', async () => {
	const page = await boot({ host: { workspace: undefined } });
	await page.openTool('versions');
	assert.match(page.text('#le-versions'), /last until this page closes, at most 20/);
});

test('versions are listed with their time, each made from the one before', async () => {
	const page = await twoVersions();
	assert.deepEqual(page.message(), { kind: 'ok', text: 'Version « two » saved.' });
	assert.equal(page.get('#le-version-name').value, '');
	const [one, two] = rows(page);
	assert.deepEqual(
		[one.name, one.from, one.depth, one.kind],
		['one', 'the start', '--le-version-depth: 0', null]
	);
	assert.deepEqual(
		[two.name, two.from, two.depth, two.kind],
		[`└ two${BASE}`, 'one', '--le-version-depth: 1', 'le-version-base']
	);
	assert.match(one.time, /^Jan 15, 2026, 1:00.PM$/);
	assert.equal(
		page.$('#le-versions-table time').getAttribute('datetime'),
		'2026-01-15T12:00:00.000Z'
	);
});

test('two versions saved at the same instant keep distinct times', async () => {
	const page = await boot();
	await saveVersion(page);
	await saveVersion(page);
	const times = page.$$('#le-versions-table time').map((node) => node.getAttribute('datetime'));
	assert.equal(Date.parse(times[1]) - Date.parse(times[0]), 1);
	assert.deepEqual(
		rows(page).map((row) => row.name),
		['Version 1', `└ Version 2${BASE}`]
	);
});

test('Enter in the name field saves, another key does not', async () => {
	const page = await boot();
	await page.openTool('versions');
	page.type('#le-version-name', '  Draft  ');
	assert.equal(page.press('#le-version-name', 'a').defaultPrevented, false);
	assert.equal(page.$('#le-versions-table'), null);
	assert.equal(page.press('#le-version-name', 'Enter').defaultPrevented, true);
	assert.deepEqual(
		rows(page).map((row) => row.name),
		[`Draft${BASE}`]
	);
});

test('a name over 80 characters is refused and nothing is kept', async () => {
	const page = await boot();
	await saveVersion(page, 'é'.repeat(81));
	assert.deepEqual(page.message(), {
		kind: 'error',
		text: 'A version name holds at most 80\u00a0characters.'
	});
	assert.equal(page.$('#le-versions-table'), null);
	await saveVersion(page, '𝕏'.repeat(80));
	assert.equal(rows(page).length, 1);
});

test('the twentieth version fills the list: no more can be saved', async () => {
	const page = await boot();
	await page.openTool('versions');
	for (let i = 0; i < 19; i++) page.click('#le-version-save');
	assert.equal(page.get('#le-version-save').disabled, false);
	page.click('#le-version-save');
	assert.equal(rows(page).length, 20);
	assert.equal(page.get('#le-version-save').disabled, true);
	page.press('#le-version-name', 'Enter');
	assert.deepEqual(page.message(), {
		kind: 'error',
		text: 'This tab already keeps 20\u00a0versions: delete one first.'
	});
	assert.equal(rows(page).length, 20);
});

test('versions stay with their tab and survive a reload', async () => {
	const page = await twoVersions();
	page.click('#le-tab-add');
	await page.settle();
	await page.openTool('versions');
	assert.ok(page.$('#le-versions-empty'));
	page.click('[data-tab="0"]');
	await page.advance(1000);
	const reloaded = await boot({ database: page.env.database, storage: page.env.storage });
	reloaded.click('[data-tab="0"]');
	await reloaded.openTool('versions');
	assert.deepEqual(
		rows(reloaded).map((row) => row.name),
		['one', `└ two${BASE}`]
	);
});

// ================================
// ======= 2/ Differences =========
// ================================

test('Compare lists the keys that changed, and a second press hides them', async () => {
	const page = await twoVersions();
	const button = page.get('#le-version-diff-0');
	assert.equal(button.getAttribute('aria-label'), 'Compare « one » with the layout');
	assert.equal(button.getAttribute('aria-pressed'), 'false');
	page.click('#le-version-diff-0');
	assert.equal(page.get('#le-version-diff-0').getAttribute('aria-pressed'), 'true');
	assert.equal(rows(page)[0].kind, 'le-version-shown');
	assert.equal(page.text('#le-version-diff-title'), '« one » against the layout');
	assert.match(page.text('#le-version-diff'), /Keys mapped differently: 1\./);
	const cells = page
		.$$('#le-version-diff-table tbody tr')[0]
		.children.map((cell) => cell.textContent);
	assert.deepEqual(cells, ['é', 'Base', 'a', 'é']);
	assert.deepEqual(
		page.$$('#le-version-diff-table th[scope="col"]').map((cell) => cell.textContent),
		['Key', 'Layer', 'In the version', 'Now']
	);
	page.click('#le-version-diff-0');
	assert.equal(page.$('#le-version-diff'), null);
});

test('the version that is the layout says so', async () => {
	const page = await twoVersions();
	page.click('#le-version-diff-1');
	assert.match(page.text('#le-version-diff'), /This version is the layout as it is now\./);
	assert.equal(page.$('#le-version-diff-table'), null);
});

test('a difference outside the keys is said without a table', async () => {
	const page = await boot();
	await saveVersion(page, 'one');
	page.dblclick('[data-tab="0"]');
	page.type('#le-tab-rename', 'Other', { change: false });
	page.press('#le-tab-rename', 'Enter');
	await page.openTool('versions');
	page.click('#le-version-diff-0');
	assert.match(
		page.text('#le-version-diff'),
		/The keys are the same; the differences are elsewhere/
	);
	assert.equal(page.$('#le-version-diff-table'), null);
});

test('an imported layout only says that it differs', async () => {
	const file = await exported(await boot(), 'macos_iso');
	const page = await boot();
	await saveVersion(page, 'source');
	await page.openFile('k.keylayout', file.bytes);
	await page.openTool('versions');
	page.click('#le-version-diff-0');
	assert.match(page.text('#le-version-diff'), /an imported layout keeps its keys in its own file/);
	await saveVersion(page, 'xml');
	await page.openFile('k.keylayout', file.bytes);
	page.click('#le-undo');
	page.click('#le-undo');
	page.click('#le-version-diff-0');
	page.click('#le-version-diff-1');
	assert.match(page.text('#le-version-diff'), /an imported layout keeps its keys in its own file/);
});

test('a version that no longer reads is said, and is not restored', async () => {
	const page = await twoVersions();
	await page.advance(1000);
	const stored = JSON.parse(page.stored());
	stored.tabs[0].versions[0].text = 'format = "ergopti-layout"\nversion = 9\n';
	const reloaded = await boot({ workspace: JSON.stringify(stored) });
	await reloaded.openTool('versions');
	const source = reloaded.source();
	reloaded.click('#le-version-diff-0');
	assert.match(reloaded.get('[role="alert"].le-note').textContent, /\(source\.layout\)$/);
	reloaded.click('#le-version-restore-0');
	assert.equal(reloaded.message().kind, 'error');
	assert.match(reloaded.message().text, /\(source\.layout\)$/);
	assert.equal(reloaded.source(), source);
});

// =====================================
// ======= 3/ Restore and delete =======
// =====================================

test('Restore makes the version the layout, one step that Undo takes back', async () => {
	const page = await twoVersions();
	page.click('#le-save');
	await page.settle();
	const after = page.source();
	const restore = page.get('#le-version-restore-0');
	assert.equal(restore.getAttribute('aria-label'), 'Restore « one »');
	page.click('#le-version-restore-0');
	assert.deepEqual(page.message(), {
		kind: 'ok',
		text: 'Version « one » restored; Undo takes it back.'
	});
	assert.equal(page.text('#le-doc-state'), 'My layout (based on Ergopti) •');
	assert.deepEqual(
		rows(page).map((row) => [row.name, row.kind]),
		[
			[`one${BASE}`, 'le-version-base'],
			['└ two', null]
		]
	);
	assert.equal(page.get('#le-undo').getAttribute('title'), 'Undo: restore one (Ctrl+Z, ⌘Z)');
	page.click('#le-undo');
	assert.equal(page.source(), after);
});

test('the version saved after a restore branches from the restored one', async () => {
	const page = await twoVersions();
	page.click('#le-version-restore-0');
	await saveVersion(page, 'three');
	assert.deepEqual(
		rows(page).map((row) => [row.name, row.from]),
		[
			['one', 'the start'],
			['└ two', 'one'],
			[`└ three${BASE}`, 'one']
		]
	);
});

test('Delete asks by name and keeps the version on « Cancel »', async () => {
	const page = await twoVersions();
	page.click('#le-version-delete-1');
	assert.equal(page.get('#le-version-delete-1').getAttribute('aria-label'), 'Delete « two »');
	assert.equal(page.question(), 'Delete version « two »? It cannot be restored afterwards.');
	page.answer(false);
	assert.equal(rows(page).length, 2);
});

test('deleting the base version hands its place to the one it came from', async () => {
	const page = await twoVersions();
	page.click('#le-version-diff-1');
	page.click('#le-version-delete-1');
	page.answer(true);
	assert.deepEqual(page.message(), { kind: 'ok', text: 'Version « two » deleted.' });
	assert.deepEqual(
		rows(page).map((row) => row.name),
		[`one${BASE}`]
	);
	assert.equal(page.$('#le-version-diff'), null);
});

test('the branches of a deleted version hang from its own parent', async () => {
	const page = await twoVersions();
	await typeOnKey(page, 'KeyS', 'ŝ');
	await saveVersion(page, 'three');
	page.click('#le-version-delete-1');
	page.answer(true);
	assert.deepEqual(
		rows(page).map((row) => [row.name, row.from]),
		[
			['one', 'the start'],
			[`└ three${BASE}`, 'one']
		]
	);
	page.click('#le-version-delete-0');
	page.answer(true);
	assert.deepEqual(
		rows(page).map((row) => [row.name, row.from, row.depth]),
		[[`three${BASE}`, 'the start', '--le-version-depth: 0']]
	);
});
