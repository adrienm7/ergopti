// tools/test/test-editor-mutation-workspace.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Workspace Behaviour Tests
 * DESCRIPTION:
 * Runs the package's workspace.js in this realm and checks the stored workspace
 * text and its refusals, the website's IndexedDB store (against a fake with the
 * event order of the real API), the backup archive and the ZIP reader (on
 * archives written here field by field from the PKWARE APPNOTE).
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const zlib = require('node:zlib');
const { loadEditorPackage } = require('./lib/layout-editor-package.cjs');

const { W, Zip } = loadEditorPackage();

const tests = [];
const test = (name, fn) => tests.push([name, fn]);

/** The refusal of a call: its error type, code, path and message. */
const refusal = (code, path) => (error) => {
	assert.ok(error instanceof W.WorkspaceError, `${error} is a WorkspaceError`);
	assert.equal(error.code, code);
	assert.equal(error.path, path);
	assert.equal(error.message, `${code}: ${path}`);
	return true;
};
const invalid = (path) => refusal('workspace_invalid', path);
const badBackup = (path) => refusal('backup_invalid', path);

// ====================================
// ====================================
// ======= 1/ The stored text =========
// ====================================
// ====================================

test('the published bounds and names', () => {
	assert.equal(W.SCHEMA, 1);
	assert.equal(W.AUTOSAVE_DELAY_MS, 300);
	assert.equal(W.MAX_VERSIONS, 20);
	assert.equal(W.MAX_VERSION_NAME, 80);
	assert.equal(W.BACKUP_FILENAME, 'ergopti-studio-layouts.zip');
	for (const name of ['a.toml', 'a.TOML', 'b.keylayout', 'b.KeyLayout'])
		assert.ok(W.IMPORTED.test(name), name);
	for (const name of ['a.toml.bak', 'atoml', 'b.keylayouts', 'keylayout', 'a.zip'])
		assert.ok(!W.IMPORTED.test(name), name);
});

const version = (over) => Object.assign({ name: 'v', text: 'toml', at: 5 }, over);
const stored = (tabs, active = 0) => JSON.stringify({ schema: 1, active, tabs });
const oneTab = (versions) => [{ text: 'a', dirty: false, versions }];

test('the stored text of the tabs', () => {
	const text = W.serialize(
		[
			{ text: 'a = 1', dirty: true, versions: [] },
			{ text: 'b = 2', dirty: 'yes', extra: 'dropped' },
			{ text: 'c = 3', versions: [version({ from: 0, base: true, extra: 1 }), version({ at: 0 })] }
		],
		2
	);
	assert.deepEqual(JSON.parse(text), {
		schema: 1,
		active: 2,
		tabs: [
			{ text: 'a = 1', dirty: true },
			{ text: 'b = 2', dirty: false },
			{
				text: 'c = 3',
				dirty: false,
				versions: [
					{ name: 'v', text: 'toml', at: 5, from: 0, base: true },
					{ name: 'v', text: 'toml', at: 0 }
				]
			}
		]
	});
	assert.deepEqual(W.parse(text), {
		active: 2,
		tabs: [
			{ text: 'a = 1', dirty: true, versions: [] },
			{ text: 'b = 2', dirty: false, versions: [] },
			{
				text: 'c = 3',
				dirty: false,
				versions: [
					{ name: 'v', text: 'toml', at: 5, from: 0, base: true },
					{ name: 'v', text: 'toml', at: 0 }
				]
			}
		]
	});
});

test('what cannot be stored is refused', () => {
	const tab = { text: 'a', dirty: false };
	for (const tabs of [undefined, null, 'ab', { length: 1 }, []])
		assert.throws(() => W.serialize(tabs, 0), invalid('tabs'));
	for (const active of [-1, 1, 0.5, '0', undefined, NaN])
		assert.throws(() => W.serialize([tab], active), invalid('active'), String(active));
	for (const text of [undefined, '', 3, ['x']])
		assert.throws(() => W.serialize([tab, { text }], 0), invalid('tabs[1].text'));
	assert.throws(() => W.serialize([{ text: 'a', versions: 'x' }], 0), invalid('tabs[0].versions'));
	assert.throws(
		() => W.serialize([tab, { text: 'a', versions: [version(), version({ name: '', at: 6 })] }], 0),
		invalid('tabs[1].versions[1]')
	);
});

