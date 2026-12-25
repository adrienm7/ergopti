// tools/test/analyzer-comparer/movement-figures.test.cjs

/**
 * ==============================================================================
 * MODULE: Comparer Words, Typing and Metrics
 * DESCRIPTION:
 * The effort per word, the layers, the ways of typing and the rules, and every
 * metric with its verdict, alone and beside a comparison.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	E,
	NBSP,
	ZWSP,
	TEXT,
	say,
	metric,
	num,
	plus,
	points,
	cells,
	col,
	row,
	td,
	grid,
	bars,
	drawn,
	run
} = require('./movement-helpers.cjs');

/** The words: the mean of both layouts, the spread and the fifteen hardest. */
async function wordsCase(s) {
	const { $, openView, shown, text } = s;
	await openView('trace');
	const words = E().wordsFromText(TEXT);
	const effort = (id) => E().wordEfforts(s.last.layouts.get(id), words, { keyboard: 'iso' });
	for (const [main, versus, name] of [
		['personal', 'qwerty', 'QWERTY (US)'],
		['qwerty', 'personal', 'Mine'],
		['qwerty', 'twin', 'Twin'],
		['personal', '']
	]) {
		await shown(main, versus);
		const own = effort(main);
		const mean = say('words.mean', {
			mean: num(own.mean, 1),
			words: own.words.length,
			unsupported: own.unsupported.length
		});
		const theirs = versus && effort(versus).mean;
		assert.equal(
			text('la-words-mean'),
			versus
				? `${mean} ${say('words.mean_versus', {
						layout: name,
						mean: num(theirs, 1),
						delta: plus(own.mean - theirs, 1)
					})}`
				: mean
		);
		assert.deepEqual([$('la-words-none').hidden, $('la-words-body').hidden], [true, false]);
		const bins = E().effortDistribution(own.words, 10);
		assert.deepEqual(
			bars($('la-words-bins')),
			drawn(
				bins.map((bin) => [
					say('words.bin', { from: num(bin.from, 0), to: num(bin.to, 0) }),
					bin.share
				]),
				Math.max(...bins.map((bin) => bin.share))
			)
		);
		assert.ok(own.words.length > 15 && own.unsupported.length > 0);
		assert.deepEqual(grid($('la-words')), {
			head: [['Word', 'Times in the corpus', 'Effort (points)', 'Mostly from'].map(col)],
			body: own.words.slice(0, 15).map((entry) => {
				const most = Math.max(...Object.values(entry.parts));
				const id = Object.keys(entry.parts).find((key) => entry.parts[key] === most);
				return [
					`td.la-keys ${entry.word}`,
					td(`${entry.count}${NBSP}times`),
					td(points(num(entry.effort, 1))),
					td(`${metric(id)} ${points(num(most, 1))}`)
				];
			})
		});
	}
}

/** The layers, the ways of typing (an invisible character by its code) and the rules. */
async function typingCase(s) {
	const { $, openView, shown, text } = s;
	await openView('typing');
	const own = s.last.of('personal');
	const layers = ['modifier_usage', 'altgr_usage', 'dead_key_usage'];
	assert.ok(layers.every((id) => own.metrics[id] > 0));
	assert.deepEqual(
		bars($('la-layers')),
		drawn(
			layers.map((id) => [metric(id), own.metrics[id]]),
			100
		)
	);
	const all = E().typingRows(own, s.last.layouts.get('personal'));
	assert.ok(all.length > 12, `${all.length} characters with a choice`);
	assert.equal(
		text('la-typing-caption'),
		say('details.typing_caption', {
			share: num(own.typing.changed, 2),
			count: own.typing.alternatives
		})
	);
	const names = { [NBSP]: 'U+00A0', [ZWSP]: 'U+200B' };
	const top = all.slice(0, 12);
	// Both invisible characters and the chord that only starts and ends with one.
	for (const char of [NBSP, ZWSP, ` ${NBSP}`])
		assert.ok(
			top.some((entry) => entry.char === char),
			JSON.stringify(char)
		);
	assert.ok(top.some((entry) => entry.ways.length > 1));
	assert.deepEqual(grid($('la-typing')), {
		head: [['Character', 'Ways used (share)'].map(col)],
		body: top.map((entry) => [
			row(names[entry.char] || entry.char),
			td(
				entry.ways
					.map((way) => `${say(`typing.${way.kind}`)} ${way.keys} (${num(way.share, 0)}%)`)
					.join(' · ')
			)
		])
	});
	assert.equal($('la-typing').hidden, false);
	await shown('qwerty');
	assert.equal(text('la-typing-caption'), say('details.typing_none'));
	assert.deepEqual([$('la-typing').hidden, $('la-typing').children.length], [true, 0]);
	const { accents, pairs, digits } = s.last.of('qwerty').simplicity;
	assert.equal(accents, null);
	assert.deepEqual(
		$('la-simplicity').children.map((part) => [part.localName, cells(part.children)]),
		[
			[
				'tbody',
				[
					[row(say('simplicity.accents')), td('not measured')],
					[row(say('simplicity.pairs')), td(`${num(pairs.value, 0)}%`)],
					[row(say('simplicity.digits')), td(`${num(digits.value, 0)}%`)]
				]
			]
		]
	);
}

