// tools/test/mutation/tools/diagnostics/tis-session.test.js

/**
 * ==============================================================================
 * MODULE: TIS Evidence Session Tests
 * DESCRIPTION: The closed on-disk session census, manifest bindings, replacement
 * guards and command line of tis_evidence_transport.cjs.
 * ==============================================================================
 */

import test from 'node:test';
import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const h = require('./lib/harness.cjs');
const { validate } = h.fresh('macos/xctest/tis_evidence_transport.cjs');

const sha = (bytes) => crypto.createHash('sha256').update(bytes).digest('hex');
const SESSION = 'a'.repeat(64);
const BUNDLE = 'b'.repeat(64);
const REFUSED = { message: 'TIS diagnostic transport refused' };
const name = (index) => `record-${String(index).padStart(6, '0')}.dat`;
const receipt = (pid) => ({
	version: 1,
	test: { state: 'missing' },
	pid,
	events: [],
	omittedEvents: 0
});
const data = (pid = 7) => Buffer.from('TIS_TEST_EVIDENCE ' + JSON.stringify(receipt(pid)) + '\n');

/** Writes a session directory, letting a test alter each document first. */
function session(t, { count = 2, start, terminal, records, size } = {}) {
	const root = h.tmp(t);
	const first = { version: 1, session: SESSION, producerPID: 7, bundleSHA256: BUNDLE };
	start?.(first);
	const startBytes = Buffer.from(JSON.stringify(first));
	const bytes = Array.from({ length: count }, () => data(first.producerPID));
	const entries = bytes.map((b, i) => ({
		index: i + 1,
		bytes: b.length,
		sha256: sha(b),
		closed: true
	}));
	records?.(entries, bytes);
	const last = {
		version: 1,
		session: SESSION,
		producerPID: first.producerPID,
		bundleSHA256: first.bundleSHA256,
		startSHA256: sha(startBytes),
		phase: 'closed',
		enrolledCount: count,
		records: entries
	};
	terminal?.(last);
	let manifest = JSON.stringify(last);
	let opening = startBytes;
	if (size?.manifest) manifest += ' '.repeat(size.manifest - manifest.length);
	if (size?.start) {
		opening = Buffer.concat([startBytes, Buffer.alloc(size.start - startBytes.length, 32)]);
		manifest = JSON.stringify({ ...last, startSHA256: sha(opening) });
	}
	h.write(root, 'start.json', opening);
	h.write(root, 'manifest.json', manifest);
	bytes.forEach((b, i) => h.write(root, name(i + 1), b));
	return root;
}
const refused = (t, options, why) =>
	assert.throws(() => validate(session(t, options), SESSION), REFUSED, why);

test('a closed session returns every receipt in order', (t) => {
	assert.deepEqual(validate(session(t), SESSION), {
		complete: true,
		record_count: 2,
		receipts: [receipt(7), receipt(7)]
	});
	assert.equal(validate(session(t, { count: 1 }), SESSION).record_count, 1);
	assert.equal(validate(session(t, { count: 64 }), SESSION).record_count, 64);
});

test('the root and session are validated before any read', (t) => {
	const root = session(t);
	for (const bad of ['a'.repeat(63), 'a'.repeat(65), 'A'.repeat(64), 'x' + SESSION, SESSION + 'x'])
		assert.throws(() => validate(root, bad), REFUSED, bad);
	assert.throws(() => validate(root, [SESSION]), REFUSED);
	assert.throws(() => validate(path.relative(process.cwd(), root), SESSION), REFUSED);
	assert.throws(() => validate(root + '/start.json', SESSION), REFUSED);
	const link = h.tmp(t) + '/link';
	fs.symlinkSync(root, link);
	assert.throws(() => validate(link, SESSION), REFUSED);
});

test('the start and terminal documents are closed and bound together', (t) => {
	for (const change of [
		(s) => (s.version = 2),
		(s) => (s.session = BUNDLE),
		(s) => (s.producerPID = 0),
		(s) => (s.producerPID = 2147483648),
		(s) => (s.producerPID = '7'),
		(s) => (s.bundleSHA256 = 'x'),
		(s) => (s.extra = 1),
		(s) => delete s.version
	])
		refused(t, { start: change }, String(change));
	for (const change of [
		(m) => (m.version = 2),
		(m) => (m.session = BUNDLE),
		(m) => (m.producerPID = 8),
		(m) => (m.bundleSHA256 = SESSION),
		(m) => (m.startSHA256 = SESSION),
		(m) => (m.phase = 'open'),
		(m) => (m.enrolledCount = 3),
		(m) => (m.enrolledCount = '2'),
		(m) => (m.records = { length: 2 }),
		(m) => (m.extra = 1),
		(m) => delete m.phase
	])
		refused(t, { terminal: change }, String(change));
	for (const pid of [1, 2147483647])
		assert.equal(
			validate(session(t, { start: (s) => (s.producerPID = pid) }), SESSION).complete,
			true
		);
	refused(t, { count: 0 }, 'no record');
	refused(t, { count: 65 }, '65 records');
});

