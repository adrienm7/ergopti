// tools/test/svelte-site/components/component-page-app.test.mjs

/**
 * ==============================================================================
 * MODULE: Application And Layout Page Tests
 * DESCRIPTION:
 * The pages that present the two products: their sections, their figures, the
 * links their cards add, and the lists of what each key and gesture does.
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
	only,
	renderPage,
	texts
} from '../support/component-page.mjs';

/** The stubs of the pages; Ideas and FeatureIdeas stay real, for what the page adds to its items. */
const STUBS = [
	'AppPages',
	'Board',
	'Community',
	'Downloads',
	'Figures',
	'Film',
	'FingerLoads',
	'HomeRows',
	'Keys',
	'LayeredBoard',
	'MainDownload',
	'PageTitle',
	'Ranking',
	'Section',
	'TapHold'
];

const APP = {
	head: '<meta data-app content="x">',
	main: { windows: '/w.exe', stage: ' (beta)' },
	systems: [
		{ id: 'macos', app: '/m' },
		{ id: 'windows', app: '/w.exe' }
	],
	expansions: [{ keys: ['b', 'c'], output: 'because' }],
	entries: 12,
	threshold: 190,
	features: ['french-corrections', 'touchpad-gestures', 'wrap-selection'].map((id) => ({
		id,
		name: `Name of ${id}`,
		summary: `What ${id} does.`,
		details: 'More.',
		example: 'Such as this.',
		on: false
	})),
	counts: { hotstrings: 2000 },
	figures: [{ id: 'languages', value: 1234, unit: 'ms', conditions: 'on a PC' }]
};

/** The sections of the app's page, with the words each is given. */
function appSections(out, t) {
	const section = (id, keys = ['title', 'lead'], extra = {}) => ({
		...extra,
		kicker: t(`app.${id}.kicker`),
		...Object.fromEntries(keys.map((key) => [key, t(`app.${id}.${key}`, { ms: 190 })]))
	});
	assert.deepEqual(given(out, 'Section'), [
		section('film', undefined, { id: 'film' }),
		section('expansion', undefined, { id: 'expansion', tone: 'alt' }),
		section('taphold', undefined, { id: 'taphold' }),
		section('features', undefined, { id: 'features', tone: 'alt' }),
		section('readers', ['title']),
		section('figures', ['title'], { tone: 'alt' }),
		section('privacy', undefined, { id: 'privacy', tone: 'night' }),
		section('download', undefined, { id: 'download', tone: 'alt' })
	]);
}

/** The hero: the product, the download for Windows visitors and what comes next. */
async function appHero() {
	const page = await renderPage(APP_ROUTE, { data: APP, stubbed: STUBS, language: 'fr' });
	const { out, head, t } = page;
	assert.equal(elements(head, 'meta')[0].attributes['data-app'], '');
	assert.equal(only(out, 'h1').text, t('products.app'));
	const paragraphs = texts(out, 'p');
	assert.ok(paragraphs.includes(t('app.hero.tag')) && paragraphs.includes(t('app.hero.lead')));
	assert.deepEqual(given(out, 'MainDownload'), [APP.main]);
	const [more] = elements(out, 'a');
	assert.deepEqual([more.attributes.href, more.text], ['#expansion', t('app.hero.more')]);
	for (const name of ['AppPages', 'Film', 'Community'])
		assert.equal(given(out, name).length, 1, name);
	assert.deepEqual(given(out, 'TapHold'), [{ threshold: 190 }]);
	assert.deepEqual(given(out, 'Downloads'), [{ systems: APP.systems }]);
	appSections(out, t);
}

/** Expansions shown as keys and words, the figures, and what stays on the machine. */
async function appBody() {
	const { out, t, list, number, navigation } = await renderPage(APP_ROUTE, {
		data: APP,
		stubbed: STUBS
	});
	assert.deepEqual(given(out, 'Keys'), [{ keys: ['b', 'c'] }]);
	assert.equal(only(out, 'samp').text, 'because');
	const arrow = byAttribute(out, 'span', 'role', 'img');
	assert.equal(arrow.attributes['aria-label'], t('app.expansion.becomes'));
	const notes = elements(out, 'p').filter((p) => classes(p).includes('note'));
	assert.deepEqual(
		notes.map((note) => note.text),
		[t('app.taphold.mac'), t('app.taphold.letters')]
	);
	assert.deepEqual(given(out, 'Figures'), [
		{
			items: [
				{ value: number(2000), text: t('home.figures.hotstrings') },
				{ value: `${number(1234)} ms`, text: t('home.figures.languages'), note: 'on a PC' }
			]
		}
	]);
	const none = byAttribute(out, 'ul', 'class', 'none');
	assert.deepEqual(texts(none.inner, 'li'), list('app.privacy.none'));
	appOnline(out, t, list, navigation);
	appLinks(out, t, navigation);
}