test('a stored workspace that does not read is refused by its first bad field', () => {
	for (const text of ['', '{', 'nope']) assert.throws(() => W.parse(text), invalid('json'), text);
	for (const text of ['null', '3', '"a"', '[]', '{}', '{"schema":2,"active":0,"tabs":[]}'])
		assert.throws(() => W.parse(text), invalid('schema'), text);
	for (const tabs of [undefined, 'ab', { length: 1 }, []])
		assert.throws(() => W.parse(stored(tabs)), invalid('tabs'));
	const good = { text: 'a', dirty: false };
	for (const bad of [
		null,
		5,
		{ dirty: false },
		{ text: '', dirty: false },
		{ text: 4, dirty: false },
		{ text: 'a' },
		{ text: 'a', dirty: 'no' }
	])
		assert.throws(() => W.parse(stored([good, bad])), invalid('tabs[1]'), JSON.stringify(bad));
	for (const active of [-1, 1, 0.5, '0', null])
		assert.throws(() => W.parse(stored([good], active)), invalid('active'), String(active));
});

test('each field of a saved version is checked', () => {
	const read = (over) => W.parse(stored(oneTab([version(over)]))).tabs[0].versions[0];
	const refused = (over) =>
		assert.throws(
			() => W.parse(stored(oneTab([version(over)]))),
			invalid('tabs[0].versions[0]'),
			JSON.stringify(over)
		);
	assert.deepEqual(read({}), { name: 'v', text: 'toml', at: 5 });
	assert.deepEqual(read({ at: 0, from: 3 }), { name: 'v', text: 'toml', at: 0, from: 3 });
	assert.deepEqual(read({ base: true }), { name: 'v', text: 'toml', at: 5, base: true });
	// The bound counts characters, not UTF-16 units.
	assert.equal(read({ name: '😀'.repeat(80) }).name, '😀'.repeat(80));
	assert.equal(read({ name: 'n'.repeat(80) }).name.length, 80);
	for (const name of [undefined, 3, ['a'], '', '  \t', 'n'.repeat(81)]) refused({ name });
	for (const text of [undefined, '', 3, ['a']]) refused({ text });
	for (const at of [undefined, -1, 1.5, '5', 2 ** 53, null]) refused({ at });
	for (const from of [-1, 1.5, '3', null, 2 ** 53]) refused({ from });
	for (const base of [false, 1, 'true', null]) refused({ base });
	assert.throws(() => W.parse(stored(oneTab([null]))), invalid('tabs[0].versions[0]'));
});

test('a tab keeps at most twenty versions, with distinct ids and one base', () => {
	const many = (n) => Array.from({ length: n }, (_, at) => version({ at }));
	assert.equal(W.parse(stored(oneTab(many(20)))).tabs[0].versions.length, 20);
	for (const versions of [many(21), 'x', null, { length: 0 }])
		assert.throws(() => W.parse(stored(oneTab(versions))), invalid('tabs[0].versions'));
	assert.throws(
		() => W.parse(stored(oneTab([version(), version({ name: 'w' })]))),
		invalid('tabs[0].versions')
	);
	assert.throws(
		() => W.parse(stored(oneTab([version({ base: true }), version({ at: 6, base: true })]))),
		invalid('tabs[0].versions')
	);
});

// ====================================
// ====================================
// ======= 2/ The website store =======
// ====================================
// ====================================

const soon = (fn) => setImmediate(fn);

/**
 * A fake IndexedDB with the real event order: upgradeneeded before success on
 * a new version, a request's success before its transaction's complete, and a
 * write kept only when the transaction completes.
 */
