// tools/test/svelte-site/components/component-page-compare.test.mjs

/**
 * ==============================================================================
 * MODULE: Comparison Page Tests
 * DESCRIPTION:
 * The ranking of the layouts, and two layouts side by side: what each section
 * says, in which order, and where its links and sources lead.
 * ==============================================================================
 */

import { run } from '../../../mutation/modules/svelte-site/index.mjs';
import {
	assert,
	byAttribute,
	classes,
	elements,
	given,
	only,
	renderPage,
	texts
} from '../support/component-page.mjs';

const STUBS = [
	'Board',
	'Catalogue',
	'CompareNav',
	'FingerLoads',
	'MarkedList',
	'PageTitle',
	'PairTable',
	'Ranking',
	'Section'
];
/** A name long enough to need its column widened, and one just not. */
const LONG = 'x'.repeat(25);
const SHORT = 'y'.repeat(24);

const RANKING = {
	head: '<meta data-compare content="x">',
	tables: [
		{
			id: 'fr_wikipedia_1m',
			language: 'fr',
			licence: 'CC0',
			ranking: [{ id: 'a' }],
			metrics: [
				{ id: 'long', name: LONG, unit: '%' },
				{ id: 'short', name: SHORT, unit: 'mm' }
			],
			rows: [
				{
					id: 'ours',
					name: 'Ours',
					ours: true,
					values: [
						{ value: 1234.5, best: true, digits: 2 },
						{ value: 2, best: false, digits: 1 }
					]
				},
				{ id: 'other', name: 'Other', ours: false, values: [] }
			]
		}
	],
	pairs: [{ path: '/compare/a-vs-b', names: ['A', 'B'] }],
	entries: [{ id: 'e' }]
};

/** The ranking page's sections, in order, with their words. */
function rankingSections(out, t) {
	const section = (id, extra = {}) => ({
		...extra,
		kicker: t(`compare.${id}.kicker`),
		title: t(`compare.${id}.title`),
		lead: t(`compare.${id}.lead`)
	});
	assert.deepEqual(given(out, 'Section'), [
		section('layouts.ranking'),
		section('layouts.measures', { tone: 'alt' }),
		section('pair.index'),
		{
			tone: 'alt',
			kicker: t('compare.honest.kicker'),
			title: t('compare.layouts.facts'),
			lead: t('compare.layouts.facts_lead')
		},
		section('families', { tone: 'alt' })
	]);
}

/** The figures of one language, ours in the head that stays in sight, the better value in bold. */
function rankingTable(out, t, number) {
	assert.deepEqual(classes(only(out, 'section')), ['scroll', 'stuck']);
	const [titles, ours, ...more] = elements(only(out, 'thead').inner, 'tr');
	assert.deepEqual(more, []);
	const head = titles.inner;
	assert.deepEqual(texts(head, 'th'), [
		t('compare.layouts.layout'),
		t('compare.layouts.score'),
		`${LONG} (%)`,
		`${SHORT} (mm)`
	]);
	assert.deepEqual(elements(head, 'th').map(classes), [
		[],
		['amount'],
		['amount', 'long'],
		['amount']
	]);
	const rows = elements(only(out, 'tbody').inner, 'tr');
	assert.deepEqual(classes(ours), ['ours']);
	assert.equal(only(ours.inner, 'th').text, 'Ours');
	assert.deepEqual(rows.map(classes), [[]]);
	assert.equal(only(rows[0].inner, 'th').text, 'Other');
	const [best, other] = elements(ours.inner, 'td');
	assert.equal(only(best.inner, 'strong').text, number(1234.5, { minimumFractionDigits: 2 }));
	assert.equal(elements(other.inner, 'strong').length, 0);
	assert.equal(other.text, number(2, { minimumFractionDigits: 1 }));
}

/** Every layout ranked, measured and cited, then the pairs and the families of tools. */
async function ranking() {
	const page = await renderPage('compare', { data: RANKING, stubbed: STUBS, language: 'fr' });
	const { out, head, t, number, navigation } = page;
	assert.equal(elements(head, 'meta')[0].attributes['data-compare'], '');
	assert.deepEqual(given(out, 'PageTitle'), [
		{
			kicker: t('compare.subnav.label'),
			title: t('compare.layouts.heading'),
			lead: t('compare.layouts.lead')
		}
	]);
	assert.equal(given(out, 'CompareNav').length, 1);
	rankingSections(out, t);
	const language = t('compare.layouts.languages.fr');
	assert.deepEqual(given(out, 'Ranking'), [
		{ title: language, note: t('compare.layouts.corpora.fr_wikipedia_1m'), rows: [{ id: 'a' }] }
	]);
	assert.ok(texts(out, 'h3').includes(language));
	assert.equal(only(out, 'section').attributes['aria-label'], language);
	rankingTable(out, t, number);
	const method = t('compare.layouts.method', {
		title: t('compare.layouts.corpora.fr_wikipedia_1m'),
		licence: 'CC0'
	});
	assert.ok(texts(out, 'p').includes(method.replace(/[ \t\r\n]+/g, ' ')));
	assert.deepEqual(given(out, 'Catalogue'), [{ entries: [{ id: 'e' }] }]);
	rankingLinks(out, t, navigation);
}