test('each record entry is closed, ordered and matches its bytes', (t) => {
	for (const change of [
		(e) => (e[0].index = 2),
		(e) => (e[1].index = 1),
		(e) => (e[0].bytes += 1),
		(e) => (e[0].bytes = 0),
		(e) => (e[0].bytes = String(e[0].bytes)),
		(e) => (e[0].sha256 = SESSION),
		(e) => (e[0].sha256 = 'x'),
		(e) => (e[0].closed = false),
		(e) => (e[0].closed = 'true'),
		(e) => (e[0].extra = 1),
		(e) => delete e[0].closed
	])
		refused(t, { records: change }, String(change));
});

/** A record padded inside its JSON to an exact size. */
const padded = (size) => {
	const text = 'TIS_TEST_EVIDENCE ' + JSON.stringify(receipt(7));
	return Buffer.from(text + ' '.repeat(size - text.length - 1) + '\n');
};

test('each document has its own exact size bound', (t) => {
	assert(validate(session(t, { size: { start: 4096 } }), SESSION));
	refused(t, { size: { start: 4097 } });
	assert(validate(session(t, { size: { manifest: 32768 } }), SESSION));
	refused(t, { size: { manifest: 32769 } });
	const big = (size) => ({
		count: 1,
		records: (entries, bytes) => {
			bytes[0] = padded(size);
			entries[0].bytes = size;
			entries[0].sha256 = sha(bytes[0]);
		}
	});
	assert(validate(session(t, big(2097152)), SESSION));
	refused(t, big(2097153));
});

test('the census holds only the announced regular single-link files', (t) => {
	const altered = (change) => {
		const root = session(t);
		change(root);
		assert.throws(() => validate(root, SESSION), REFUSED, String(change));
	};
	altered((root) => h.write(root, 'extra', 'x'));
	const missing = session(t);
	fs.rmSync(path.join(missing, name(2)));
	assert.throws(() => validate(missing, SESSION), { code: 'ENOENT' });
	altered((root) => fs.writeFileSync(path.join(root, name(1)), ''));
	altered((root) => fs.linkSync(path.join(root, name(1)), path.join(h.tmp(t), 'l')));
	altered((root) => {
		const file = path.join(root, name(1));
		const outside = path.join(h.tmp(t), 'r');
		fs.renameSync(file, outside);
		fs.symlinkSync(outside, file);
	});
	altered((root) => {
		fs.rmSync(path.join(root, name(1)));
		fs.mkdirSync(path.join(root, name(1)));
	});
});

const clone = (stat, change) =>
	Object.assign(Object.create(Object.getPrototypeOf(stat)), stat, change);

/** Alters the nth stat of one kind, then validates. */
function lied(t, method, nth, change, { only } = {}) {
	const root = session(t);
	const real = fs[method];
	let seen = 0;
	const mock = t.mock.method(fs, method, (target, ...rest) => {
		const stat = real.call(fs, target, ...rest);
		if (only !== undefined && target !== path.join(root, only) && target !== root + only)
			return stat;
		return seen++ === nth ? clone(stat, change(stat)) : stat;
	});
	try {
		return validate(root, SESSION);
	} finally {
		mock.mock.restore();
	}
}

test('the opened file must be the named one and stay unchanged', (t) => {
	const bump = (key) => (stat) => ({ [key]: stat[key] + 1 });
	for (const key of ['dev', 'ino', 'size'])
		assert.throws(() => lied(t, 'fstatSync', 0, bump(key)), REFUSED, 'retained ' + key);
	for (const key of ['size', 'mtimeMs', 'ctimeMs'])
		assert.throws(() => lied(t, 'fstatSync', 1, bump(key)), REFUSED, 'after ' + key);
	assert.throws(
		() => lied(t, 'lstatSync', 0, bump('size'), { only: 'start.json' }),
		REFUSED,
		'named size'
	);
});

test('the owner must match where the platform reports one', (t) => {
	const root = session(t);
	const uid = fs.statSync(root).uid;
	h.patch(t, process, { getuid: () => uid + 1 });
	assert.throws(() => validate(root, SESSION), REFUSED);
	h.patch(t, process, { getuid: () => uid });
	const bump = (stat) => ({ uid: stat.uid + 1 });
	assert.throws(() => lied(t, 'lstatSync', 0, bump, { only: '' }), REFUSED, 'directory');
	assert.throws(() => lied(t, 'lstatSync', 0, bump, { only: 'manifest.json' }), REFUSED, 'file');
	h.patch(t, process, { getuid: undefined });
	assert.equal(validate(root, SESSION).complete, true);
});

test('the directory must be the same directory at the end', (t) => {
	const bump = (key) => (stat) => ({ [key]: stat[key] + 1 });
	for (const key of ['dev', 'ino'])
		assert.throws(() => lied(t, 'lstatSync', 1, bump(key), { only: '' }), REFUSED, key);
	for (const method of ['isDirectory', 'isSymbolicLink'])
		assert.throws(
			() =>
				lied(t, 'lstatSync', 1, () => ({ [method]: () => method === 'isSymbolicLink' }), {
					only: ''
				}),
			REFUSED,
			method
		);
});