function fakeIndexedDb() {
	const databases = new Map();
	const log = { opens: [], holdCommit: false, failOpen: false, failRequest: false, abort: null };
	const commits = [];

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

	const open = (name, version) => {
		log.opens.push([name, version]);
		const req = { result: undefined, error: null };
		soon(() => {
			if (log.failOpen) {
				req.error = new Error('open refused');
				req.onerror();
				return;
			}
			let db = databases.get(name);
			const upgrade = !db || db.version < version;
			if (!db) {
				db = { version: 0, stores: new Map() };
				databases.set(name, db);
			}
			db.createObjectStore = (store) => db.stores.set(store, new Map());
			db.transaction = (store, mode) => {
				if (!['readonly', 'readwrite'].includes(mode)) throw new TypeError(`mode ${mode}`);
				if (!db.stores.has(store)) throw new Error(`NotFoundError: ${store}`);
				const transaction = { error: null, mode };
				const writes = [];
				const finish = () => {
					if (log.abort) {
						transaction.error = new Error(log.abort.message);
						if (transaction[log.abort.event]) transaction[log.abort.event]();
						return;
					}
					for (const [key, value] of writes) db.stores.get(store).set(key, value);
					if (transaction.oncomplete) transaction.oncomplete();
				};
				const done = () => soon(() => (log.holdCommit ? commits.push(finish) : finish()));
				transaction.objectStore = (named) => {
					assert.equal(named, store, 'the store of the transaction');
					return {
						get: (key) => {
							const req = request(() => db.stores.get(store).get(key), log.failRequest);
							soon(done);
							return req;
						},
						put: (value, key) => {
							if (mode !== 'readwrite') throw new Error('ReadOnlyError');
							writes.push([key, value]);
							const req = { result: key, error: null };
							soon(() => {
								if (req.onsuccess) req.onsuccess();
								done();
							});
							return req;
						}
					};
				};
				return transaction;
			};
			req.result = db;
			if (upgrade) {
				db.version = version;
				if (req.onupgradeneeded) req.onupgradeneeded();
			}
			req.onsuccess();
		});
		return req;
	};

	return { indexedDB: { open }, databases, log, commits };
}

const later = () => new Promise((resolve) => setTimeout(resolve, 5));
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
// ====================================
// ======= 3/ The backup archive ======
// ====================================
// ====================================

const u16 = (value) => {
	const out = Buffer.alloc(2);
	out.writeUInt16LE(value);
	return out;
};
const u32 = (value) => {
	const out = Buffer.alloc(4);
	out.writeUInt32LE(value >>> 0);
	return out;
};

/** A local file header (APPNOTE 4.3.7). */
function localRecord(entry) {
	const name = entry.localName ?? entry.name;
	const extra = entry.localExtra || Buffer.alloc(0);
	return Buffer.concat([
		u32(entry.localSignature ?? 0x04034b50),
		Buffer.alloc(22),
		u16(name.length),
		u16(extra.length),
		name,
		extra
	]);
}

/** A central directory header (APPNOTE 4.3.12). */
function centralRecord(entry, offset) {
	const extra = entry.extra || Buffer.alloc(0);
	const comment = entry.comment || Buffer.alloc(0);
	return Buffer.concat([
		u32(entry.signature ?? 0x02014b50),
		u32(0),
		u16(entry.flags ?? 0),
		u16(entry.method),
		u32(0),
		u32(entry.crc),
		u32(entry.packed),
		u32(entry.size),
		u16(entry.name.length),
		u16(extra.length),
		u16(comment.length),
		Buffer.alloc(8),
		u32(entry.local ?? offset),
		entry.name,
		extra,
		comment
	]);
}

/** The end of central directory record (APPNOTE 4.3.16). */
function endRecord(count, offset, comment = Buffer.alloc(0)) {
	return Buffer.concat([
		u32(0x06054b50),
		u16(0),
		u16(0),
		u16(count),
		u16(count),
		u32(0),
		u32(offset),
		u16(comment.length),
		comment
	]);
}