/** How it is scored, each pair, and the families, the layouts excepted. */
function rankingLinks(out, t, navigation) {
	const links = elements(out, 'a').map((a) => [a.attributes.href, a.text]);
	const families = Object.entries(navigation.COMPARISONS).filter(([id]) => id !== 'layouts');
	assert.equal(families.length, Object.keys(navigation.COMPARISONS).length - 1);
	assert.deepEqual(links, [
		[`/fr${navigation.ROUTES.scoring}`, t('compare.layouts.how')],
		['/fr/compare/a-vs-b', t('compare.pair.index.pair', { first: 'A', second: 'B' })],
		...families.map(([id, route]) => [`/fr${route}`, t(`compare.subnav.${id}`)])
	]);
	for (const [id] of families) assert.ok(texts(out, 'p').includes(t(`compare.families.${id}`)), id);
}

const layout = (slug, extra) => ({
	slug,
	name: slug.toUpperCase(),
	credit: `C${slug}`,
	author: `A${slug}`,
	svg: `<svg data-${slug}></svg>`,
	...extra
});

const PAIR = {
	head: '<meta data-pair content="x">',
	layouts: [
		layout('one', { ours: true }),
		layout('two', { homepage: 'https://two.test' }),
		layout('three', { about: 'https://three.test' })
	],
	words: {
		heading: 'H',
		lead: 'L',
		choose: {
			title: 'CT',
			lead: 'CL',
			items: { one: ['o'], two: ['t'], three: [] }
		},
		uses: { title: 'UT', lead: 'UL', items: { speed: { verdict: 'V', text: 'Tx' } } },
		sides: {
			title: 'ST',
			lead: 'SL',
			items: { one: { strong: ['s'], weak: ['w'] }, two: {}, three: {} }
		},
		boards: { title: 'BT', lead: 'BL', note: 'BN' },
		figures: { title: 'FT', lead: 'FL' },
		story: { title: 'StT', text: ['P1', 'P2'] },
		questions: { title: 'QT', items: [{ question: 'Q', answer: 'R' }] },
		sources: { title: 'SoT' }
	},
	facts: [{ id: 'f' }],
	near: '3',
	texts: [
		{
			language: 'fr',
			rows: [{ id: 'code_python', url: 'https://txt.test', licence: 'PD' }]
		}
	],
	languages: ['fr', 'en'],
	measures: [{ id: 'sfb', cells: [] }],
	fingers: { most: 9, hands: [] },
	lab: '/lab',
	sources: [
		{ title: 'En', url: 'https://en.test', language: 'en', read: '2026-02-03' },
		{ title: 'Fr', url: 'https://fr.test', language: 'fr', read: '2026-03-04' }
	]
};

const UI = (t, id) => t(`compare.pair.${id}`);

/** A pair page: eight sections, alternating, each with its kicker. */
function pairSections(out, t) {
	const { words } = PAIR;
	const section = (id, tone, title, lead) => ({
		...(tone && { tone }),
		kicker: t(`compare.pair.kickers.${id}`),
		title,
		...(lead && { lead })
	});
	assert.deepEqual(given(out, 'Section'), [
		section('choose', '', words.choose.title, words.choose.lead),
		section('uses', 'alt', words.uses.title, words.uses.lead),
		section('sides', '', words.sides.title, words.sides.lead),
		section('boards', 'alt', words.boards.title, words.boards.lead),
		section('figures', '', words.figures.title, words.figures.lead),
		section('story', 'alt', words.story.title),
		section('questions', '', words.questions.title),
		section('sources', 'alt', words.sources.title)
	]);
}

/** The tables of the facts, of each text and of each language's measures. */
function pairTables(out, t) {
	const names = ['ONE', 'TWO', 'THREE'];
	const language = t('compare.pair.languages.fr');
	assert.deepEqual(given(out, 'PairTable'), [
		{
			caption: UI(t, 'facts.caption'),
			corner: UI(t, 'facts.fact'),
			columns: names,
			rows: PAIR.facts,
			worded: true
		},
		{
			caption: `${UI(t, 'marks.caption')} (${language})`,
			corner: `${UI(t, 'marks.text')} (${language})`,
			columns: names,
			rows: [{ ...PAIR.texts[0].rows[0], name: UI(t, 'texts.code_python') }]
		},
		{
			caption: UI(t, 'measures.caption'),
			corner: UI(t, 'measures.measure'),
			columns: ['fr', 'en'].flatMap((id) =>
				names.map((name) =>
					t('compare.pair.measures.column', {
						layout: name,
						language: t(`compare.pair.languages.${id}`)
					})
				)
			),
			rows: [{ id: 'sfb', cells: [], note: UI(t, 'measures.sfb') }]
		}
	]);
	assert.deepEqual(given(out, 'FingerLoads'), [
		{ names, most: 9, hands: [], note: UI(t, 'fingers'), even: true }
	]);
}

