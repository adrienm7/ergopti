// tools/test/mutation/tools/diagnostics/lib/repo.cjs

/**
 * ==============================================================================
 * MODULE: Fake Source Repository
 * DESCRIPTION: A temporary checkout with a fake git, for the source receipts, and
 * shared probes of the bounded capture readers.
 * ==============================================================================
 */
'use strict';

const { MODULE } = require('./harness.cjs');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const {
	tmp,
	write,
	fakeGit,
	gitAnswers,
	patch,
	LAUNCHER,
	SWIFT_TESTS: TESTS
} = require('./harness.cjs');

const CANDIDATE = 'c'.repeat(40);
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
	const probe = { t, admitted, file, over, lied: liar(t, admitted, file) };
	probeStats(probe);
	probeDescriptor(probe);
	if (windows) probeWindows(probe);
}

/** Builds a probe that alters the Nth stat of one file, then reads it. */
function liar(t, admitted, file) {
	const real = { fstatSync: fs.fstatSync, lstatSync: fs.lstatSync };
	return (method, nth, change) => {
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
}

const bumped = (key) => (stat) => ({ [key]: stat[key] + 1 });

/** Every stat that disagrees with the opened file refuses it. */
function probeStats({ t, admitted, file, lied }) {
	const real = { fstatSync: fs.fstatSync };
	assert.equal(lied('lstatSync', 0, bumped('dev')), false, 'named device');
	assert.equal(lied('lstatSync', 0, bumped('ino')), false, 'named inode');
	assert.equal(lied('lstatSync', 1, bumped('dev')), false, 'final device');
	assert.equal(lied('lstatSync', 1, bumped('ino')), false, 'final inode');
	assert.equal(lied('fstatSync', 1, bumped('size')), false, 'size changed');
	assert.equal(lied('fstatSync', 1, bumped('mtimeMs')), false, 'time changed');
	assert.equal(lied('fstatSync', 0, bumped('size')), false, 'short read');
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
}

/** A refused file leaves no descriptor open. */
function probeDescriptor({ t, admitted, over }) {
	const real = { closeSync: fs.closeSync };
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
}

/** On Windows the path stat leaves the device at zero: the inode carries identity. */
function probeWindows({ t, lied }) {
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
	assert.equal(lied('lstatSync', 0, bumped('dev')), false, 'foreign device on Windows');
}

/** Argument lists every epoch reader must refuse, one defect each. */
function refusedEpochs() {
	const sha40 = CANDIDATE;
	return [
		['x', '1', '1', 'arm64'],
		[sha40.slice(1), '1', '1', 'arm64'],
		['x' + sha40, '1', '1', 'arm64'],
		[sha40 + 'x', '1', '1', 'arm64'],
		[sha40, '0', '1', 'arm64'],
		[sha40, 'x1', '1', 'arm64'],
		[sha40, '1x', '1', 'arm64'],
		[sha40, '1' + '0'.repeat(20), '1', 'arm64'],
		[sha40, '1', '0', 'arm64'],
		[sha40, '1', 'x1', 'arm64'],
		[sha40, '1', '1x', 'arm64'],
		[sha40, '1', '1000000', 'arm64'],
		[sha40, '1', '1', 'x64']
	];
}

/**
 * A begin receipt is bounded at 1 MiB and a transcript at 16 MiB, both inclusive.
 * @param {string} out Scratch directory.
 * @param {string} before The accepted begin receipt.
 * @param {string} body An accepted transcript.
 * @param {(transcript: string, receipt: string, name: string) => number} judged Runs main.
 */
function captureBounds(out, before, body, judged) {
	const log = write(out, 'bounded-log', body);
	const text = fs.readFileSync(before, 'utf8');
	const pad = (size) => write(out, 'p' + size, text + ' '.repeat(size - Buffer.byteLength(text)));
	const big = (size) => write(out, 't' + size, body + 'x'.repeat(size - Buffer.byteLength(body)));
	assert.equal(judged(log, pad(1048576), 'b'), 0);
	assert.equal(judged(log, pad(1048577), 'c'), 1);
	assert.equal(judged(big(16777216), before, 'e'), 0);
	assert.equal(judged(big(16777217), before, 'f'), 1);
}

module.exports = {
	refusedEpochs,
	captureBounds,
	CANDIDATE,
	LAUNCHER,
	TESTS,
	sha,
	swiftClass,
	repository,
	hashes,
	boundedReader
};
