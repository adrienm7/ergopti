// tools/test/mutation/tools/build/import-count-tables-edges.test.js

/**
 * ==============================================================================
 * MODULE: Count Table Edge Input Behavior Tests
 * DESCRIPTION:
 * The inputs at the edge of their format: tar headers with filled fields,
 * mojibake with a byte CP1252 leaves undefined, a Lexique file saved with
 * Windows line ends, a line reader that reports no failure and a small travel.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { Readable } from 'node:stream';
import test from 'node:test';
import zlib from 'node:zlib';
import loader from './lib/tool-loader.cjs';
import Analysis from '../../../../codegen/layouts/codegen-layout-analysis-data-js.cjs';
import { tarEntry } from './lib/archives.cjs';

const { loadTool } = loader;
const TOOL = 'imports/import-count-tables.cjs';
const { exports: Import } = loadTool(TOOL);
const engine = Analysis.loadEngine();

// ==============================
// ======= 1/ Tar headers =======
// ==============================

/** A tar entry with `text` written over its header at `offset`. */
function patched(offset, text, ...entry) {
	const bytes = tarEntry(...entry);
	bytes.write(text, offset);
	return bytes;
}

const member = (tar, name) => Import.tarMember(tar, name).toString();

test('a size is read whole, whether it is padded, short or fills its field', () => {
	const short = tarEntry('a', 's'.repeat(512), { size: '1000\0' });
	assert.equal(member(short, 'a'), 's'.repeat(512));
	// Byte 136 starts the modification time, which follows the 12 bytes of the size.
	const full = patched(136, '7', 'a', 'twelve b', { size: '000000000010' });
	assert.equal(member(full, 'a'), 'twelve b');
});

test('the member after one of 513 bytes starts two blocks further', () => {
	const tar = Buffer.concat([
		tarEntry('first', `${'a'.repeat(512)}\0`),
		tarEntry('second', 'found')
	]);
	assert.equal(member(tar, 'second'), 'found');
});

test('a name or a prefix that fills its field stops where the field ends', () => {
	const name = 'n'.repeat(100);
	const prefix = 'p'.repeat(155);
	// A name is followed by the file mode, a prefix by the header's last bytes.
	assert.equal(member(patched(100, '0000644', name, 'plain'), name), 'plain');
	assert.equal(
		member(patched(100, '0000644', name, 'under', { prefix: 'd' }), `d/${name}`),
		'under'
	);
	assert.equal(member(patched(500, 'z', 'f', 'deep', { prefix }), `${prefix}/f`), 'deep');
});

// ===============================
// ======= 2/ Text and run =======
// ===============================

test('a byte CP1252 leaves undefined is no part of a repaired run', () => {
	const line = 'a\u00c3\u0001b';
	assert.equal(Import.repairMojibake(line), line);
});

test('a Lexique file with Windows line ends keeps the words of its last column', () => {
	const source = { output: 'o', word_column: 'word', frequency_column: 'freq', scale: 1 };
	const { exports: tool, out } = loadTool(TOOL);
	const counts = tool.lexiqueCounts('freq\tword\r\n3\tmot\r\n2\tmot\r\n', source, engine);
	assert.equal(counts.words.mot, 5);
	assert.deepEqual(out, ['import-count-tables: o: 1 forms, 0 multi-word rows left out']);
});

test('a broken shard fails even when the line reader reports no failure', async () => {
	// A reader whose lines only end once it is closed, and that never fails itself.
	const createInterface = ({ input }) => {
		let close;
		const closed = new Promise((resolve) => (close = resolve));
		return {
			close,
			async *[Symbol.asyncIterator]() {
				input.resume();
				await closed;
			}
		};
	};
	const { exports: tool } = loadTool(TOOL, {
		stubs: { 'node:readline': { createInterface } }
	});
	const cut = zlib.gzipSync('mot\t2000,1,1\n').subarray(0, -8);
	const counts = { chars: {}, bigrams: {}, trigrams: {}, words: {} };
	const source = { output: 'o', years: [2000, 2000], min_count: 1 };
	await assert.rejects(tool.booksShardCounts(Readable.from([cut]), source, engine, counts), {
		message: 'unexpected end of file'
	});
});

test('a same-finger travel under one share point still reads the change in shares', () => {
	const share = { SFS_DISTANCE_SHARE: 0.5 };
	// 1 of travel over 2 points is half a unit each: 1 more of travel is 2 points.
	const before = { sfb_distance: 1, sfb: 2, sfs: 0 };
	const after = { sfb_distance: 2, sfb: 2, sfs: 0 };
	assert.equal(Import.pruneChange(share, 'sfb_distance', before, after), 2);
});
