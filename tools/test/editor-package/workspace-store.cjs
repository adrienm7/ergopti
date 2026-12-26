// tools/test/editor-package/workspace-store.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Workspace Website Store Tests
 * DESCRIPTION:
 * Runs the package's workspace.js in this realm and checks
 * the website's IndexedDB store against a fake with the event order of the real API.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { W, refusal } = require('../lib/editor-mutation-workspace-fixtures.cjs');
const { fakeIndexedDb } = require('../lib/editor-mutation-workspace-indexeddb.cjs');
const { createSuite } = require('../lib/editor-mutation-workspace-suite.cjs');

const { test, run } = createSuite('layout editor workspace store tests');

// ====================================
// ====================================
// ======= 1/ The website store =======
// ====================================
// ====================================

// Every step of the fake database is one turn of the event loop, and an operation
// takes fewer than these. Turns are counted, not time: a few milliseconds ended
// before the first step on a loaded machine.
const SETTLED_TURNS = 50;
const later = async () => {
	for (let turn = 0; turn < SETTLED_TURNS; turn += 1)
		await new Promise((resolve) => setImmediate(resolve));
};
const storeFailed = (cause) => refusal('workspace_store_failed', cause);

test('a browser without IndexedDB has no store', () => {
	assert.throws(
		() => W.indexedDbStore({ navigator: {} }),
		refusal('workspace_store_unavailable', 'indexedDB')
	);
});

test('the store saves the text in its database and loads it back', async () => {
	const fake = fakeIndexedDb();
	const store = W.indexedDbStore({ indexedDB: fake.indexedDB, navigator: {} });
	assert.equal(await store.load(), null);
	await store.save('tabs');
	assert.equal(await store.load(), 'tabs');
	// The names are where earlier sessions left the user's layouts.
	assert.deepEqual(fake.log.opens, [['ergopti-studio', 1]], 'opened once');
	assert.equal(fake.databases.get('ergopti-studio').stores.get('workspace').get('editor'), 'tabs');
	// A second page on the same database reads the same text.
	const again = W.indexedDbStore({ indexedDB: fake.indexedDB, navigator: {} });
	assert.equal(await again.load(), 'tabs');
});

test('something else than a text under the key loads as nothing', async () => {
	const fake = fakeIndexedDb();
	const store = W.indexedDbStore({ indexedDB: fake.indexedDB, navigator: {} });
	await store.load();
	fake.databases.get('ergopti-studio').stores.get('workspace').set('editor', { a: 1 });
	assert.equal(await store.load(), null);
});

test('a save is done once its transaction completes, not before', async () => {
	const fake = fakeIndexedDb();
	const store = W.indexedDbStore({ indexedDB: fake.indexedDB, navigator: {} });
	fake.log.holdCommit = true;
	let saved = false;
	const saving = store.save('x').then(() => (saved = true));
	await later();
	assert.equal(saved, false, 'the transaction has not ended');
	assert.equal(fake.commits.length, 1);
	fake.commits[0]();
	await saving;
	assert.equal(saved, true);
});

test('a write the browser aborts or fails is reported', async () => {
	for (const event of ['onabort', 'onerror']) {
		const fake = fakeIndexedDb();
		const store = W.indexedDbStore({ indexedDB: fake.indexedDB, navigator: {} });
		fake.log.abort = { event, message: 'quota' };
		const outcome = await Promise.race([
			store.save('x').then(
				() => 'saved',
				(error) => error
			),
			later().then(() => 'pending')
		]);
		assert.ok(outcome instanceof W.WorkspaceError, `${event}: ${outcome}`);
		storeFailed('Error: quota')(outcome);
	}
});

test('a failed read is reported', async () => {
	const fake = fakeIndexedDb();
	const store = W.indexedDbStore({ indexedDB: fake.indexedDB, navigator: {} });
	fake.log.failRequest = 'unreadable';
	await assert.rejects(store.load(), storeFailed('Error: unreadable'));
});

test('a refused open is reported and tried again next time', async () => {
	const fake = fakeIndexedDb();
	const store = W.indexedDbStore({ indexedDB: fake.indexedDB, navigator: {} });
	fake.log.failOpen = true;
	await assert.rejects(store.load(), storeFailed('Error: open refused'));
	fake.log.failOpen = false;
	assert.equal(await store.load(), null);
	assert.equal(fake.log.opens.length, 2);
});

test('persistent storage is granted only when the browser says true', async () => {
	const persist = (navigator) =>
		W.indexedDbStore({ indexedDB: fakeIndexedDb().indexedDB, navigator }).persist();
	assert.equal(await persist({}), false);
	assert.equal(await persist({ storage: {} }), false);
	assert.equal(await persist({ storage: { persist: true } }), false);
	assert.equal(await persist({ storage: { persist: async () => true } }), true);
	assert.equal(await persist({ storage: { persist: async () => false } }), false);
	assert.equal(await persist({ storage: { persist: async () => 'yes' } }), false);
});

// ====================================

run();
