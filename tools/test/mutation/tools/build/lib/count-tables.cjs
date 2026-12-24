// tools/test/mutation/tools/build/lib/count-tables.cjs

/**
 * ==============================================================================
 * MODULE: Count Table Test Fixtures
 * DESCRIPTION:
 * The check layouts, the Google Books shards and sources and the engine whose
 * metrics are given, shared by the count table suites.
 * ==============================================================================
 */

'use strict';

const crypto = require('node:crypto');
const zlib = require('node:zlib');

const LAYOUTS = ['qwerty', 'azerty', 'bepo', 'ergopti', 'dvorak', 'colemak', 'ergol'];

/** The SHA-256 a pin states. */
const hash = (bytes) => crypto.createHash('sha256').update(bytes).digest('hex');

/** A gzip shard of these lines. */
const shardOf = (lines) => zlib.gzipSync(`${lines.join('\n')}\n`);

/** A Google Books source over these [url, sha256] shards. */
const books = (...shards) => ({
	output: 'o',
	years: [2000, 2001],
	min_count: 1,
	shards: shards.map(([url, sha256]) => ({ url, sha256 }))
});

/**
 * An engine whose metrics are given: metrics(layout id, whether pruned).
 * @param {function} metrics - The metrics of a layout.
 * @param {string[]} [ids] - The library's layouts.
 * @returns {object} The engine.
 */
const measuring = (metrics, ids = LAYOUTS) => ({
	SFS_DISTANCE_SHARE: 0.5,
	libraryLayouts: () => ids.map((id) => ({ id })),
	prepareNgrams: (counts) => ({ prepared: counts }),
	measure: ({ id }, { prepared }) => ({ metrics: metrics(id, !prepared.full, prepared) }),
	wordTable: (words) => words
});

module.exports = {
	LAYOUTS,
	hash,
	shardOf,
	books,
	measuring
};
