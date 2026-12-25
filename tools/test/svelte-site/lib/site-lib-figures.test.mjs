// tools/test/svelte-site/lib/site-lib-figures.test.mjs

/**
 * ==============================================================================
 * MODULE: Comparison Figures Behaviour
 * DESCRIPTION:
 * What the words of a comparison are filled with, which layout is called
 * better, and the claims that stop a build when the measures no longer back
 * them.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { openSite, run } from '../../../mutation/modules/svelte-site/index.mjs';

const PAIR = [
	{ slug: 'a', metrics: 'la' },
	{ slug: 'b', metrics: 'lb' }
];

/** A text where the two layouts have the given scores, sfb and reach. */
const corpus = (id, language, a, b) => ({
	id,
	language,
	results: [
		{ layout: 'la', mark: a[0], metrics: { sfb: a[1], reach: a[2] } },
		{ layout: 'lb', mark: b[0], metrics: { sfb: b[1], reach: b[2] } }
	]
});

const data = (corpora) => ({
	metrics: [
		{ id: 'sfb', better: 'lower', digits: 2, unit: '%' },
		{ id: 'reach', better: 'none', digits: 0, unit: 'mm' }
	],
	corpora
});

const DATA = data([
	corpus('fr_wikipedia_1m', 'fr', [110, 1, 5], [100, 3, 7]),
	corpus('fr_other', 'fr', [100, 3, 5], [130, 1, 7]),
	corpus('en_wikipedia_1m', 'en', [101, 2, 5], [100, 2, 7])
]);

/** What is measured and which layout is ahead. */
function checkMeasures(figures) {
	const fail = (message) => new Error(`layout comparison: ${message}`);

	assert.deepEqual({ ...figures.MAIN_TEXTS }, { fr: 'fr_wikipedia_1m', en: 'en_wikipedia_1m' });
	assert.equal(figures.LEVEL, 'level');
	assert.equal(figures.NEAR_TIE, 0.02);

	assert.deepEqual(figures.measured(DATA, 'fr', 'sfb', 'lb'), {
		value: 3,
		better: 'lower',
		digits: 2,
		unit: '%'
	});
	assert.deepEqual(figures.measured(DATA, 'fr_other', 'mark', 'lb'), {
		value: 130,
		better: 'higher',
		digits: 1,
		unit: null
	});
	assert.throws(() => figures.measured(DATA, 'de', 'sfb', 'la'), fail('no text de'));
	assert.throws(() => figures.measured(DATA, 'fr', 'nope', 'la'), fail('no measure nope'));
	assert.throws(
		() => figures.measured(DATA, 'fr', 'sfb', 'lz'),
		fail('lz is not measured on fr_wikipedia_1m')
	);

	// Lower is better for sfb, higher for the score.
	assert.equal(figures.aheadOn(DATA, 'fr', 'sfb', PAIR), 'a');
	assert.equal(figures.aheadOn(DATA, 'fr_other', 'sfb', PAIR), 'b');
	assert.equal(figures.aheadOn(DATA, 'fr', 'mark', PAIR), 'a');
	assert.equal(figures.aheadOn(DATA, 'fr_other', 'mark', PAIR), 'b');
	assert.equal(figures.aheadOn(DATA, 'en', 'sfb', PAIR), 'level');
	assert.throws(
		() => figures.aheadOn(DATA, 'fr', 'reach', PAIR),
		fail('reach has no better direction')
	);
	// A near tie is 2 % of the smaller value for a measure, 2 points for a score.
	const close = data([
		corpus('at', 'x', [102, 100, 0], [100, 102, 0]),
		corpus('over', 'x', [102.5, 100, 0], [100, 102.5, 0]),
		corpus('small', 'x', [3, 1, 0], [1, 1.015, 0])
	]);
	assert.equal(figures.aheadOn(close, 'at', 'sfb', PAIR), 'level');
	assert.equal(figures.aheadOn(close, 'at', 'mark', PAIR), 'level');
	assert.equal(figures.aheadOn(close, 'over', 'sfb', PAIR), 'a');
	assert.equal(figures.aheadOn(close, 'over', 'mark', PAIR), 'a');
	assert.equal(figures.aheadOn(close, 'small', 'sfb', PAIR), 'level');
	assert.equal(figures.aheadOn(close, 'small', 'mark', PAIR), 'level');

	// The share is that of the smaller of the two values.
	const smaller = data([corpus('t', 'x', [0, 100, 0], [0, 102.03, 0])]);
	assert.equal(figures.aheadOn(smaller, 't', 'sfb', PAIR), 'a');

	assert.deepEqual(figures.winsIn(DATA, 'fr', PAIR), { texts: 2, level: 0, a: 1, b: 1 });
	assert.deepEqual(figures.winsIn(DATA, 'en', PAIR), { texts: 1, level: 1, a: 0, b: 0 });

	assert.deepEqual(figures.averageMark(DATA, 'fr', 'lb'), { value: 115, digits: 1, unit: null });
	assert.equal(figures.aheadOnAverage(DATA, 'fr', PAIR), 'b');
	assert.equal(figures.aheadOnAverage(DATA, 'en', PAIR), 'level');
	const gap = (a, b) => data([corpus('t', 'x', [a, 1, 0], [b, 1, 0])]);
	assert.equal(figures.aheadOnAverage(gap(102, 100), 'x', PAIR), 'level');
	assert.equal(figures.aheadOnAverage(gap(103, 100), 'x', PAIR), 'a');
}

