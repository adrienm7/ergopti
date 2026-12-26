// tools/test/test-ci-bounded-readers.cjs

/**
 * ==============================================================================
 * MODULE: Bounded CI Reader Tests
 * DESCRIPTION:
 * Holds two readers the pipeline trusts: the one that takes a small file a CI
 * step wrote, refusing a link, a wrong size or a change while it reads, and the
 * one that names the macOS Unit cells from the Lua runner's groups.
 *
 * ROOT CAUSE ENCODED:
 * Neither refusal had a test, so a swapped file or a malformed group table could
 * have passed with every check green.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { readBounded } = require('../ci/runner/bounded-image.cjs');

const work = fs.mkdtempSync(path.join(os.tmpdir(), 'bounded-'));
const real = { ...fs };

/** Runs the action with some functions of fs replaced, then restores them. */
function withFs(replaced, action) {
	Object.assign(fs, replaced);
	try {
		return action();
	} finally {
		for (const name of Object.keys(replaced)) fs[name] = real[name];
	}
}

/** A stat that differs from the real one in one field, or in its kind. */
function changed(stat, more) {
	return Object.assign(Object.create(Object.getPrototypeOf(stat)), stat, more);
}

function aWholeRegularFileIsRead() {
	const file = path.join(work, 'file');
	fs.writeFileSync(file, 'abcd');
	const closed = [];
	const bytes = withFs({ closeSync: (fd) => closed.push(fd) && real.closeSync(fd) }, () =>
		readBounded(file, 4, 'Image')
	);
	assert.equal(bytes.toString(), 'abcd');
	assert.equal(closed.length, 1, 'the handle is closed');
	assert.throws(() => readBounded(file, 3, 'Image'), /Image size is invalid/);
	const empty = path.join(work, 'empty');
	fs.writeFileSync(empty, '');
	assert.throws(() => readBounded(empty, 4, 'Image'), /Image size is invalid/);
}

function onlyARegularFileIsRead() {
	const file = path.join(work, 'file');
	const link = path.join(work, 'link');
	fs.symlinkSync(file, link);
	for (const other of [link, work])
		assert.throws(() => readBounded(other, 1 << 20, 'Image'), /Image is not a regular file/);
}

function aChangeIsRefused() {
	const file = path.join(work, 'file');
	const read = (replaced) => withFs(replaced, () => readBounded(file, 4, 'Image'));
	for (const key of ['dev', 'ino', 'size', 'mtimeNs', 'ctimeNs']) {
		const moved = (fd, options) => {
			const stat = real.fstatSync(fd, options);
			return changed(stat, { [key]: stat[key] + 1n });
		};
		assert.throws(() => read({ fstatSync: moved }), /Image changed before acquisition/, key);
		let calls = 0;
		const later = (fd, options) =>
			++calls === 1 ? real.fstatSync(fd, options) : moved(fd, options);
		assert.throws(() => read({ fstatSync: later }), /Image changed during reading/, key);
		assert.equal(calls, 2);
	}
	const short = () => 3;
	assert.throws(() => read({ readSync: short }), /Image read is incomplete or grew/);
	// The path itself can become something else once the handle is open.
	for (const kind of [{ isFile: () => false }, { isSymbolicLink: () => true }, { ino: 0n }]) {
		let calls = 0;
		const replaced = (name, options) => {
			const stat = real.lstatSync(name, options);
			return ++calls === 1 ? stat : changed(stat, kind);
		};
		assert.throws(() => read({ lstatSync: replaced }), /Image changed during reading/);
	}
	const gone = (fd, options) => changed(real.fstatSync(fd, options), { isFile: () => false });
	assert.throws(() => read({ fstatSync: gone }), /Image changed before acquisition/);
}

const table = (rows) => `local M = {}\nM.GROUPS = {\n${rows.join('\n')}\n}\nreturn M\n`;

/** The macOS Unit cells read from a planted group file. */
function groupsFrom(rows, source = table(rows)) {
	const file = require.resolve('../ci/scope/macos-unit-groups.cjs');
	delete require.cache[file];
	const Groups = require(file);
	const planted = (name, encoding) =>
		String(name).endsWith('module_groups.lua') ? source : real.readFileSync(name, encoding);
	return withFs({ readFileSync: planted }, () => ({ Groups, names: Groups.unitGroups() }));
}

const row = (name, prefixes = '{ "x" }') => `\t{ name = "${name}", prefixes = ${prefixes} },`;

function macosGroupsNameTheUnitCells() {
	const rows = [row('integration'), '\t-- a comment', row('core'), row('rest', '{}')];
	const { Groups, names } = groupsFrom(rows);
	assert.equal(Groups.INTEGRATION_GROUP, 'integration');
	assert.deepEqual(names, ['core', 'rest']);
	// The caller owns its copy, and the table is read once.
	names.push('mine');
	assert.deepEqual(Groups.unitGroups(), ['core', 'rest']);
	assert.deepEqual(groupsFrom(rows.map((line) => `${line}\r`)).names, ['core', 'rest']);
	const refused = (rows, message) => assert.throws(() => groupsFrom(rows), message);
	assert.throws(() => groupsFrom([], 'return {}\n'), /must declare M\.GROUPS/);
	refused(['\t-- nothing'], /declares no Unit group/);
	refused([row('integration', '{}')], /declares no Unit group/);
	const two = [row('integration'), '\t{ name = other, prefixes = {} },'];
	refused(two, /needs a one-line literal name/);
	refused([row('integration'), row('core'), row('core', '{}')], /Duplicate module group/);
	refused([row('integration'), row('core')], /last group must be the catch-all/);
	refused([row('core'), row('integration', '{}')], /integration group must claim its files first/);
}

try {
	aWholeRegularFileIsRead();
	onlyARegularFileIsRead();
	aChangeIsRefused();
	macosGroupsNameTheUnitCells();
	console.log('PASS bounded CI readers: whole unchanged files, and well formed macOS groups');
} finally {
	fs.rmSync(work, { recursive: true, force: true });
}
