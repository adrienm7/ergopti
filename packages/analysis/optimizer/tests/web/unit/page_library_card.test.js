// packages/analysis/optimizer/tests/web/unit/page_library_card.test.js

/**
 * ==============================================================================
 * MODULE: Library Card Tests
 * DESCRIPTION:
 * Holds the card that compares the optimized layout with the library
 * (LAYOUT_OPTIMIZER_PAGE.libraryCard): the verdict in words, the best existing
 * layout, each alike layout with its gap, bars, facts and buttons, and the
 * bars' key; and, in the same stretch of the page script, how numbers are written
 * and when the app's own typing is listed.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { TEXT, openPage, said } = require('../support/optimizer_page.js');

const page = openPage({ mount: false });
const { libraryCard } = page.window.LAYOUT_OPTIMIZER_PAGE;

const word = (key, values) => said(`layout_optimizer.library.${key}`, values);
const percent = (value) => word('percent', { value });

/** A node as a nested list: its tag, classes and attributes, then what it holds. */
function outline(node) {
	if (node.nodeType === 3) return node.textContent;
	const classes = node.className ? `.${node.className.split(' ').join('.')}` : '';
	const attributes = [...node.attributes]
		.filter(([name, value]) => name !== 'class' || value === '')
		.map(([name, value]) => ` ${name}=${value}`)
		.join('');
	const width = node.style.width === undefined ? '' : ` width=${node.style.width}`;
	return [`${node.localName}${classes}${attributes}${width}`, ...node.childNodes.map(outline)];
}

/** A library entry as librarySummary() lists it. */
function entry(id, values) {
	return Object.assign(
		{
			id,
			name: id.toUpperCase(),
			mark: 123.456,
			gap: 2,
			percent: 1.25,
			incomplete: false,
			similarity: {
				weighted: { sameKey: 40.25, sameFingerRow: 61.75 },
				unweighted: { sameKey: 30.35 }
			}
		},
		values
	);
}

/** The card of a summary, with what its buttons opened. */
function card(values) {
	const opened = [];
	const summary = Object.assign(
		{ verdict: 'small_gap', best: entry('bepo'), smallGap: 3, closest: [] },
		values
	);
	const nodes = libraryCard(page.document, summary, {
		t: (key, fields) => said(key, fields),
		number: (value, digits) => value.toFixed(digits),
		onOpen: (layout, where) => opened.push([layout, where])
	});
	const box = page.document.createElement('div');
	box.append(...nodes);
	return { box, opened, nodes };
}

const buttonsOutline = (id, name) => [
	'div.lo-library-actions',
	...['comparer', 'editor'].map((where) => [
		`button.lo-link type=button data-open=${where} data-layout=${id} aria-label=${word(
			`open_${where}_label`,
			{ name }
		)}`,
		word(`open_${where}`)
	])
];

/** The card of « bepo » as the best layout, « ergol » beside it, node by node. */
const WHOLE_CARD = [
	[
		'p.lo-library-verdict.lo-library-small_gap',
		['span.lo-library-mark aria-hidden=true', '≈'],
		word('verdict.small_gap', { name: 'BEPO', gap: percent('1.25'), threshold: percent('3.00') })
	],
	[
		'section.lo-library-best',
		[
			'p.lo-library-score',
			['strong', '123.5'],
			' ',
			['small', said('layout_analysis.table.score')]
		],
		[
			'div.lo-library-best-text',
			['p.lo-library-kicker', word('best_title')],
			['h4.lo-library-name', 'BEPO'],
			['p.lo-library-alike', word('alike', { value: percent('40.3') })],
			[
				'p.lo-gap.lo-gap-behind',
				['span.lo-gap-mark aria-hidden=true', '▼'],
				word('gap_behind', { gap: percent('1.3') })
			],
			[
				'ul.lo-library-facts',
				['li', word('same_finger', { value: percent('61.8') })],
				['li', word('distinct', { value: percent('30.4') })]
			],
			buttonsOutline('bepo', 'BEPO')
		]
	],
	['h4.lo-library-subtitle', word('closest_title')],
	[
		'ol.lo-library-list',
		[
			'li.lo-library-item.lo-library-is-best data-layout=bepo',
			[
				'header.lo-library-item-head',
				['h5.lo-library-name', 'BEPO'],
				[
					'p.lo-gap.lo-gap-behind',
					['span.lo-gap-mark aria-hidden=true', '▼'],
					word('gap_behind', { gap: percent('1.3') })
				]
			],
			[
				'div.lo-bars aria-hidden=true',
				['span.lo-bar.lo-bar-finger width=61.75%'],
				['span.lo-bar.lo-bar-key width=40.25%']
			],
			['p.lo-library-alike', word('alike', { value: percent('40.3') })],
			[
				'ul.lo-library-facts',
				['li', word('score', { score: '123.46' })],
				['li', word('same_finger', { value: percent('61.8') })],
				['li', word('distinct', { value: percent('30.4') })]
			],
			buttonsOutline('bepo', 'BEPO')
		],
		[
			'li.lo-library-item data-layout=ergol',
			[
				'header.lo-library-item-head',
				['h5.lo-library-name', 'ERGOL'],
				[
					'p.lo-gap.lo-gap-ahead',
					['span.lo-gap-mark aria-hidden=true', '▲'],
					word('gap_ahead', { gap: percent('3.5') })
				]
			],
			[
				'div.lo-bars aria-hidden=true',
				['span.lo-bar.lo-bar-finger width=0%'],
				['span.lo-bar.lo-bar-key width=100%']
			],
			['p.lo-library-alike', word('alike', { value: percent('120.0') })],
			[
				'ul.lo-library-facts',
				['li', word('score', { score: '98.00' })],
				['li', word('same_finger', { value: percent('-5.0') })],
				['li', word('distinct', { value: percent('7.0') })],
				['li.lo-bad', word('incomplete')]
			],
			buttonsOutline('ergol', 'ERGOL')
		]
	],
	[
		'ul.lo-library-legend.lo-muted',
		['li.lo-legend-item', ['span.lo-swatch.lo-bar-key aria-hidden=true'], word('legend_key')],
		['li.lo-legend-item', ['span.lo-swatch.lo-bar-finger aria-hidden=true'], word('legend_finger')]
	]
];

