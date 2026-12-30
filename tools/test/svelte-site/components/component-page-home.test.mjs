// tools/test/svelte-site/components/component-page-home.test.mjs

/**
 * ==============================================================================
 * MODULE: Home Page Tests
 * DESCRIPTION:
 * The first page: its download, its four tools, its measures and figures, and
 * the ways into the rest of the site.
 * ==============================================================================
 */

import { run } from '../../../mutation/modules/svelte-site/index.mjs';
import {
	assert,
	byAttribute,
	classes,
	elements,
	given,
	MARKED_PATHS,
	only,
	renderPage,
	stubsOf,
	texts
} from '../support/component-page.mjs';

const STUBS = [
	'Board',
	'Community',
	'EntryFinder',
	'Figures',
	'Ideas',
	'Keys',
	'MainDownload',
	'Ranking',
	'Section'
];

const DATA = {
	head: '<meta data-home content="x">',
	main: { windows: '/w.exe', stage: ' (beta)' },
	svg: '<svg data-home-board></svg>',
	pressed: { source: '/ergopti/layers', words: {}, buttons: [] },
	version: '9.1',
	homeRow: ['a', 'b'],
	tools: { app: 'What the app does.', lab: 'What the Lab does.', trainer: 'What it teaches.' },
	expansion: { keys: ['c'], output: 'expanded' },
	french: [
		{ id: 'ours', ours: true, share: 30 },
		{ id: 'other', ours: false, share: 80 }
	],
	entries: 42,
	sfb: { ours: 1.5, theirs: 4, other: 'Other', metrics: 7 },
	counts: { hotstrings: 2000 },
	figures: [{ id: 'languages', value: 1234, unit: 'ms', conditions: 'on a PC' }],
	articles: [{ href: '/learn/a', title: 'Article A' }],
	articlesLanguage: 'en'
};

const home = (data, language = 'en', options = undefined) =>
	renderPage('', {
		data,
		language,
		stubbed: STUBS,
		options: options && { stubs: { ...stubsOf(STUBS), ...options } }
	});

/** The title, the download and the drawing. */
async function hero() {
	const page = await home(DATA, 'fr');
	const { out, head, t } = page;
	assert.equal(elements(head, 'meta')[0].attributes['data-home'], '');
	assert.equal(only(out, 'h1').text, t('home.hero.title'));
	assert.ok(texts(out, 'p').includes(t('home.hero.lead')));
	assert.deepEqual(given(out, 'MainDownload'), [DATA.main]);
	const [layout] = elements(out, 'a');
	assert.deepEqual([layout.attributes.href, layout.text], ['/fr/ergopti', t('home.hero.layout')]);
	const pledge = byAttribute(out, 'aside', 'aria-label', t('pledge.label'));
	assert.deepEqual(texts(pledge.inner, 'p'), [
		`${t('pledge.never')} ${t('pledge.ever')}`,
		t('pledge.home')
	]);
	assert.deepEqual(given(out, 'Board'), [
		{
			stage: true,
			svg: DATA.svg,
			pressed: DATA.pressed,
			label: t('home.hero.board'),
			caption: t('home.hero.caption', { version: '9.1' })
		}
	]);
}

/** Every section, in order, with its words. */
async function sections() {
	const { out, t } = await home(DATA);
	const section = (id, extra = {}) => ({
		...extra,
		kicker: t(`home.${id}.kicker`),
		title: t(`home.${id}.title`, { count: 4 }),
		lead: t(`home.${id}.lead`)
	});
	assert.deepEqual(given(out, 'Section'), [
		section('tools', { tone: 'alt' }),
		section('expansion'),
		section('measure', { tone: 'alt' }),
		section('figures', { tone: 'night' }),
		{ kicker: t('home.limits.kicker'), title: t('home.limits.title') },
		section('learn', { tone: 'alt' })
	]);
	assert.deepEqual(given(out, 'Ideas'), [
		{ path: 'home.limits.items', ids: ['phone', 'cloud', 'signature', 'packages'], pairs: true }
	]);
	assert.equal(given(out, 'Community').length, 1);
}

