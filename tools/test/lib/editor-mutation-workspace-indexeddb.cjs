// tools/test/lib/editor-mutation-workspace-indexeddb.cjs

/**
 * ==============================================================================
 * MODULE: Fake IndexedDB
 * DESCRIPTION:
 * The IndexedDB stand-in of the workspace store tests.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');

const soon = (fn) => setImmediate(fn);

/** A request whose outcome arrives later: `failed` is the message of its error. */
function request(result, failed) {
	const req = { result: undefined, error: null };
	soon(() => {
		if (failed) {
			req.error = new Error(failed);
			req.onerror();
			return;
		}
		req.result = result();
		req.onsuccess();
	});
	return req;
}

/** Ends a transaction: it keeps the writes unless the test aborts it. */
function finish(fake, records, transaction, writes) {
	const { abort } = fake.log;
	if (abort) {
		transaction.error = new Error(abort.message);
		if (transaction[abort.event]) transaction[abort.event]();
		return;
	}
	for (const [key, value] of writes) records.set(key, value);
	if (transaction.oncomplete) transaction.oncomplete();
}

function put(mode, writes, done, key, value) {
	if (mode !== 'readwrite') throw new Error('ReadOnlyError');
	writes.push([key, value]);
	const req = { result: key, error: null };
	soon(() => {
		if (req.onsuccess) req.onsuccess();
		done();
	});
	return req;
}

function beginTransaction(fake, db, store, mode) {
	if (!['readonly', 'readwrite'].includes(mode)) throw new TypeError(`mode ${mode}`);
	if (!db.stores.has(store)) throw new Error(`NotFoundError: ${store}`);
	const transaction = { error: null, mode };
	const writes = [];
	const end = () => finish(fake, db.stores.get(store), transaction, writes);
	const done = () => soon(() => (fake.log.holdCommit ? fake.commits.push(end) : end()));
	transaction.objectStore = (named) => {
		assert.equal(named, store, 'the store of the transaction');
		return {
			get: (key) => {
				const req = request(() => db.stores.get(store).get(key), fake.log.failRequest);
				soon(done);
				return req;
			},
			put: (value, key) => put(mode, writes, done, key, value)
		};
	};
	return transaction;
}

/** Answers an open request: upgradeneeded first on a new version, then success. */
function openDatabase(fake, req, name, version) {
	if (fake.log.failOpen) {
		req.error = new Error('open refused');
		req.onerror();
		return;
	}
	let db = fake.databases.get(name);
	const upgrade = !db || db.version < version;
	if (!db) {
		db = { version: 0, stores: new Map() };
		fake.databases.set(name, db);
	}
	db.createObjectStore = (store) => db.stores.set(store, new Map());
	db.transaction = (store, mode) => beginTransaction(fake, db, store, mode);
	req.result = db;
	if (upgrade) {
		db.version = version;
		if (req.onupgradeneeded) req.onupgradeneeded();
	}
	req.onsuccess();
}

/**
 * A fake IndexedDB with the real event order: upgradeneeded before success on
 * a new version, a request's success before its transaction's complete, and a
 * write kept only when the transaction completes.
 */
function fakeIndexedDb() {
	const databases = new Map();
	const log = { opens: [], holdCommit: false, failOpen: false, failRequest: false, abort: null };
	const fake = { databases, log, commits: [] };
	const open = (name, version) => {
		log.opens.push([name, version]);
		const req = { result: undefined, error: null };
		soon(() => openDatabase(fake, req, name, version));
		return req;
	};
	fake.indexedDB = { open };
	return fake;
}

module.exports = { fakeIndexedDb };
