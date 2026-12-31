// tools/test/mutation/tools/diagnostics/tis-bounds.test.js

/**
 * ==============================================================================
 * MODULE: TIS Evidence Bound Tests
 * DESCRIPTION: A document outside its bound is refused before its content is
 * touched, broken JSON gets the one fixed refusal, and a platform without
 * O_NOFOLLOW still opens read only.
 * ==============================================================================
 */

import test from 'node:test';
import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import fs from 'node:fs';
import Module, { createRequire } from 'node:module';
import path from 'node:path';

const require = createRequire(import.meta.url);
const h = require('./lib/harness.cjs');
const { validate, record } = h.fresh('macos/xctest/tis_evidence_transport.cjs');

const sha = (bytes) => crypto.createHash('sha256').update(bytes).digest('hex');
const SESSION = 'a'.repeat(64);
const REFUSED = { message: 'TIS diagnostic transport refused' };
const RECORD = 'record-000001.dat';
const DATA = Buffer.from(
	'TIS_TEST_EVIDENCE ' +
		JSON.stringify({
			version: 1,
			test: { state: 'missing' },
			pid: 7,
			events: [],
			omittedEvents: 0
		}) +
		'\n'
);

/** Writes a one-record session, letting a test alter the record entry. */
function session(t, entry = {}, data = DATA) {
	const root = h.tmp(t);
	const start = { version: 1, session: SESSION, producerPID: 7, bundleSHA256: SESSION };
	const startBytes = Buffer.from(JSON.stringify(start));
	const manifest = {
		...start,
		startSHA256: sha(startBytes),
		phase: 'closed',
		enrolledCount: 1,
		records: [{ index: 1, bytes: data.length, sha256: sha(data), closed: true, ...entry }]
	};
	h.write(root, 'start.json', startBytes);
	h.write(root, 'manifest.json', JSON.stringify(manifest));
	h.write(root, RECORD, data);
	return root;
}

/** Validates, expecting refusal, and lists the documents opened on the way. */
function openedBeforeRefusal(t, root, before) {
	const opened = [];
	const { openSync } = fs;
	const mock = t.mock.method(fs, 'openSync', (file, ...rest) => {
		before?.(file, opened);
		opened.push(path.basename(file));
		return openSync.call(fs, file, ...rest);
	});
	try {
		assert.throws(() => validate(root, SESSION), REFUSED);
	} finally {
		mock.mock.restore();
	}
	return opened;
}

test('broken JSON gets the fixed refusal, never a parser error', () => {
	const frame = (text) => Buffer.from(`TIS_TEST_EVIDENCE ${text}\n`);
	for (const text of ['{"a\\q":1}', '{"a":1,"b\\x":2}'])
		assert.throws(() => record(frame(text), 7), REFUSED, text);
});

test('an empty document is refused without being opened', (t) => {
	const root = session(t);
	fs.writeFileSync(path.join(root, 'start.json'), '');
	assert.deepEqual(openedBeforeRefusal(t, root), []);
});

test('an oversized document is refused without being opened', (t) => {
	for (const [name, size, earlier] of [
		['start.json', 4097, []],
		['manifest.json', 32769, ['start.json']]
	]) {
		const root = session(t);
		fs.writeFileSync(path.join(root, name), Buffer.alloc(size, 32));
		assert.deepEqual(openedBeforeRefusal(t, root), earlier, name);
	}
});

test('a document that grew past its bound is not opened again', (t) => {
	for (const [name, size] of [
		['start.json', 4097],
		['manifest.json', 32769]
	]) {
		const root = session(t);
		const writer = fs.openSync(path.join(root, name), 'r+');
		t.after(() => fs.closeSync(writer));
		// Grows the document once the record has been read, before the reread.
		const opened = openedBeforeRefusal(t, root, (file, seen) => {
			if (path.basename(file) === RECORD && !seen.includes(RECORD)) fs.ftruncateSync(writer, size);
		});
		assert.equal(opened.filter((entry) => entry === name).length, 1, name);
	}
});

test('a record entry outside its bounds is refused before the record is read', (t) => {
	for (const entry of [{ bytes: 2097153 }, { sha256: 'x' }]) {
		const opened = openedBeforeRefusal(t, session(t, entry));
		assert.deepEqual(opened, ['start.json', 'manifest.json'], JSON.stringify(entry));
	}
});

test('a record grown past the record bound is not opened', (t) => {
	const root = session(t);
	fs.writeFileSync(path.join(root, RECORD), Buffer.alloc(2097153, 32));
	assert.deepEqual(openedBeforeRefusal(t, root), ['start.json', 'manifest.json']);
});

test('a platform without O_NOFOLLOW still opens every document read only', (t) => {
	const flags = [];
	const bare = {
		...fs,
		constants: { O_RDONLY: fs.constants.O_RDONLY },
		openSync: (file, flag) => {
			flags.push(flag);
			return fs.openSync(file, flag);
		}
	};
	const load = Module._load;
	t.mock.method(Module, '_load', function (request, ...rest) {
		return request === 'node:fs' ? bare : load.call(this, request, ...rest);
	});
	const portable = h.fresh('macos/xctest/tis_evidence_transport.cjs');
	assert.equal(portable.validate(session(t), SESSION).complete, true);
	assert.deepEqual(flags, Array(5).fill(fs.constants.O_RDONLY));
});
