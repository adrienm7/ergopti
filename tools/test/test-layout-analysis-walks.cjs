// tools/test/test-layout-analysis-walks.cjs

/**
 * ==============================================================================
 * TEST: Layout Analysis Walks Agree
 * DESCRIPTION:
 * The engine walks a corpus's key trigrams two ways: one call per key trigram
 * when an analysis groups each key's worst n-grams (keyGroups), and a loop that
 * adds each count to its kind otherwise (a whole library ranked). Both measure
 * the same stream, so every number of the two analyses must be the same to the
 * last bit: a ranking and the details of one of its layouts show one score.
 *
 * WHAT IT COVERS:
 * 1. Library layouts of every kind of path: with and without characters of
 *    several ways, dead keys, repeat and magic keys, thumb letters.
 * 2. Whole counts (the loop) and fractional ones (a blend: one by one).
 * 3. The layouts analysed one after the other on one table, so a buffer the
 *    loop leaves dirty shows in the next layout.
 * 4. The movement table, whose classes are kept per board: a layout measured
 *    after the others reads as in an engine that measured nothing else.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { shared } = require('../lib/paths.cjs');

// One layout in this many of the library: every origin, in a few seconds.
const SAMPLE_STEP = 24;
const CORPUS = 'fr_autonomy';

/** An engine of its own, with no memo of another's analyses, and the corpus. */
function loadEngine() {
	const sandbox = {};
	vm.createContext(sandbox);
	for (const file of [
		'_generated/analysis_data.js',
		'analysis_engine.js',
		`_generated/corpus_${CORPUS}.js`
	])
		vm.runInContext(fs.readFileSync(shared('ui', 'layout_analysis', file), 'utf8'), sandbox);
	return {
		E: vm.runInContext('LAYOUT_ANALYSIS', sandbox),
		corpus: vm.runInContext('LAYOUT_ANALYSIS_CORPORA', sandbox)[CORPUS]
	};
}

const { E, corpus } = loadEngine();

/** The numbers of an analysis, without the groups only one of the two walks lists. */
function numbers(result) {
	const { topGroups, keys, ...rest } = result;
	void topGroups;
	const plain = Object.fromEntries(
		Object.entries(keys).map(([code, { worst, ...key }]) => [code, (void worst, key)])
	);
	return JSON.parse(JSON.stringify({ ...rest, keys: plain }));
}

const halved = (counts) =>
	Object.fromEntries(Object.entries(counts).map(([text, n]) => [text, n + 0.5]));
const tables = {
	whole: E.prepareNgrams(corpus),
	fractional: E.prepareNgrams({
		chars: halved(corpus.chars),
		bigrams: halved(corpus.bigrams),
		trigrams: halved(corpus.trigrams)
	})
};
const layouts = E.libraryLayouts().filter((_, i) => i % SAMPLE_STEP === 0);
let severalWays = 0;
for (const [kind, table] of Object.entries(tables))
	for (const layout of layouts) {
		const fast = E.analyse(layout, table, {});
		const grouped = E.analyse(layout, table, { keyGroups: true });
		assert.deepEqual(numbers(fast), numbers(grouped), `${layout.id} on the ${kind} counts`);
		if (fast.typing.alternatives > 0) severalWays++;
	}
assert.ok(layouts.length > 20, 'the library sample is not empty');
assert.ok(
	severalWays > 0 && severalWays < 2 * layouts.length,
	'the sample types some characters several ways, and some layouts none'
);
const plain = (value) => JSON.parse(JSON.stringify(value));
const movement = layouts.map((layout) => plain(E.movementTable(layout, tables.whole, {})));
for (const at of [0, layouts.length - 1]) {
	const alone = loadEngine();
	const table = alone.E.prepareNgrams(alone.corpus);
	assert.deepEqual(
		movement[at],
		plain(alone.E.movementTable(alone.E.libraryLayouts()[at * SAMPLE_STEP], table, {})),
		`${layouts[at].id}: its movement table does not depend on the layouts measured before`
	);
}
console.log(
	`test-layout-analysis-walks: ${layouts.length} layouts, whole and fractional counts, one stream.`
);