/** Each layout's choice, use, points, drawing and way to learn more. */
function pairCards(out, t) {
	const headings = texts(out, 'h3');
	for (const name of ['ONE', 'TWO', 'THREE'])
		assert.ok(headings.includes(t('compare.pair.choose', { name })));
	assert.ok(headings.includes(t('compare.pair.uses.speed')));
	assert.equal(elements(out, 'strong')[0].text, 'V');
	assert.deepEqual(given(out, 'MarkedList'), [
		{ items: ['o'], good: true },
		{ items: ['t'], good: true },
		{ items: [], good: true },
		{ items: ['s'], good: true },
		{ items: ['w'], good: false }
	]);
	const sides = elements(out, 'h4');
	assert.deepEqual(
		sides.map((side) => [classes(side), side.text]),
		[
			[['good', 'side'], UI(t, 'strong')],
			[['bad', 'side'], UI(t, 'weak')]
		]
	);
	assert.deepEqual(
		given(out, 'Board'),
		PAIR.layouts.map(({ name, svg, credit, author }) => ({
			svg,
			label: t('compare.pair.drawing', { name }),
			caption: t('compare.pair.credit', { credit, author })
		}))
	);
}

/** Where every link of the pair page leads. */
function pairLinks(out, t, date) {
	const links = elements(out, 'a').map((a) => [a.attributes.href, a.attributes.rel, a.text]);
	const language = t('compare.pair.languages.fr');
	assert.deepEqual(links, [
		['/fr/ergopti', undefined, t('compare.pair.page', { name: 'ONE' })],
		['https://two.test', 'external', t('compare.pair.site', { name: 'TWO' })],
		['https://three.test', 'external', t('compare.pair.about', { name: 'THREE' })],
		['/fr/lab', undefined, UI(t, 'lab')],
		['/fr/learn/blog/how-ergopti-scores-a-layout', undefined, UI(t, 'scoring')],
		['https://en.test', 'external', 'En'],
		['https://fr.test', 'external', 'Fr'],
		['https://txt.test', 'external', `${UI(t, 'texts.code_python')} (${language})`],
		['/fr/compare', undefined, UI(t, 'all')]
	]);
	const [en, fr] = elements(out, 'a')
		.filter((a) => a.attributes.rel)
		.slice(2, 4);
	assert.equal(en.attributes.lang, 'en', 'a source in another language than the page says so');
	assert.equal(fr.attributes.lang, undefined);
	const items = texts(out, 'li');
	for (const { title, read } of PAIR.sources)
		assert.ok(items.includes(`${title}, ${t('compare.pair.read_on', { date: date(read) })}`));
	assert.ok(items.some((text) => text.endsWith(', PD')));
}

/** The rest of the pair page's words. */
function pairProse(out, t) {
	const paragraphs = texts(out, 'p');
	for (const text of ['Tx', 'BN', 'P1', 'P2', 'R', UI(t, 'limits')])
		assert.ok(paragraphs.includes(text), text);
	assert.ok(paragraphs.includes(t('compare.pair.near', { gap: '3' })));
	const headings = texts(out, 'h3');
	for (const text of ['Q', UI(t, 'facts.title'), UI(t, 'marks.title'), UI(t, 'measures.title')])
		assert.ok(headings.includes(text), text);
	assert.ok(headings.includes(UI(t, 'texts_used')));
	assert.ok(headings.includes('ONE'));
}

/** Two layouts side by side, on the French page. */
async function pair() {
	const page = await renderPage('compare/[pair]', {
		data: PAIR,
		stubbed: STUBS,
		language: 'fr'
	});
	const { out, head, t, date } = page;
	assert.equal(elements(head, 'meta')[0].attributes['data-pair'], '');
	assert.deepEqual(given(out, 'PageTitle'), [
		{ kicker: t('compare.subnav.label'), title: 'H', lead: 'L' }
	]);
	assert.equal(given(out, 'CompareNav').length, 1);
	pairSections(out, t);
	pairTables(out, t);
	pairCards(out, t);
	pairLinks(out, t, date);
	pairProse(out, t);
	const ours = byAttribute(out, 'p', 'class', 'column small ours');
	assert.equal(ours.text, UI(t, 'ours'));
}

/** A pair we have no part in says so. */
async function neitherPair() {
	const data = { ...PAIR, layouts: PAIR.layouts.slice(1) };
	const { out, t } = await renderPage('compare/[pair]', { data, stubbed: STUBS });
	assert.equal(byAttribute(out, 'p', 'class', 'column small ours').text, UI(t, 'neither'));
}

await run('comparison pages', async () => {
	await ranking();
	await pair();
	await neitherPair();
});