/** What needs the network, and the privacy page once it is published. */
function appOnline(out, t, list, navigation) {
	const online = byAttribute(out, 'div', 'class', 'online column');
	assert.equal(elements(online.inner, 'h3')[0].text, t('app.privacy.online_title'));
	assert.deepEqual(texts(online.inner, 'li'), list('app.privacy.online'));
	const privacy = elements(online.inner, 'a').map((a) => [a.attributes.href, a.text]);
	assert.deepEqual(
		privacy,
		navigation.LEGAL_PUBLISHED ? [[navigation.ROUTES.privacy, t('app.privacy.link')]] : []
	);
}

/** The expansions, the keys and the features with a page of their own lead there. */
function appLinks(out, t, { ROUTES }) {
	const links = elements(out, 'a').map((a) => [a.attributes.href, a.text]);
	for (const [href, text] of [
		[ROUTES.expansion, t('app.expansion.link', { count: 12 })],
		[ROUTES.keys, t('app.taphold.link')],
		[ROUTES.expansion, t('app.features.autocorrect.link')],
		[ROUTES.actions, t('app.features.gestures.link')]
	])
		assert.ok(
			links.some((link) => link[0] === href && link[1] === text),
			text
		);
	const ideas = elements(out, 'li').filter((li) => classes(li).includes('card'));
	assert.deepEqual(
		ideas.map((card) => elements(card.inner, 'a').length),
		[1, 1, 0]
	);
	const lists = elements(out, 'ul').filter((ul) => classes(ul).includes('features'));
	assert.deepEqual(lists.map(classes), [
		['cards', 'features', 'pairs'],
		['features', 'pairs']
	]);
	const headings = texts(lists[0].inner, 'h3');
	assert.deepEqual(
		headings,
		APP.features.map(({ name }) => name)
	);
	assert.deepEqual(
		texts(lists[0].inner, 'p'),
		APP.features.map(({ summary }) => summary),
		'a card holds one sentence, not all that is said of the feature'
	);
	assert.deepEqual(
		texts(lists[1].inner, 'h3'),
		['code', 'writing', 'languages', 'comfort'].map((id) => t(`app.readers.items.${id}.title`))
	);
}

const LAYOUT = {
	head: '<meta data-layout content="x">',
	board: { id: 'b' },
	version: '5.0',
	measures: [
		{ id: 'distance', unit: 'm', digits: 2, ours: 3, theirs: 5 },
		{ id: 'home_row', unit: '%', digits: 1, ours: 62.5, theirs: 34 }
	],
	homeRows: { ours: ['o'], theirs: ['q'] },
	fingers: { most: 3, hands: [] },
	facts: [
		{ id: 'extended', keys: ['x'] },
		{ id: 'emulated', keys: ['y'] },
		{ id: 'rolls', keys: ['z'] }
	],
	punctuation: [{ id: 'shift', svg: '<svg data-code></svg>' }],
	french: [{ id: 'f' }],
	behind: [{ id: 'sfb', unit: '%', digits: 2, ours: 1, theirs: 2, other: 'Other' }]
};

/** A measure as the page writes it: a share in percent, or a number and its unit. */
function measured(number, value, { unit, digits }) {
	return unit === '%'
		? number(value / 100, { style: 'percent', minimumFractionDigits: digits })
		: `${number(value, { minimumFractionDigits: digits })} ${unit}`;
}

