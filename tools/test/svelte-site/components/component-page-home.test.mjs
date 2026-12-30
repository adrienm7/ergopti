// tools/test/svelte-site/components/component-page-home.test.mjs

/**
 * ==============================================================================
 * MODULE: Home Page Tests
 * DESCRIPTION:
 * The first page: the app and its download first, what it does on a computer and
 * on a phone, then our layout, the tools, the figures and the ways into the site.
 * ==============================================================================
 */

import { run } from '../../../mutation/modules/svelte-site/index.mjs';
import {
	APP_ROUTE,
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

/** The stubs of the page; the features and the expansions stay real. */
const STUBS = [
	'Board',
	'Community',
	'EntryFinder',
	'Figures',
	'Ideas',
	'Keys',
	'MainDownload',
	'PhonePictures',
	'Section',
	'TapHold'
];

const feature = (id) => ({ id, name: `Name of ${id}`, summary: `What ${id} does.` });
const DATA = {
	head: '<meta data-home content="x">',
	main: { windows: '/w.exe', stage: ' (beta)' },
	svg: '<svg data-home-board></svg>',
	pressed: { source: '/ergopti/layers', words: {}, buttons: [] },
	version: '9.1',
	threshold: 190,
	computer: ['text-expansion', 'touchpad-gestures'].map(feature),
	phone: ['phone-sums'].map(feature),
	pictures: { common: 'C', accents: 'A', drawn: 'D' },
	tools: { lab: 'What the Lab does.', trainer: 'What it teaches.' },
	expansions: [{ keys: ['c'], output: 'expanded' }],
	french: [
		{ id: 'ours', ours: true, share: 30 },
		{ id: 'other', ours: false, share: 80 }
	],
	entries: 42,
	counts: { hotstrings: 2000 },
	figures: [{ id: 'languages', value: 1234, unit: 'ms', conditions: 'on a PC' }],
	articles: [{ href: '/learn/a', title: 'Article A' }],
	articlesLanguage: 'en'
};

const home = (language = 'en', options = undefined) =>
	renderPage('', {
		data: DATA,
		language,
		stubbed: STUBS,
		options: options && { stubs: { ...stubsOf(STUBS), ...options } }
	});

/** The title, the download, and the app at work: abbreviations and a keyboard anyone knows. */
async function hero() {
	const { out, head, t } = await home('fr');
	assert.equal(elements(head, 'meta')[0].attributes['data-home'], '');
	assert.equal(only(out, 'h1').text, t('home.hero.title'));
	assert.equal(only(only(out, 'h1').inner, 'em').text, t('home.hero.magic'));
	assert.ok(texts(out, 'p').includes(t('home.hero.lead')));
	assert.ok(t('home.hero.lead').startsWith(t('products.app')), 'the app opens the page');
	assert.deepEqual(given(out, 'MainDownload'), [DATA.main]);
	const [app] = elements(out, 'a');
	assert.deepEqual([app.attributes.href, app.text], [`/fr/${APP_ROUTE}`, t('home.hero.app')]);
	assert.deepEqual(given(out, 'Keys'), [{ keys: ['c'] }]);
	assert.equal(only(out, 'samp').text, 'expanded');
	assert.deepEqual(given(out, 'PhonePictures'), [{ pictures: ['C'] }, { pictures: ['A', 'D'] }]);
	const pledge = byAttribute(out, 'aside', 'aria-label', t('pledge.label'));
	assert.deepEqual(texts(pledge.inner, 'p'), [
		`${t('pledge.never')} ${t('pledge.ever')}`,
		t('pledge.home')
	]);
}

/** Every section, in order: the app on both kinds of device comes before the layout. */
async function sections() {
	const { out, t } = await home();
	const section = (path, extra = {}) => ({
		...extra,
		kicker: t(`${path}.kicker`),
		title: t(`${path}.title`),
		lead: t(`${path}.lead`, { ms: 190, stage: DATA.main.stage })
	});
	assert.deepEqual(given(out, 'Section'), [
		section('home.computer', { id: 'computer', tone: 'alt' }),
		section('home.expansion'),
		section('app.taphold', { tone: 'alt' }),
		section('home.phone', { id: 'phone' }),
		section('home.figures', { tone: 'night' }),
		section('home.layout', { id: 'layout' }),
		section('home.tools', { tone: 'alt' }),
		{ kicker: t('home.limits.kicker'), title: t('home.limits.title') },
		section('home.learn', { tone: 'alt' })
	]);
	assert.deepEqual(given(out, 'Ideas'), [
		{ path: 'home.limits.items', ids: ['phone', 'cloud', 'signature', 'packages'], pairs: true }
	]);
	assert.deepEqual(given(out, 'TapHold'), [{ threshold: 190 }]);
	assert.equal(given(out, 'Community').length, 1);
}

/** What the app does, in the words of the features, and our layout drawn. */
async function shown() {
	const { out, t } = await home();
	const paragraphs = texts(out, 'p');
	for (const { name, summary } of [...DATA.computer, ...DATA.phone]) {
		assert.ok(texts(out, 'h3').includes(name), name);
		assert.ok(paragraphs.includes(summary), summary);
	}
	assert.deepEqual(given(out, 'Board'), [
		{
			svg: DATA.svg,
			pressed: DATA.pressed,
			label: t('home.layout.board'),
			caption: t('home.layout.caption', { version: '9.1' })
		}
	]);
}

/** The two tools of the site: a sketch of each, its name and its page. */
async function tools() {
	const { out, t, navigation } = await home();
	const cards = elements(out, 'li').filter((li) => elements(li.inner, 'div').length > 0);
	const ids = ['lab', 'trainer'];
	assert.deepEqual(
		cards.map((card) => [
			only(card.inner, 'h3').text,
			only(card.inner, 'a').attributes.href,
			only(card.inner, 'a').text
		]),
		ids.map((id) => [t(`products.${id}`), navigation.ROUTES[id], t(`home.tools.${id}.link`)])
	);
	cards.forEach((card, i) => {
		const paragraphs = texts(card.inner, 'p');
		assert.ok(paragraphs.includes(t(`home.tools.${ids[i]}.kind`)));
		assert.ok(paragraphs.includes(DATA.tools[ids[i]]), ids[i]);
		assert.equal(only(card.inner, 'div').attributes['aria-hidden'], 'true');
	});
	sketches(cards, t);
}

/** A small chart for the Lab, a half-typed title for the trainer. */
function sketches(cards, t) {
	const [lab, trainer] = cards.map((card) => only(card.inner, 'div').inner);
	const bars = elements(lab, 'span').filter((span) => span.attributes.style);
	assert.deepEqual(
		bars.map((bar) => [bar.attributes.style, classes(bar)]),
		[
			['--share: 30%', ['ours']],
			['--share: 80%', []]
		]
	);
	const title = t('home.hero.title');
	const spans = elements(trainer, 'span');
	const done = spans.find((span) => classes(span).includes('done'));
	const next = spans.find((span) => classes(span).includes('next'));
	assert.equal(done.text, title.slice(0, 10).trim());
	assert.equal(next.text, title.slice(10, 11).trim());
	assert.equal(spans[0].text, title);
}

/** The search over the expansions asks the file of this page's folder. */
async function search() {
	const { out, navigation } = await home('en', MARKED_PATHS);
	assert.deepEqual(given(out, 'EntryFinder'), [
		{ source: `/at[${navigation.ROUTES.expansion}]/entries.json` }
	]);
}

/** Every link of the page, and the figures it is given. */
async function linksAndFigures() {
	const { out, t, number, navigation } = await home('fr');
	const { ROUTES } = navigation;
	const links = elements(out, 'a').map((a) => [a.attributes.href, a.text]);
	const fr = (route) => `/fr${route}`;
	assert.deepEqual(links.slice(1), [
		[navigation.REPOSITORY, t('pledge.code')],
		[fr(`${ROUTES.app}#privacy`), t('pledge.online')],
		...(navigation.LEGAL_PUBLISHED ? [[fr(ROUTES.privacy), t('pledge.policy')]] : []),
		[fr(ROUTES.actions), t('app.features.gestures.link')],
		[fr(ROUTES.features), t('home.computer.link')],
		[fr(ROUTES.expansion), t('home.expansion.link', { count: 42 })],
		[fr(ROUTES.keys), t('app.taphold.link')],
		[fr(ROUTES.phone), t('phone.link')],
		[fr(ROUTES.layout), t('home.layout.link')],
		[fr(ROUTES.compare), t('home.layout.compare')],
		[fr(ROUTES.lab), t('home.tools.lab.link')],
		[fr(ROUTES.trainer), t('home.tools.trainer.link')],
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
	await shown();
	await tools();
	await search();
	await linksAndFigures();
});
