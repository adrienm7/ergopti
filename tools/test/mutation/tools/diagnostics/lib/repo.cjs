// tools/test/mutation/tools/diagnostics/lib/repo.cjs

/**
 * ==============================================================================
 * MODULE: Fake Source Repository
 * DESCRIPTION: A temporary checkout with a fake git, for the source receipts, and
 * shared probes of the bounded capture readers.
 * ==============================================================================
 */
'use strict';

const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const { tmp, write, fakeGit, gitAnswers, patch } = require('./harness.cjs');

const CANDIDATE = 'c'.repeat(40);
const LAUNCHER = 'apps/ergoptia/src/macos/launcher';
const TESTS = LAUNCHER + '/Tests/ErgoptiPlusTests';
const sha = (bytes) => crypto.createHash('sha256').update(bytes).digest('hex');

/** Swift test class text declaring the given methods. */
const swiftClass = (name, methods) =>
	`final class ${name}: XCTestCase {\n` +
	methods.map((method) => `\tfunc ${method}() {}\n`).join('') +
	'}\n';

/**
 * Creates a checkout whose tracked files are exactly the ones written.
 * @param {object} t Test context.
 * @param {object} files Relative path to content.
 */
function repository(t, files) {
	const root = tmp(t);
	for (const [relative, content] of Object.entries(files)) write(root, relative, content);
	const state = { head: CANDIDATE, tracked: Object.keys(files), others: [], refuse: null };
	const git = fakeGit(t, { answer: gitAnswers(state) });
	return { root, state, calls: git.calls };
}

/** The sources map a receipt must publish for these relative paths. */
const hashes = (root, relatives) =>
	Object.fromEntries([...relatives].sort().map((r) => [r, sha(fs.readFileSync(root + '/' + r))]));

/**
 * Probes every admission rule of a bounded stable regular-file reader.
 * @param {object} t Test context.
 * @param {(file: string) => boolean} admitted Reads the file, true when accepted.
 * @param {number} maximum Largest admitted byte count.
 */
function boundedReader(t, admitted, maximum, { utf8 = true, windows = true } = {}) {
	const directory = tmp(t);
	const file = write(directory, 'capture', 'bytes\n');
	const link = directory + '/link';
	fs.symlinkSync(file, link);
	const full = write(directory, 'full', Buffer.alloc(maximum, 'a'));
	const over = write(directory, 'over', Buffer.alloc(maximum + 1, 'a'));
	assert.equal(admitted(file), true, 'regular file');
	assert.equal(admitted(full), true, 'exactly the maximum');
	assert.equal(admitted(over), false, 'one byte over');
	assert.equal(admitted(link), false, 'symbolic link');
	assert.equal(admitted(directory), false, 'directory');
	const binary = write(directory, 'binary', Buffer.from([0x61, 0xff]));
	assert.equal(admitted(binary), !utf8, 'not UTF-8');

	const real = { fstatSync: fs.fstatSync, lstatSync: fs.lstatSync, closeSync: fs.closeSync };
	/** Alters the Nth stat of the probed file, then reads it. */
	const lied = (method, nth, change) => {
		let seen = 0;
		const mock = t.mock.method(fs, method, (...args) => {
			const stat = real[method].apply(fs, args);
			if (typeof args[0] === 'string' && args[0] !== file) return stat;
			if (seen++ !== nth) return stat;
			return Object.assign(Object.create(Object.getPrototypeOf(stat)), stat, change(stat));
		});
		try {
			return admitted(file);
		} finally {
			mock.mock.restore();
		}
	};
	const other = (key) => (stat) => ({ [key]: stat[key] + 1 });
	assert.equal(lied('lstatSync', 0, other('dev')), false, 'named device');
	assert.equal(lied('lstatSync', 0, other('ino')), false, 'named inode');
	assert.equal(lied('lstatSync', 1, other('dev')), false, 'final device');
	assert.equal(lied('lstatSync', 1, other('ino')), false, 'final inode');
	assert.equal(lied('fstatSync', 1, other('size')), false, 'size changed');
	assert.equal(lied('fstatSync', 1, other('mtimeMs')), false, 'time changed');
	assert.equal(lied('fstatSync', 0, other('size')), false, 'short read');
	assert.equal(
		lied('lstatSync', 0, () => ({ dev: 0 })),
		false,
		'zero device elsewhere'
	);

	const both = t.mock.method(fs, 'fstatSync', (fd) => {
		const stat = real.fstatSync.call(fs, fd);
		if (stat.ino !== fs.statSync(file).ino) return stat;
		return Object.assign(Object.create(Object.getPrototypeOf(stat)), stat, { size: stat.size + 1 });
	});
	assert.equal(admitted(file), false, 'fewer bytes than both stats announce');
	both.mock.restore();

	const open = new Set();
	const openSync = fs.openSync;
	const opening = t.mock.method(fs, 'openSync', (...args) => {
		const fd = openSync.apply(fs, args);
		if (args[0] === over) open.add(fd);
		return fd;
	});
	const closing = t.mock.method(fs, 'closeSync', (fd) => {
		open.delete(fd);
		real.closeSync.call(fs, fd);
	});
	assert.equal(admitted(over), false);
	assert.equal(opening.mock.calls.filter((call) => call.arguments[0] === over).length, 1);
	assert.equal(open.size, 0, 'the descriptor is closed after a refusal');
	opening.mock.restore();
	closing.mock.restore();

	if (!windows) return;
	// On Windows the path stat leaves the device at zero: the inode carries identity.
	patch(t, process, { platform: 'win32' });
	assert.equal(
		lied('lstatSync', 0, () => ({ dev: 0 })),
		true,
		'zero named device'
	);
	assert.equal(
		lied('lstatSync', 1, () => ({ dev: 0 })),
		true,
		'zero final device'
	);
	assert.equal(lied('lstatSync', 0, other('dev')), false, 'foreign device on Windows');
}

module.exports = {
	CANDIDATE,
	LAUNCHER,
	TESTS,
	sha,
	swiftClass,
	repository,
	hashes,
	boundedReader
};