/** One entry of a test archive: its content and the fields that describe it. */
function entry(name, text, over = {}) {
	const content = Buffer.from(text);
	const method = over.method ?? 0;
	const data = method === 0 ? content : zlib.deflateRawSync(content);
	return Object.assign(
		{
			name: Buffer.from(name),
			data,
			method,
			crc: zlib.crc32(content),
			packed: data.length,
			size: content.length
		},
		over
	);
}

function archive(entries, options = {}) {
	const parts = [];
	const central = [];
	let offset = 0;
	for (const item of entries) {
		const local = localRecord(item);
		central.push(centralRecord(item, offset));
		parts.push(local, item.data);
		offset += local.length + item.data.length;
	}
	const count = options.count ?? entries.length;
	return new Uint8Array(
		Buffer.concat([
			...parts,
			...central,
			endRecord(count, options.offset ?? offset, options.comment)
		])
	);
}

const read = (bytes) => W.readArchive(bytes);

test('the backup holds one file per tab, a repeated id numbered', async () => {
	const out = W.backup([
		{ id: 'a-2', text: 'first' },
		{ id: 'a', text: 'second' },
		{ id: 'a', text: 'é third' },
		{ id: 'b', text: 'fourth' },
		{ id: 'a', text: 'fifth' }
	]);
	assert.equal(out.filename, 'ergopti-studio-layouts.zip');
	assert.deepEqual(await read(out.bytes), [
		{ name: 'a-2.toml', text: 'first' },
		{ name: 'a.toml', text: 'second' },
		{ name: 'a-3.toml', text: 'é third' },
		{ name: 'b.toml', text: 'fourth' },
		{ name: 'a-4.toml', text: 'fifth' }
	]);
});

test('stored and deflated layouts are read in archive order, others skipped', async () => {
	const bytes = archive([
		entry('folder/', ''),
		entry('x.toml/', ''),
		entry('notes.txt', 'no'),
		// Neither a skipped entry's flags nor its method matter.
		entry('secret.bin', 'no', { flags: 1, method: 12 }),
		entry('deep/dir/one.toml', 'é = 1\n'.repeat(50), {
			method: 8,
			extra: Buffer.from('central extra'),
			comment: Buffer.from('a comment'),
			localExtra: Buffer.from('xx'),
			localName: Buffer.from('other-length-name')
		}),
		// Bit 11 declares a UTF-8 name: it is not the encryption bit.
		entry('Été.KeyLayout', '\uFEFF<keyboard/>', { flags: 0x0800 })
	]);
	assert.deepEqual(await read(bytes), [
		{ name: 'one.toml', text: 'é = 1\n'.repeat(50) },
		{ name: 'Été.KeyLayout', text: '<keyboard/>' }
	]);
});

test('an archive inside a larger buffer is read from its own bytes', async () => {
	const zip = archive([entry('a.toml', 'a')]);
	const around = new Uint8Array(zip.length + 20);
	around.set(zip, 7);
	assert.deepEqual(await read(around.subarray(7, 7 + zip.length)), [{ name: 'a.toml', text: 'a' }]);
});

test('the end record is the last one, behind a comment of at most 65535 bytes', async () => {
	assert.deepEqual(await read(archive([])), []);
	// A layout that holds the end signature does not end the archive.
	const tricky = 'PK\u0005\u0006' + ' '.repeat(30);
	assert.deepEqual(await read(archive([entry('a.toml', tricky)])), [
		{ name: 'a.toml', text: tricky }
	]);
	const comment = Buffer.alloc(65535, 0x20);
	assert.deepEqual(await read(archive([entry('a.toml', 'a')], { comment })), [
		{ name: 'a.toml', text: 'a' }
	]);
	const overlong = new Uint8Array(
		Buffer.concat([Buffer.from(archive([], { comment })), Buffer.from(' ')])
	);
	await assert.rejects(read(overlong), badBackup('end_of_central_directory'));
	for (const bytes of [new Uint8Array(0), new Uint8Array(10), new Uint8Array(100)])
		await assert.rejects(read(bytes), badBackup('end_of_central_directory'));
});

