// tools/test/svelte-site/components/component-compare.test.mjs

/**
 * ==============================================================================
 * MODULE: Comparison Component Tests
 * DESCRIPTION:
 * What a visitor reads when comparing tools and layouts: the tables, the cards,
 * their marks and their sources, in the order and words the site promises.
 * ==============================================================================
 */

import { run } from '../../../mutation/modules/svelte-site/index.mjs';
import {
	assert,
	byAttribute,
	classes,
	elements,
	hrefs,
	languagePage,
	only,
	texts
} from '../support/component-page.mjs';

const SITE = 'lib/components/site';
const TICK = 'M4 13l5 5L20 7';
const CROSS = 'M6 6l12 12M18 6L6 18';

/** The markup of a component on an English or French page. */
async function on(language, name, props, route) {
	const page = await languagePage(language, route);
	return { ...page, out: await page.html(`${SITE}/${name}.svelte`, props) };
}

/** A tick is green, a cross is not, and a screen reader skips both. */
async function marks() {
	for (const [good, shape, names] of [
		[true, TICK, ['good']],
		[false, CROSS, []]
	]) {
		const { out } = await on('en', 'Verdict', { good });
		const svg = only(out, 'svg');
		assert.equal(svg.attributes['aria-hidden'], 'true');
		assert.deepEqual(classes(svg), names);
		assert.equal(only(out, 'path').attributes.d, shape);
	}
	const { out } = await on('en', 'MarkedList', { items: ['One', 'Two'], good: false });
	assert.deepEqual(texts(out, 'li'), ['One', 'Two']);
	assert.deepEqual(
		elements(out, 'path').map((path) => path.attributes.d),
		[CROSS, CROSS]
	);
}

/** A row of a chart: a name, a bar of its share, and its value. */
async function bar() {
	const { out } = await on('en', 'Bar', { name: 'N', share: 40, value: '4' });
	const spans = elements(out, 'span');
	assert.equal(spans[0].text, 'N');
	assert.equal(spans[1].attributes['aria-hidden'], 'true');
	assert.equal(spans[2].attributes.style, '--share: 40%');
	assert.equal(spans.at(-1).text, '4');
}

/** A ranking: a title, its note, and one bar per layout with a whole score. */
async function ranking() {
	const rows = [
		{ id: 'a', name: 'Alpha', score: 1234.6, share: 100, ours: false },
		{ id: 'b', name: 'Beta', score: 3, share: 30, ours: true }
	];
	const { out, number } = await on('en', 'Ranking', { title: 'T', note: 'N', rows });
	assert.equal(only(out, 'strong').text, 'T');
	assert.equal(only(out, 'small').text, 'N');
	const items = elements(out, 'li');
	assert.deepEqual(items.map(classes), [[], ['ours']]);
	assert.deepEqual(
		elements(out, 'span')
			.filter((span) => classes(span).includes('score'))
			.map((span) => span.text),
		[number(1235), '3']
	);
	assert.deepEqual(
		elements(out, 'span')
			.filter((span) => span.attributes.style)
			.map((span) => span.attributes.style),
		['--share: 100%', '--share: 30%']
	);
}

const HANDS = [
	{
		hand: 'left',
		fingers: [
			{ finger: 'pinky', shares: [2, 4] },
			{ finger: 'index', shares: [8, 1] }
		]
	}
];

/** Each finger's share on two layouts, the first one marked unless they stand equal. */
async function fingerLoads() {
	const { out, t, number } = await on('fr', 'FingerLoads', {
		names: ['Ours', 'Theirs'],
		most: 8,
		hands: HANDS
	});
	const percent = (share) =>
		number(share / 100, { style: 'percent', minimumFractionDigits: 1, maximumFractionDigits: 1 });
	assert.equal(only(out, 'h3').text, t('layout.load.title'));
	assert.equal(only(out, 'h4').text, t('layout.load.left'));
	assert.deepEqual(texts(out, 'strong'), [t('layout.load.pinky'), t('layout.load.index')]);
	const rows = elements(out, 'p').filter((p) => !classes(p).includes('note'));
	assert.deepEqual(rows.map(classes), [['ours'], [], ['ours'], []]);
	const spans = elements(out, 'span');
	assert.deepEqual(
		spans.filter((span) => classes(span).includes('name')).map((span) => span.text),
		['Ours', 'Theirs', 'Ours', 'Theirs']
	);
	assert.deepEqual(
		spans.filter((span) => classes(span).includes('score')).map((span) => span.text),
		[2, 4, 8, 1].map(percent)
	);
	assert.deepEqual(
		spans.filter((span) => span.attributes.style).map((span) => span.attributes.style),
		['--share: 25%', '--share: 50%', '--share: 100%', '--share: 12.5%']
	);
	assert.equal(byAttribute(out, 'p', 'class', 'note').text, t('layout.load.note'));
}