// A verdict as the page writes it: its mark, then its word.
const VERDICTS = {
	better: '▲ better',
	worse: '▼ worse',
	same: '= equal',
	none: 'not scored'
};

/** Each verdict's class; its mark repeats the word: drawn only, none where unscored. */
function verdictsAre(s, entries) {
	const cells = s.all('#la-metrics .la-verdict');
	assert.deepEqual(
		cells.map((node) => node.className),
		entries.map(({ verdict }) => `la-verdict la-verdict-${verdict}`)
	);
	assert.deepEqual(
		cells.map((node) =>
			node.children.map((mark) => [
				mark.className,
				mark.getAttribute('aria-hidden'),
				mark.textContent
			])
		),
		entries.map(({ verdict }) =>
			verdict === 'none' ? [] : [['la-verdict-mark', 'true', VERDICTS[verdict][0]]]
		)
	);
}

/** Every metric, alone then beside a better, a worse and an equal layout. */
async function metricsCase(s) {
	const { $, openView, shown } = s;
	await openView('figures');
	const seen = new Set();
	for (const [main, name, versus, other] of [
		['qwerty', 'QWERTY (US)'],
		['personal', 'Mine', 'qwerty', 'QWERTY (US)'],
		['qwerty', 'QWERTY (US)', 'personal', 'Mine'],
		['twin', 'Twin', 'qwerty', 'QWERTY (US)']
	]) {
		await shown(main, versus);
		const own = s.last.of(main);
		const diff = versus && E().diff(own, s.last.of(versus));
		const withUnit = (id, value) => {
			const { unit } = E().METRICS[id];
			if (unit === '%') return `${value}%`;
			return `${value}${NBSP}${say(`unit.${unit}`)}`;
		};
		const delta = ({ verdict }, value) => {
			seen.add(verdict);
			return `td.la-delta ${value} ${VERDICTS[verdict]}`;
		};
		assert.deepEqual(grid($('la-metrics')), {
			head: [['Metric', name, ...(versus ? [other, 'Difference'] : [])].map(col)],
			body: (versus
				? [
						[
							row(say('table.score')),
							td(points(num(diff.score.a, 1))),
							td(points(num(diff.score.b, 1))),
							delta(diff.score, points(plus(diff.score.delta, 1)))
						]
					]
				: []
			).concat(
				Object.keys(E().METRICS).map((id) => {
					const digits = E().metricDigits(id);
					const base = [row(`${metric(id)} i`), td(withUnit(id, num(own.metrics[id], digits)))];
					if (!versus) return base;
					const entry = diff.metrics[id];
					return base.concat(
						td(withUnit(id, num(entry.b, digits))),
						delta(entry, withUnit(id, plus(entry.delta, digits)))
					);
				})
			)
		});
		verdictsAre(s, versus ? [diff.score, ...Object.values(diff.metrics)] : []);
		assert.deepEqual(
			s.all('#la-metrics tbody .la-info').map((node) => node.dataset.info),
			Object.keys(E().METRICS)
		);
	}
	assert.deepEqual([...seen].sort(), ['better', 'none', 'same', 'worse']);
}

run('trace', [wordsCase, typingCase, metricsCase]);
