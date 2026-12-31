// tools/test/test-metrics-wpm-canon.cjs

/**
 * ==============================================================================
 * MODULE: Words Per Minute Canon Gate
 * DESCRIPTION:
 * The shared web pages compute words per minute with metrics_wpm.js, the
 * twin of the Lua drivers' metrics.lua compute_wpm_from_events. This gate
 * replays the shared vectors (common/tests/corpus/keystats/wpm_vectors.json)
 * on the served twin; both Lua suites replay the same file
 * (common/tests/lua/metrics/wpm_canon_contract.lua), and the Lua constant is
 * read here too, so neither side can change alone.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { shared } = require('../lib/paths.cjs');

const corpus = JSON.parse(
	fs.readFileSync(shared('tests', 'corpus', 'keystats', 'wpm_vectors.json'), 'utf8')
);
const context = vm.createContext({});
const CANON = shared('ui', 'metrics_wpm.js');
vm.runInContext(fs.readFileSync(CANON, 'utf8'), context, { filename: CANON });
const WPM = vm.runInContext('METRICS_WPM', context);

assert.equal(WPM.DEFAULT_CHARS_PER_WORD, corpus.chars_per_word, 'the web twin counts the canon');
// The Lua canon, the Windows driver and the phones read this one (test-wpm-chars-per-word-single-source.cjs).
const timings = fs.readFileSync(shared('core', 'timing', 'data', 'constants.toml'), 'utf8');
const word = Number(/^wpm_chars_per_word = (\d+)$/m.exec(timings)[1]);
assert.equal(word, corpus.chars_per_word, 'the systems count the same word');
assert.ok(corpus.vectors.length >= 5, 'the vectors are read');
for (const vector of corpus.vectors) {
	const wpm = WPM.computeWpmFromEvents(vector.chars, vector.ms, vector.chars_per_word);
	assert.ok(Math.abs(wpm - vector.wpm) < 1e-9, `${vector.id}: ${wpm}`);
}
for (const perWord of [0, '5'])
	assert.throws(() => WPM.computeWpmFromEvents(5, 1000, perWord), /characters per word/);
for (const [chars, ms] of [
	[5, '1000'],
	[5, 0],
	[5, -1],
	['5', 1000],
	[-5, 1000]
])
	assert.equal(WPM.computeWpmFromEvents(chars, ms), 0, `${chars} characters in ${ms} ms`);
assert.equal(WPM.computeWpmFromEvents(1, 1), 12000, 'one character in one millisecond');
assert.equal(WPM.computeWpmFromEvents(10, 60000, 2), 5);
assert.equal(WPM.computeWpmFromEvents(1, 60000, 0.5), 2);
console.log(
	`[OK] words per minute: the web twin and the Lua canon agree on ${corpus.vectors.length} vectors.`
);