/** Its own note, and two layouts of equal standing. */
async function evenLoads() {
	const { out } = await on('en', 'FingerLoads', {
		names: ['Ours', 'Theirs'],
		most: 8,
		hands: HANDS,
		note: 'Mine',
		even: true
	});
	const rows = elements(out, 'p').filter((p) => !classes(p).includes('note'));
	assert.deepEqual(rows.map(classes), [['even', 'ours'], ['even'], ['even', 'ours'], ['even']]);
	assert.equal(byAttribute(out, 'p', 'class', 'note').text, 'Mine');
}

/** The resting keys of each layout, hand by hand. */
async function homeRows() {
	const rows = [{ name: 'Alpha', keys: ['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h'], value: '70 %' }];
	const { out, t } = await on('en', 'HomeRows', { rows });
	assert.equal(only(out, 'h3').text, t('layout.rest.title'));
	assert.equal(only(out, 'h4').text, 'Alpha');
	const hands = elements(out, 'kbd').filter((kbd) => classes(kbd).includes('keys'));
	assert.deepEqual(
		hands.map((hand) => texts(hand.inner, 'kbd')),
		[
			['a', 'b', 'c', 'd'],
			['e', 'f', 'g', 'h']
		]
	);
	assert.ok(texts(out, 'p').includes(t('layout.rest.share', { value: '70 %' })));
	assert.equal(byAttribute(out, 'p', 'class', 'note').text, t('layout.rest.note'));
}

const PAIR = {
	caption: 'Cap',
	corner: 'Measure',
	columns: ['A', 'B'],
	rows: [
		{
			id: 'r1',
			name: 'Speed',
			note: 'per word',
			cells: [
				{ slug: 'a', value: '1', best: true, good: true },
				{ slug: 'b', value: '2', best: false, good: false }
			]
		},
		{
			id: 'r2',
			name: 'Words',
			cells: [
				{ slug: 'a', value: 'x', best: false },
				{ slug: 'b', value: 'y', best: false }
			]
		}
	]
};

/** The better value is bold, and a tick or a cross says who has it. */
async function pairTable() {
	const { out } = await on('en', 'PairTable', PAIR);
	assert.equal(only(out, 'section').attributes['aria-label'], 'Cap');
	assert.deepEqual(classes(only(out, 'table')), ['matrix']);
	const head = elements(out, 'thead')[0].inner;
	assert.deepEqual(texts(head, 'th'), ['Measure', 'A', 'B']);
	assert.deepEqual(elements(head, 'th').map(classes), [[], ['layout-name'], ['layout-name']]);
	for (const th of elements(head, 'th')) assert.equal(th.attributes.scope, 'col');
	const rows = elements(only(out, 'tbody').inner, 'tr');
	assert.equal(only(rows[0].inner, 'small').text, 'per word');
	assert.equal(elements(rows[1].inner, 'small').length, 0);
	assert.equal(only(rows[0].inner, 'th').attributes.scope, 'row');
	const cells = elements(rows[0].inner, 'td');
	assert.deepEqual(cells.map(classes), [['amount'], ['amount']]);
	assert.equal(only(cells[0].inner, 'strong').text, '1');
	assert.equal(elements(cells[1].inner, 'strong').length, 0);
	assert.equal(only(cells[0].inner, 'path').attributes.d, TICK);
	assert.equal(only(cells[1].inner, 'path').attributes.d, CROSS);
	assert.equal(elements(rows[1].inner, 'svg').length, 0);
	assert.deepEqual(texts(rows[1].inner, 'td'), ['x', 'y']);
}

/** A table of words folds its cells and heads no figures. */
async function wordedPairTable() {
	const { out } = await on('en', 'PairTable', { ...PAIR, worded: true });
	assert.deepEqual(classes(only(out, 'table')), ['matrix', 'worded']);
	for (const cell of [...elements(out, 'td'), ...elements(out, 'th')])
		assert.deepEqual(classes(cell), []);
}

await run('comparison components', async () => {
	await marks();
	await bar();
	await ranking();
	await fingerLoads();
	await evenLoads();
	await homeRows();
	await pairTable();
	await wordedPairTable();
});