/** The four tools: a sketch of each, its name and its page. */
async function tools() {
	const { out, t, navigation } = await home(DATA);
	const cards = elements(out, 'li').filter((li) => classes(li).includes('card'));
	const ids = ['layout', 'app', 'lab', 'trainer'];
	const routes = [
		navigation.ROUTES.layout,
		navigation.ROUTES.app,
		navigation.ROUTES.lab,
		navigation.ROUTES.trainer
	];
	assert.deepEqual(
		cards.map((card) => [
			only(card.inner, 'h3').text,
			only(card.inner, 'a').attributes.href,
			only(card.inner, 'a').text
		]),
		ids.map((id, i) => [t(`products.${id}`), routes[i], t(`home.tools.${id}.link`)])
	);
	cards.forEach((card, i) => {
		const paragraphs = texts(card.inner, 'p');
		assert.ok(paragraphs.includes(t(`home.tools.${ids[i]}.kind`)));
		// The layout alone has a sentence of its own: the features say what the others do.
		const says = ids[i] === 'layout' ? t('home.tools.layout.text') : DATA.tools[ids[i]];
		assert.ok(paragraphs.includes(says), ids[i]);
		assert.equal(only(card.inner, 'div').attributes['aria-hidden'], 'true');
	});
	sketches(cards, t);
}

/** Keys for the layout and the app, a small chart for the Lab, a half-typed title for the trainer. */
function sketches(cards, t) {
	const [layout, app, lab, trainer] = cards.map((card) => only(card.inner, 'div').inner);
	const keys = (markup) => given(markup, 'Keys');
	assert.deepEqual(keys(layout), [{ keys: ['a', 'b'] }]);
	assert.deepEqual(keys(app), [{ keys: ['c'] }]);
	assert.equal(only(app, 'samp').text, 'expanded');
	assert.equal(elements(layout, 'samp').length + elements(lab, 'samp').length, 0);
	const bars = elements(lab, 'span').filter((span) => span.attributes.style);
	assert.deepEqual(
		bars.map((bar) => [bar.attributes.style, classes(bar)]),
		[
			['--share: 30%', ['ours']],
			['--share: 80%', []]
		]
	);
	assert.equal(keys(lab).length, 0);
	const title = t('home.hero.title');
	const spans = elements(trainer, 'span');
	const done = spans.find((span) => classes(span).includes('done'));
	const next = spans.find((span) => classes(span).includes('next'));
	assert.equal(done.text, title.slice(0, 13).trim());
	assert.equal(next.text, title.slice(13, 14).trim());
	assert.equal(spans[0].text, title);
}

/** The search over the expansions, the measures and the honest note. */
async function measures() {
	const page = await home(DATA, 'en', MARKED_PATHS);
	const { out, t, number, navigation } = page;
	assert.deepEqual(given(out, 'EntryFinder'), [
		{ source: `/at[${navigation.ROUTES.expansion}]/entries.json` }
	]);
	assert.deepEqual(given(out, 'Ranking'), [
		{ title: t('home.measure.french'), note: t('home.measure.corpus'), rows: DATA.french }
	]);
	const honest = byAttribute(out, 'p', 'class', 'honest');
	const percent = (value) => number(value, { minimumFractionDigits: 2 });
	assert.equal(
		honest.text,
		t('home.measure.honest', { ...DATA.sfb, ours: percent(1.5), theirs: percent(4) })
	);
	const without = await home({ ...DATA, sfb: null });
	assert.equal(elements(without.out, 'p').filter((p) => classes(p).includes('honest')).length, 0);
}

/** Every link of the page, and the figures it is given. */
async function linksAndFigures() {
	const { out, t, number, navigation } = await home(DATA, 'fr');
	const { ROUTES } = navigation;
	const links = elements(out, 'a').map((a) => [a.attributes.href, a.text]);
	const fr = (route) => `/fr${route}`;
	const proofs = [
		[navigation.REPOSITORY, t('pledge.code')],
		[fr(`${ROUTES.app}#privacy`), t('pledge.online')],
		...(navigation.LEGAL_PUBLISHED ? [[fr(ROUTES.privacy), t('pledge.policy')]] : [])
	];
	assert.deepEqual(links.slice(1, 1 + proofs.length), proofs);
	assert.deepEqual(links.slice(5 + proofs.length), [
		[fr(ROUTES.expansion), t('home.expansion.link', { count: 42 })],
		[fr(ROUTES.compare), t('home.measure.all')],
		[fr(ROUTES.scoring), t('home.measure.link')],
		[fr('/learn/a'), 'Article A'],
		[fr(ROUTES.learn), t('home.learn.link')]
	]);
	const article = elements(out, 'a').find((a) => a.text === 'Article A');
	assert.equal(article.attributes.lang, 'en');
	assert.deepEqual(given(out, 'Figures'), [
		{
			items: [
				{ value: number(2000), text: t('home.figures.hotstrings') },
				{ value: `${number(1234)} ms`, text: t('home.figures.languages'), note: 'on a PC' }
			]
		}
	]);
}

await run('home page', async () => {
	await hero();
	await sections();
	await tools();
	await measures();
	await linksAndFigures();
});