test('a replacement during validation is refused', (t) => {
	for (const target of ['start.json', 'manifest.json']) {
		const root = session(t);
		const open = fs.openSync;
		let opened = 0;
		const mock = t.mock.method(fs, 'openSync', (file, ...rest) => {
			// The second read of the document sees other bytes of the same size.
			if (file === path.join(root, target) && ++opened === 2) {
				const text = fs.readFileSync(file, 'utf8');
				fs.writeFileSync(file, text.replace('"version":1', '"version":2'));
			}
			return open.call(fs, file, ...rest);
		});
		assert.throws(() => validate(root, SESSION), REFUSED, target);
		mock.mock.restore();
	}
});

test('a file added late is refused by either census', (t) => {
	for (const nth of [1, 2]) {
		const root = session(t);
		const list = fs.readdirSync;
		let seen = 0;
		const mock = t.mock.method(fs, 'readdirSync', (...args) => {
			const names = list.apply(fs, args);
			return ++seen === nth ? [...names, 'late'] : names;
		});
		assert.throws(() => validate(root, SESSION), REFUSED, 'census ' + nth);
		mock.mock.restore();
	}
});

test('descriptors are closed on success and refusal', (t) => {
	const open = new Set();
	const { openSync, closeSync } = fs;
	t.mock.method(fs, 'openSync', (...args) => {
		const fd = openSync.apply(fs, args);
		open.add(fd);
		return fd;
	});
	t.mock.method(fs, 'closeSync', (fd) => {
		open.delete(fd);
		closeSync.call(fs, fd);
	});
	validate(session(t), SESSION);
	const root = session(t);
	const stat = fs.fstatSync;
	const lie = t.mock.method(fs, 'fstatSync', (fd) => clone(stat.call(fs, fd), { ino: -1 }));
	assert.throws(() => validate(root, SESSION), REFUSED);
	lie.mock.restore();
	assert.equal(open.size, 0);
});

test('the command line reports the record count or one fixed error', (t) => {
	const root = session(t);
	const good = h.cli('macos/xctest/tis_evidence_transport.cjs', [root, SESSION]);
	assert.equal(good.status, 0);
	assert.equal(good.stdout, '[OK] Closed TIS diagnostic session: 2 records.\n');
	for (const args of [[root], [root, SESSION, 'x'], [root, BUNDLE]]) {
		const bad = h.cli('macos/xctest/tis_evidence_transport.cjs', args);
		assert.equal(bad.status, 1, args.join(' '));
		assert.equal(bad.stderr, '::error::TIS diagnostic session is incomplete or refused\n');
		assert.equal(bad.stdout, '');
	}
});

test('a session name is wholly the digest, even when the documents agree', (t) => {
	for (const bad of ['x' + SESSION, SESSION + 'x']) {
		const root = session(t, {
			start: (s) => (s.session = bad),
			terminal: (m) => (m.session = bad)
		});
		assert.throws(() => validate(root, bad), REFUSED, bad);
	}
});

test('record indices must follow their position even for identical bytes', (t) => {
	refused(t, {
		records: (entries) => ([entries[0].index, entries[1].index] = [2, 1])
	});
});

test('a named entry that is no regular file is refused', (t) => {
	assert.throws(
		() => lied(t, 'lstatSync', 0, () => ({ isFile: () => false }), { only: 'start.json' }),
		REFUSED
	);
});

test('the named, retained and read sizes must all agree', (t) => {
	const root = session(t);
	const file = path.join(root, 'start.json');
	const inode = fs.statSync(file).ino;
	const { lstatSync, fstatSync } = fs;
	const bigger = (stat) => (stat.ino === inode ? clone(stat, { size: stat.size + 1 }) : stat);
	// Both handle stats disagree with the name.
	const handles = t.mock.method(fs, 'fstatSync', (fd) => bigger(fstatSync.call(fs, fd)));
	assert.throws(() => validate(root, SESSION), REFUSED);
	// Name and handle agree, the bytes read do not.
	const names = t.mock.method(fs, 'lstatSync', (target) => bigger(lstatSync.call(fs, target)));
	assert.throws(() => validate(root, SESSION), REFUSED);
	names.mock.restore();
	handles.mock.restore();
});

test('documents are opened read only without following links', (t) => {
	const root = session(t);
	const { openSync } = fs;
	const flags = [];
	t.mock.method(fs, 'openSync', (file, flag, ...rest) => {
		flags.push(flag);
		return openSync.call(fs, file, flag, ...rest);
	});
	validate(root, SESSION);
	assert.equal(flags.length, 6);
	for (const flag of flags) assert.equal(flag, fs.constants.O_RDONLY | fs.constants.O_NOFOLLOW);
});
