// tools/test/outside_lots/releases/records/archive_receipts.test.cjs

/**
 * ==============================================================================
 * MODULE: Updater Archive Receipts Test
 * DESCRIPTION:
 * The Linux update tests are counted from the exact sentence each prints at its
 * end. A sentence changed by one letter, or a file that is not that receipt,
 * counts for nothing and says nothing of what it held.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { test } = require('node:test');
const vm = require('node:vm');
const repoPaths = require('../../../../lib/repo-paths.cjs');
const {
	readArchiveCount,
	readFollowupCounts,
	readSourceCounts
} = require('../../../linux-updater-archive-evidence.cjs');

const TOOL = repoPaths.abs('tools', 'test', 'linux-updater-archive-evidence.cjs');
const ARCHIVE =
	'[OK] Linux updater archive pipeline: 3 actual native cases; 15 checks; 0 skipped; closure complete.\n';
const CRYPTO =
	'[OK] Linux archive source crypto: 8 controls passed; 0 skipped; controlled metadata only.\n';
const PARENTS =
	'[OK] Linux archive source bin parents: 4 controls passed; 0 skipped; filesystem guards only.\n';
const SNAPSHOT =
	'[OK] Linux archive snapshot: 5 controls passed; 0 skipped; actual private Git snapshots only.\n';
const CONNECT =
	'[OK] Linux CONNECT terminal protocol: 9 controls passed; 0 skipped; modeled socket/select only.\n';
const SOURCES = CRYPTO + PARENTS;
const WHOLE = SOURCES + SNAPSHOT + CONNECT;
const REFUSED = { message: 'Archive evidence refused' };

test('only the exact sentences count', () => {
	assert.equal(readArchiveCount(ARCHIVE), 15);
	assert.deepEqual(readSourceCounts(SOURCES), { crypto: 8, parents: 4 });
	assert.deepEqual(readSourceCounts(WHOLE), { crypto: 8, parents: 4 });
	assert.deepEqual(readFollowupCounts(WHOLE), { snapshot: 5, connect: 9 });
	for (const [read, texts] of [
		[readArchiveCount, ['', ARCHIVE.trim(), ` ${ARCHIVE}`, ARCHIVE + ARCHIVE, undefined]],
		[
			readSourceCounts,
			[
				'',
				undefined,
				CRYPTO,
				PARENTS + CRYPTO,
				SOURCES + SNAPSHOT,
				SOURCES + CONNECT + SNAPSHOT,
				WHOLE + SNAPSHOT + CONNECT,
				SNAPSHOT + CONNECT
			]
		],
		[readFollowupCounts, ['', undefined, SOURCES, SNAPSHOT + CONNECT, WHOLE + CONNECT]]
	])
		for (const text of texts) assert.throws(() => read(text), REFUSED, String(text));
});

test('the command prints the count of a receipt, and nothing of a refused one', () => {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-archive-receipts-'));
	const at = (name) => path.join(folder, name);
	const run = (...words) => {
		const answer = spawnSync(process.execPath, [TOOL, ...words], { encoding: 'utf8' });
		return [answer.status, answer.stdout, answer.stderr];
	};
	const refused = [1, '', '[FAIL] Archive evidence refused.\n'];
	try {
		fs.writeFileSync(at('archive'), ARCHIVE);
		fs.writeFileSync(at('whole'), WHOLE);
		for (const [kind, name, count] of [
			['archive', 'archive', 15],
			['crypto', 'whole', 8],
			['parents', 'whole', 4],
			['snapshot', 'whole', 5],
			['connect', 'whole', 9]
		])
			assert.deepEqual(run(kind, at(name)), [0, `${count}\n`, '']);
		fs.symlinkSync(at('archive'), at('link'));
		// Past its bound a receipt is not read at all, whatever its beginning.
		fs.writeFileSync(at('long'), 'x'.repeat(4097));
		fs.mkdirSync(at('folder'));
		for (const words of [
			['other', at('archive')],
			['other', at('whole')],
			['archive'],
			[],
			['archive', at('archive'), 'more'],
			['archive', at('whole')],
			['archive', at('none')],
			['archive', at('link')],
			['archive', at('long')],
			['archive', at('folder')]
		])
			assert.deepEqual(run(...words), refused, words.join(' '));
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
});

test('a receipt that changes as it is read is refused', () => {
	const fields = ['dev', 'ino', 'size', 'mode', 'uid', 'nlink'];
	/** Runs the command in this process on a receipt whose facts are given. */
	const read = (change, { before = {}, bytes = ARCHIVE, kind = 'archive' } = {}) => {
		const fact = { dev: 1n, ino: 2n, size: BigInt(ARCHIVE.length), mode: 3n, uid: 4n, nlink: 1n };
		const kinds = { isFile: () => true, isSymbolicLink: () => false };
		const facts = [
			{ ...fact, ...kinds, ...before },
			{ ...fact, ...kinds, ...change }
		];
		const reads = [];
		const fake = {
			lstatSync: (name, options) => {
				assert.deepEqual([name, options], ['receipt', { bigint: true }]);
				return facts.shift();
			},
			readFileSync: (name) => (reads.push(name), Buffer.from(bytes))
		};
		const said = [];
		const main = {};
		const process_ = {
			argv: ['', '', kind, 'receipt'],
			stdout: { write: (one) => said.push(one) }
		};
		const load = Object.assign((name) => (assert.equal(name, 'node:fs'), fake), { main });
		const console_ = { error: (one) => said.push(one) };
		const wrapped = `(function (require, module, process, console) {${fs.readFileSync(TOOL, 'utf8')}\n})`;
		vm.runInThisContext(wrapped, { filename: TOOL })(load, main, process_, console_);
		return [said.join(''), process_.exitCode, reads.length];
	};
	const refused = '[FAIL] Archive evidence refused.';
	assert.deepEqual(read({}), ['15\n', undefined, 1]);
	for (const field of fields) assert.deepEqual(read({ [field]: 9n }), [refused, 1, 1], field);
	assert.deepEqual(read({ isFile: () => false }), [refused, 1, 1]);
	assert.deepEqual(read({}, { bytes: `${ARCHIVE}\n` }), [refused, 1, 1]);
	for (const before of [{ isFile: () => false }, { isSymbolicLink: () => true }, { size: 4097n }])
		assert.deepEqual(read(before, { before }), [refused, 1, 0], 'nothing is read');
	assert.equal(read({ size: 4096n }, { before: { size: 4096n } })[2], 1);
});
