// tools/test/test-metrics-wpm-canon.cjs

/**
 * ==============================================================================
 * MODULE: Words Per Minute Canon Gate
 * DESCRIPTION:
 * The shared web pages compute words per minute with metrics_wpm.js, the
 * twin of the Lua drivers' metrics.lua compute_wpm_from_events. This gate
 * replays the shared vectors (_shared/tests/corpus/keystats/wpm_vectors.json)
 * on the served twin; both Lua suites replay the same file
 * (_shared/tests/lua/metrics/wpm_canon_contract.lua), and the Lua constant is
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
const lua = fs.readFileSync(shared('metrics', 'engine', 'metrics.lua'), 'utf8');
const luaWord = Number(/M\.DEFAULT_CHARS_PER_WORD\s*=\s*(\d+)/.exec(lua)[1]);
assert.equal(luaWord, corpus.chars_per_word, 'the Lua canon counts the same word');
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
assert.equal(WPM.computeWpmFromEvents(0, 1000, 0), 0, 'without a character no word is measured');
assert.equal(WPM.computeWpmFromEvents(1, 1), 12000, 'one character in one millisecond');
assert.equal(WPM.computeWpmFromEvents(10, 60000, 2), 5);
assert.equal(WPM.computeWpmFromEvents(1, 60000, 0.5), 2);
console.log(
	`[OK] words per minute: the web twin and the Lua canon agree on ${corpus.vectors.length} vectors.`
);