/** The layout's hero, its figures and the home rows beside AZERTY's. */
async function layoutTop() {
	const page = await renderPage('ergopti', {
		data: LAYOUT,
		stubbed: STUBS,
		language: 'fr'
	});
	const { out, head, t, number, navigation } = page;
	assert.equal(elements(head, 'meta')[0].attributes['data-layout'], '');
	assert.equal(only(out, 'h1').text, t('products.layout'));
	const paragraphs = texts(out, 'p');
	assert.ok(paragraphs.includes(t('layout.tag')) && paragraphs.includes(t('layout.lead')));
	const [download, trial] = elements(out, 'a');
	assert.deepEqual(
		[download.attributes.href, download.text],
		['/fr/download#layout', t('layout.download')]
	);
	assert.deepEqual(
		[trial.attributes.href, trial.text],
		[`/fr${navigation.TRY_LAYOUT}`, t('layout.try')]
	);
	assert.deepEqual(given(out, 'LayeredBoard'), [
		{
			stage: true,
			board: LAYOUT.board,
			label: t('layout.board'),
			version: t('layout.version', { version: '5.0' }),
			route: navigation.ROUTES.layout
		}
	]);
	layoutFigures(out, t, number);
}

/** The measures against the usual layout, ours first and where we are behind. */
function layoutFigures(out, t, number) {
	const item = (row, note) => ({
		value: measured(number, row.ours, row),
		text: t(`layout.numbers.${row.id}`),
		note: t(note, { ...row, value: measured(number, row.theirs, row) })
	});
	assert.deepEqual(given(out, 'Figures'), [
		{ items: LAYOUT.measures.map((row) => item(row, 'layout.numbers.against')) },
		{ items: LAYOUT.behind.map((row) => item(row, 'layout.honest.better')) }
	]);
	const home = LAYOUT.measures[1];
	assert.deepEqual(given(out, 'HomeRows'), [
		{
			rows: [
				{ name: t('products.layout'), keys: ['o'], value: measured(number, 62.5, home) },
				{ name: 'AZERTY', keys: ['q'], value: measured(number, 34, home) }
			]
		}
	]);
	assert.deepEqual(given(out, 'FingerLoads'), [
		{ names: [t('products.layout'), 'AZERTY'], most: 3, hands: [] }
	]);
}

/** Its facts with their keys and pages, the punctuation, the ranking and the limits. */
async function layoutRest() {
	const { out, t, navigation } = await renderPage('ergopti', {
		data: LAYOUT,
		stubbed: STUBS
	});
	const { ROUTES } = navigation;
	assert.deepEqual(given(out, 'Keys'), [{ keys: ['x'] }, { keys: ['y'] }, { keys: ['z'] }]);
	const cards = elements(out, 'li').filter((li) => classes(li).includes('card'));
	assert.deepEqual(
		cards.map((card) => elements(card.inner, 'a').map((a) => [a.attributes.href, a.text])),
		[
			[[ROUTES.layoutPlus, t('layout.facts.extended.link')]],
			[[ROUTES.download, t('layout.facts.emulated.link')]],
			[]
		]
	);
	for (const card of cards)
		assert.equal(byAttribute(card.inner, 'p', 'class', 'sketch').attributes['aria-hidden'], 'true');
	assert.deepEqual(given(out, 'Board'), [
		{
			svg: '<svg data-code></svg>',
			label: t('layout.punctuation.shift.board'),
			caption: t('layout.punctuation.shift.caption')
		}
	]);
	assert.deepEqual(given(out, 'Ranking'), [
		{ title: t('home.measure.french'), note: t('home.measure.corpus'), rows: LAYOUT.french }
	]);
	assert.equal(given(out, 'Community').length, 1);
	const links = elements(out, 'a')
		.slice(-4)
		.map((a) => [a.attributes.href, a.text]);
	assert.deepEqual(links, [
		[ROUTES.compare, t('layout.next.link')],
		[ROUTES.compromises, t('layout.honest.compromises')],
		[ROUTES.notFor, t('layout.honest.not_for')],
		[ROUTES.layoutHistory, t('history.link')]
	]);
	layoutSections(out, t);
}

/** The sections of the layout's page, in order. */
function layoutSections(out, t) {
	const section = (id, extra = {}, lead = 'lead') => ({
		...extra,
		kicker: t(`layout.${id}.kicker`),
		title: t(`layout.${id}.title`),
		...(lead && { lead: t(`layout.${id}.${lead}`, { count: 1 }) })
	});
	assert.deepEqual(given(out, 'Section'), [
		section('numbers', { tone: 'alt' }),
		section('facts', {}, null),
		section('punctuation', { id: 'punctuation', tone: 'alt' }),
		section('next', {}, 'text'),
		section('honest', { tone: 'night' }, 'text')
	]);
}

await run('application and layout pages', async () => {
	await appHero();
	await appBody();
	await layoutTop();
	await layoutRest();
});