/** The claims of the words, and the figures they are filled with. */
function checkWords(figures) {
	const fail = (message) => new Error(`layout comparison: ${message}`);
	const gap = (a, b) => data([corpus('t', 'x', [a, 1, 0], [b, 1, 0])]);

	// Every claimed order must beat the next by more than a near tie.
	figures.checkAverages(DATA, { fr: ['lb', 'la'] });
	figures.checkAverages(DATA, { fr: ['lb'] });
	assert.throws(
		() => figures.checkAverages(DATA, { fr: ['la', 'lb'] }),
		fail('in fr, la does not beat lb')
	);
	assert.throws(
		() => figures.checkAverages(gap(102, 100), { x: ['la', 'lb'] }),
		fail('in x, la does not beat lb')
	);
	figures.checkAverages(gap(103, 100), { x: ['la', 'lb'] });
	const three = data([corpus('t', 'x', [110, 1, 0], [105, 1, 0])]);
	three.corpora[0].results.push({ layout: 'lc', mark: 104, metrics: {} });
	assert.throws(
		() => figures.checkAverages(three, { x: ['la', 'lb', 'lc'] }),
		fail('in x, lb does not beat lc')
	);

	figures.checkLevelAverages(DATA, ['en'], PAIR);
	assert.throws(
		() => figures.checkLevelAverages(DATA, ['en', 'fr'], PAIR),
		fail('in fr, b is ahead')
	);

	assert.equal(figures.percentFewer(DATA, 'fr', 'sfb', 'la', 'lb'), 67);
	for (const [low, high, text] of [
		['lb', 'la', 'fr'],
		['la', 'lb', 'en']
	])
		assert.throws(
			() => figures.percentFewer(DATA, text, 'sfb', low, high),
			fail(`${low} is not lower on sfb`)
		);

	figures.checkClaims(DATA, { 'fr.sfb': 'a', 'en.sfb': 'level' }, PAIR);
	assert.throws(
		() => figures.checkClaims(DATA, { 'fr.sfb': 'a', 'fr_other.sfb': 'a' }, PAIR),
		fail('on fr_other.sfb the words say a, the data b')
	);

	const half = data([
		corpus('exact', 'x', [1, 2, 0], [1, 4, 0]),
		corpus('more', 'x', [1, 2.1, 0], [1, 4, 0])
	]);
	figures.checkHalves(half, { 'exact.sfb': 'a' }, PAIR);
	assert.throws(
		() => figures.checkHalves(half, { 'more.sfb': 'a' }, PAIR),
		fail('on more.sfb, a has more than half')
	);
	assert.throws(
		() => figures.checkHalves(half, { 'exact.sfb': 'b' }, PAIR),
		fail('on exact.sfb, b has more than half')
	);

	// The layout named is the one held to half, wherever it stands in the pair.
	figures.checkHalves(
		data([corpus('second', 'x', [1, 4, 0], [1, 1, 0])]),
		{ 'second.sfb': 'b' },
		PAIR
	);

	const seen = [];
	const filled = figures.withFigures(
		{ a: '{fr.sfb.x-y} and {ahead.b}', b: ['{k.v}', 'no {slot} {1.a} {a.}'] },
		(path, slot) => {
			seen.push([path, slot]);
			return path.join('+');
		}
	);
	assert.deepEqual(filled, { a: 'fr+sfb+x-y and ahead+b', b: ['k+v', 'no {slot} {1.a} {a.}'] });
	assert.deepEqual(seen[0], [['fr', 'sfb', 'x-y'], '{fr.sfb.x-y}']);
}

await run('comparison figures', async () => {
	const figures = await openSite().import('lib/compare/figures.js');
	checkMeasures(figures);
	checkWords(figures);
});