test('a central directory that does not read is refused', async () => {
	const one = [entry('a.toml', 'a')];
	await assert.rejects(read(archive(one, { count: 2 })), badBackup('central[1]'));
	await assert.rejects(read(archive(one, { offset: 100000 })), badBackup('central[0]'));
	// An offset that leaves less than a record before the end of the file.
	const near = archive(one).length - 2;
	await assert.rejects(read(archive(one, { offset: near })), badBackup('central[0]'));
	await assert.rejects(
		read(archive([entry('a.toml', 'a', { signature: 0x02014b51 })])),
		badBackup('central[0]')
	);
	const latin1 = entry('a.toml', 'a', { name: Buffer.from([0xe9, 0x2e, 0x74]) });
	await assert.rejects(read(archive([latin1])), badBackup('central[0].name'));
});

test('a layout that does not read is refused by its name', async () => {
	const bad = async (over, text = 'abc') =>
		assert.rejects(
			read(archive([entry('d/a.toml', text, over)])),
			badBackup('d/a.toml'),
			JSON.stringify(over)
		);
	await bad({ flags: 1 });
	await bad({ local: 100000 });
	// Too near the end of the file to hold a local header.
	await bad({ local: archive([entry('d/a.toml', 'abc')]).length - 2 });
	await bad({ localSignature: 0x04034b51 });
	await bad({ packed: 100000 });
	await bad({ size: 4 });
	await bad({ crc: 1 });
	// A method the reader does not know, even over a readable deflate stream.
	await bad({ method: 12 });
});

/** An archive whose end record comes first, with what it points to in its comment. */
function trailing(count, offset, tail) {
	return new Uint8Array(endRecord(count, offset, tail));
}

test('records are read up to the last byte of the file', async () => {
	// A nameless central record as the last bytes: nothing to open.
	const nameless = entry('', '');
	assert.deepEqual(await read(trailing(1, 22, centralRecord(nameless, 0))), []);
	// An empty layout whose local header ends the file.
	const empty = entry('a.toml', '', { localName: Buffer.alloc(0) });
	const central = centralRecord(empty, 0);
	const local = localRecord(empty);
	const at = 22 + central.length;
	const bytes = trailing(1, 22, Buffer.concat([centralRecord(empty, at), local]));
	assert.deepEqual(await read(bytes), [{ name: 'a.toml', text: '' }]);
});

test('data declared past the end of the file is refused, however well it checks', async () => {
	const item = entry('a.toml', 'abc', { packed: 8 });
	const length = centralRecord(item, 0).length;
	const tail = Buffer.concat([
		centralRecord(item, 22 + length),
		localRecord(item),
		Buffer.from('abc')
	]);
	await assert.rejects(read(trailing(1, 22, tail)), badBackup('a.toml'));
});

test('a browser without a decompressor refuses a deflated layout only', async () => {
	const { DecompressionStream } = globalThis;
	const deflated = archive([entry('a.toml', 'aaaa', { method: 8 })]);
	const plain = archive([entry('a.toml', 'aaaa')]);
	try {
		delete globalThis.DecompressionStream;
		await assert.rejects(read(deflated), refusal('backup_deflate_unsupported', 'a.toml'));
		assert.deepEqual(await read(plain), [{ name: 'a.toml', text: 'aaaa' }]);
	} finally {
		globalThis.DecompressionStream = DecompressionStream;
	}
});

test('the CRC the fixtures use is the one the editor writes', () => {
	assert.equal(Zip.crc32(Buffer.from('abc')), zlib.crc32('abc'));
});

// =========================
// =========================
// ======= 4/ Runner =======
// =========================
// =========================

// A promise that never settles ends node quietly: the run passes only at its end.
process.exitCode = 1;
(async () => {
	for (const [name, fn] of tests) {
		try {
			await fn();
		} catch (error) {
			console.error(`not ok - ${name}`);
			throw error;
		}
	}
	console.log(`ok - ${tests.length} layout editor workspace behaviour tests`);
	process.exitCode = 0;
})().catch((error) => {
	console.error(error);
	process.exit(1);
});