test('the whole card: verdict, best layout, alike layouts and the bars key', () => {
	const best = entry('bepo');
	const other = entry('ergol', {
		mark: 98,
		gap: -4,
		percent: -3.45,
		incomplete: true,
		similarity: { weighted: { sameKey: 120, sameFingerRow: -5 }, unweighted: { sameKey: 7 } }
	});
	const { nodes } = card({ best, closest: [best, other], smallGap: 3 });

	assert.deepEqual([...nodes].map(outline), WHOLE_CARD);
});

test('the bars stay within their track', () => {
	const similarity = (sameFingerRow, sameKey) => ({
		weighted: { sameKey, sameFingerRow },
		unweighted: { sameKey: 0 }
	});
	const { box } = card({
		closest: [
			entry('ergol', { similarity: similarity(130, -2) }),
			entry('azerty', { similarity: similarity(100, 0) })
		]
	});

	assert.deepEqual(
		box.querySelectorAll('.lo-bar').map((bar) => bar.style.width),
		['100%', '0%', '100%', '0%']
	);
});

test('each verdict has its glyph, and its gap is written without a sign', () => {
	const verdicts = [
		['optimized_ahead', '▲', 5.5, '5.50'],
		['existing_better', '★', -2.125, '2.13']
	];
	for (const [verdict, glyph, gap, written] of verdicts) {
		const { nodes } = card({ verdict, best: entry('bepo', { percent: gap }), smallGap: 0.5 });
		assert.deepEqual(outline(nodes[0]), [
			`p.lo-library-verdict.lo-library-${verdict}`,
			['span.lo-library-mark aria-hidden=true', glyph],
			word(`verdict.${verdict}`, {
				name: 'BEPO',
				gap: percent(written),
				threshold: percent('0.50')
			})
		]);
	}
});

test('a layout scoring as the optimized one says so, with no direction', () => {
	const { box } = card({ best: entry('bepo', { gap: 0, percent: 0 }) });

	assert.deepEqual(outline(box.querySelector('.lo-gap')), [
		'p.lo-gap.lo-gap-same',
		['span.lo-gap-mark aria-hidden=true', '='],
		word('gap_same')
	]);
});

test('each button opens its own layout where it says', () => {
	const best = entry('bepo');
	const other = entry('ergol');
	const { box, opened } = card({ best, closest: [other] });

	for (const button of box.querySelectorAll('button')) button.click();

	assert.deepEqual(
		opened.map(([layout, where]) => [layout.id, where]),
		[
			['bepo', 'comparer'],
			['bepo', 'editor'],
			['ergol', 'comparer'],
			['ergol', 'editor']
		]
	);
	assert.equal(opened[0][0], best);
	assert.equal(opened[2][0], other);
});

// ============================
// ===== Numbers, typing ======
// ============================

test("numbers are written in the page's language", () => {
	const french = openPage({
		mount: false,
		before: (window) => (window._i18n_strings['_meta.locale'] = 'fr')
	});
	const { numberLocale, formatNumber } = french.window.LAYOUT_OPTIMIZER_PAGE;

	assert.equal(numberLocale(), 'fr');
	assert.equal(formatNumber(1234.56, 1), '1\u202f234,6');
});

/** The corpus picker's choice and its first entry. */
const corpus = (opened) => [
	opened.$('lo-corpus').value,
	opened.$('lo-corpus').querySelector('option').textContent
];

test("the app's typing is the default corpus, sent before or after the page is mounted", () => {
	const app = openPage({ mount: false });
	const send = () =>
		app.document.dispatchEvent({ type: 'studio-ngrams', detail: app.E.ngramsFromText(TEXT) });
	send();

	app.window.LAYOUT_OPTIMIZER_PAGE.mount(app.root, {});

	const [value, label] = corpus(app);
	assert.equal(label, said('layout_analysis.corpus.my_typing'));
	assert.equal(app.$('lo-corpus').querySelector('option').value, value);
});

test('typing sent once the page is mounted joins its corpora', () => {
	const app = openPage();
	const before = corpus(app)[1];

	app.document.dispatchEvent({ type: 'studio-ngrams', detail: app.E.ngramsFromText(TEXT) });

	assert.notEqual(before, said('layout_analysis.corpus.my_typing'));
	assert.equal(corpus(app)[1], said('layout_analysis.corpus.my_typing'));
});
