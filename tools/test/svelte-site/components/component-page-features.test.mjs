// tools/test/svelte-site/components/component-page-features.test.mjs

/**
 * ==============================================================================
 * MODULE: Feature Page Tests
 * DESCRIPTION:
 * What the application does: every feature against the systems, then the page of
 * one system with what it has, what it lacks and what each version brought.
 *
 * ROOT CAUSE ENCODED:
 * The lists are complete without a script, and every link of a list leads to a
 * place that is on the page.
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
	openStubbedPage as open,
	rendered,
	sectionHeading as section,
	texts
} from '../support/component-page.mjs';

const links = (html) => elements(html, 'a').map((a) => [a.attributes.href, a.text]);
const ON_WINDOWS = { id: 'windows', name: 'Windows' };
const ON_MACOS = { id: 'macos', name: 'macOS' };

/** One feature, by default one that says nothing but its name and its sentence. */
const feature = (more = {}) => ({
	id: 'star',
	name: 'Star key',
	summary: 'It repeats.',
	details: null,
	example: null,
	note: null,
	on: null,
	since: null,
	page: null,
	guide: null,
	picture: null,
	settings: [],
	repeated: 0,
	...more
});

/** A feature says only what is known of it. */
async function shortEntry() {
	const { html } = await rendered('en', 'FeatureEntry', { feature: feature() });
	assert.equal(only(html, 'article').attributes.id, 'star');
	assert.equal(only(html, 'h3').text, 'Star key');
	assert.deepEqual(texts(html, 'p'), ['It repeats.']);
	for (const name of ['details', 'a', 'img']) assert.equal(elements(html, name).length, 0, name);
}

/** A feature with all it may say: its state, its page, its picture and its settings. */
async function fullEntry() {
	const full = feature({
		details: 'More.',
		example: 'such as',
		note: 'Young.',
		on: true,
		since: '1.2',
		page: 'keys',
		settings: [{ id: 'a', name: 'Delay' }],
		repeated: 2
	});
	const picture = { scene: 'star', width: 1080, height: 700 };
	const { html, t, navigation } = await rendered('fr', 'FeatureEntry', { feature: full, picture });
	assert.deepEqual(texts(html, 'p'), [
		'It repeats.',
		'Young.',
		'More.',
		`${t('features.system.example')} such as`,
		`${t('features.system.on')} · ${t('features.system.since', { version: '1.2' })}`,
		t('features.system.more', { page: t('keys.name') })
	]);
	assert.equal(only(html, 'a').attributes.href, `/fr${navigation.ROUTES.keys}`);
	assert.equal(only(html, 'summary').text, t('features.system.settings', { count: 3 }));
	assert.deepEqual(texts(only(html, 'details').inner, 'li'), [
		'Delay',
		t('features.system.repeated', { count: 2 })
	]);
	assert.equal(elements(html, 'img').length, 2);
}

/** One with a guide leads to it, by a link that names the feature. */
async function guidedEntry() {
	const guided = feature({ guide: '/how/star' });
	const { html, t } = await rendered('fr', 'FeatureEntry', { feature: guided });
	assert.deepEqual(links(html), [['/fr/how/star', t('features.guide.how', { name: 'Star key' })]]);
}

const GUIDE = {
	id: 'star',
	name: 'Star key',
	summary: 'It repeats.',
	details: 'More.',
	example: 'such as',
	pictures: [{ scene: 'star', width: 10, height: 20 }],
	windows: [
		{ light: 'a.webp', dark: 'b.webp', alt: 'The window.', caption: 'Window', width: 30, height: 9 }
	],
	ways: [
		{
			systems: ['windows', 'linux'],
			title: 'On Windows and Linux',
			steps: ['Open.', 'Click.']
		},
		{ systems: ['android'], title: 'On Android', steps: ['Tap.'] }
	],
	tips: [{ systems: null, text: 'Quick.' }],
	limits: [{ systems: 'Android', text: 'Slow.' }],
	states: [
		{ id: 'windows', name: 'Windows', word: 'Yes', since: '1.2', why: null },
		{ id: 'ios', name: 'iOS', word: 'No', since: null, why: 'No room.' }
	],
	related: [{ id: 'theme', name: 'Theme', route: '/how/theme' }]
};
const GUIDE_ROUTE = `${APP_ROUTE}/features/[feature=feature]`;

/** A guide: every way in full, each known by its systems, then where it exists. */
async function guide() {
	const { out, t, navigation } = await open(GUIDE_ROUTE, GUIDE, 'fr');
	assert.deepEqual(given(out, 'PageTitle'), [
		{ kicker: t('features.name'), title: 'Star key', lead: 'It repeats.' }
	]);
	assert.deepEqual(
		elements(out, 'li')
			.filter(({ attributes }) => attributes['data-systems'])
			.map(({ attributes, inner }) => [
				attributes['data-systems'],
				only(inner, 'h3').text,
				texts(only(inner, 'ol').inner, 'li')
			]),
		[
			['windows linux', 'On Windows and Linux', ['Open.', 'Click.']],
			['android', 'On Android', ['Tap.']]
		]
	);
	assert.deepEqual(texts(out, 'h3').slice(2), [
		t('features.guide.tips'),
		t('features.guide.limits')
	]);
	assert.deepEqual(texts(out, 'strong'), ['Android'], 'only what some systems share names them');
	assert.deepEqual(
		elements(out, 'dd').map(({ text }) => text.replace(/\s+/g, ' ').trim()),
		[t('features.guide.where.since', { word: 'Yes', version: '1.2' }), 'No No room.']
	);
	assert.deepEqual(
		elements(out, 'img').map(({ attributes: { src, alt } }) => [src, alt === 'The window.']),
		[
			['/a.webp', true],
			['/b.webp', true],
			['/img/phone/star-light.png', false],
			['/img/phone/star-dark.png', false]
		],
		'the window then the phone, each in its two looks'
	);
	assert.deepEqual(links(out), [
		[`/fr${navigation.ROUTES.features}`, t('features.guide.all')],
		['/fr/how/theme', 'Theme']
	]);
	assert.equal(given(out, 'Section').length, 3);
}

/** One that has nothing more to say shows no empty title. */
async function shortGuide() {
	const short = { ...GUIDE, details: null, example: null, pictures: [], related: [] };
	short.windows = [];
	Object.assign(short, { tips: [], limits: [] });
	const { out } = await open(GUIDE_ROUTE, short);
	assert.equal(given(out, 'Section').length, 2);
	assert.equal(elements(out, 'img').length, 0);
	assert.equal(elements(out, 'h3').length, 2, 'the two ways alone');
}

/** A feature that is off says so, and a product's page goes by the name of the product. */
async function productEntry() {
	const off = feature({ on: false, page: 'trainer', settings: [{ id: 'a', name: 'Delay' }] });
	const { html, t } = await rendered('en', 'FeatureEntry', { feature: off });
	assert.ok(texts(html, 'p').includes(t('features.system.off')));
	assert.equal(only(html, 'a').text, t('features.system.more', { page: t('products.trainer') }));
	assert.deepEqual(texts(html, 'li'), ['Delay']);
}

/** The table of a category: the word of each state, under the name of its system. */
async function matrix() {
	const states = [
		{ system: 'windows', has: true, word: 'Yes' },
		{ system: 'macos', has: false, word: 'Later' }
	];
	const { html, t, number } = await rendered('fr', 'FeatureMatrix', {
		id: 'write',
		name: 'Writing',
		systems: [ON_WINDOWS, ON_MACOS],
		features: [
			{
				id: 'star',
				name: 'Star',
				summary: 'S',
				find: 'star key',
				route: '/of/windows#star',
				states
			}
		]
	});
	assert.equal(only(html, 'details').attributes.open, '');
	assert.deepEqual([only(html, 'h2').text, only(html, 'h2').attributes.id], ['Writing', 'write']);
	assert.equal(only(html, 'small').text, number(1));
	assert.equal(only(html, 'section').attributes['aria-labelledby'], 'write');
	assert.equal(only(html, 'caption').text, 'Writing');
	const columns = [t('features.columns.feature'), t('features.columns.does'), 'Windows', 'macOS'];
	assert.deepEqual(texts(html, 'th'), [...columns, 'Star']);
	assert.equal(byAttribute(html, 'tr', 'id', 'star').attributes['data-find'], 'star key');
	assert.deepEqual(links(html), [['/fr/of/windows#star', 'Star']]);
	assert.deepEqual(
		elements(html, 'td').map((td) => [td.text, td.attributes['data-system'], classes(td)]),
		[
			['S', undefined, []],
			['Yes', 'Windows', ['has', 'state']],
			['Later', 'macOS', ['state']]
		]
	);
}

/** A card per system: how much it has, or that it is not out yet. */
async function systemLinks() {
	const { html, t } = await rendered('en', 'SystemLinks', {
		systems: [
			{ ...ON_WINDOWS, stage: null, published: true, count: 40, route: '/of/windows' },
			{ ...ON_MACOS, stage: 'Beta', published: false, count: 30, route: '/of/macos' }
		]
	});
	assert.deepEqual(
		elements(html, 'a').map((a) => a.attributes.href),
		['/of/windows', '/of/macos']
	);
	assert.deepEqual(texts(html, 'strong'), [
		'Windows',
		t('features.systems.stage', { name: 'macOS', stage: 'Beta' })
	]);
	assert.deepEqual(texts(html, 'small'), [
		t('features.systems.count', { count: 40 }),
		t('features.systems.coming')
	]);
}

/** The pictures of the phone: both looks, one of them hidden, each at its size. */
async function phonePictures() {
	const picture = { scene: 'star', width: 1080, height: 700 };
	const { html, t } = await rendered('fr', 'PhonePictures', { pictures: [picture], wide: true });
	assert.deepEqual(classes(only(html, 'ul')), ['pictures', 'wide']);
	const images = elements(html, 'img').map(({ attributes }) => attributes);
	assert.deepEqual(
		images.map(({ src, alt, width, height, loading, hidden }) => [
			src,
			alt,
			width,
			height,
			loading,
			hidden
		]),
		['light', 'dark'].map((look) => [
			`/img/phone/star-${look}.png`,
			t('phone.pictures.star.alt'),
			'1080',
			'700',
			'lazy',
			look === 'dark' ? '' : undefined
		])
	);
	assert.equal(only(html, 'figcaption').text, t('phone.pictures.star.caption'));
	const narrow = await rendered('en', 'PhonePictures', { pictures: [picture] });
	assert.deepEqual(classes(only(narrow.html, 'ul')), ['pictures']);
}

/** Every feature: the systems, one table per category and the facts. */
async function compared() {
	const systems = [{ ...ON_WINDOWS, stage: null, published: true, count: 1, route: '/of/windows' }];
	const part = (id) => ({ id, name: `Part ${id}`, features: [] });
	const { out, t } = await open(`${APP_ROUTE}/features`, {
		count: 77,
		systems,
		parts: [part('a'), part('b')],
		facts: [{ id: 'free', text: 'Free' }]
	});
	assert.deepEqual(given(out, 'PageTitle'), [
		{
			kicker: t('products.app'),
			title: t('features.heading'),
			lead: t('features.lead', { count: 77 })
		}
	]);
	assert.equal(given(out, 'AppPages').length, 1);
	assert.deepEqual(given(out, 'Section'), [
		section(t, 'features.systems'),
		section(t, 'features.facts', { tone: 'alt' })
	]);
	assert.deepEqual(given(out, 'EntryFinder'), [
		{
			words: 'features.find',
			columns: ['features.columns.feature', 'features.columns.does'],
			plain: true
		}
	]);
	assert.deepEqual(texts(out, 'h2'), ['Part a', 'Part b']);
	assert.deepEqual(links(out).at(0)[0], '/of/windows');
	assert.deepEqual(texts(byAttribute(out, 'ul', 'class', 'chips').inner, 'li'), ['Free']);
}

const SYSTEM = {
	system: { id: 'windows', name: 'Windows', stage: 'Beta', published: true },
	count: 2,
	notice: null,
	download: '/download/windows',
	pictures: { star: { scene: 'star', width: 10, height: 20 } },
	parts: [
		{ id: 'write', name: 'Writing', features: [feature({ picture: 'star' })] },
		{ id: 'look', name: 'Look', features: [feature({ id: 'theme', name: 'Theme' })] }
	],
	facts: [{ id: 'free', text: 'Free' }],
	versions: [{ version: '1.0', features: [{ id: 'star', name: 'Star key' }] }],
	lacks: [{ why: 'No screen.', features: [{ id: 'widget', name: 'Widget' }] }]
};

/** A system's page: what it has, what each version brought and what it lacks. */
async function system() {
	const { out, t, navigation } = await open(`${APP_ROUTE}/features/[system]`, SYSTEM, 'fr');
	const name = 'Windows';
	assert.deepEqual(given(out, 'PageTitle'), [
		{
			kicker: t('features.name'),
			title: t('features.system.heading', { system: name }),
			lead: t('features.system.lead', { count: 2 })
		}
	]);
	assert.equal(
		byAttribute(out, 'p', 'class', 'note').text,
		t('download.status', { status: 'Beta' })
	);
	assert.deepEqual(links(out), [
		['#write', 'Writing'],
		['#look', 'Look'],
		['/fr/download/windows', t('features.system.download', { system: name })],
		[`/fr${navigation.ROUTES.features}`, t('features.system.compare')],
		['#star', 'Star key']
	]);
	const ids = new Set(
		['h2', 'article', 'li'].flatMap((tag) => elements(out, tag).map((one) => one.attributes.id))
	);
	for (const [href] of links(out).filter(([href]) => href.startsWith('#')))
		assert.ok(ids.has(href.slice(1)), `${href} leads nowhere`);
	assert.deepEqual(texts(out, 'h3'), ['Star key', 'Theme']);
	assert.equal(elements(out, 'img').length, 2, 'one picture, in its two looks');
	assert.deepEqual(given(out, 'Section'), [
		section(t, 'features.facts', { tone: 'alt' }),
		section(t, 'features.system.news', { id: 'versions' }),
		{
			id: 'lacks',
			tone: 'alt',
			kicker: t('features.system.lacks.kicker'),
			title: t('features.system.lacks.title', { system: name })
		}
	]);
	assert.deepEqual(texts(out, 'dt'), [
		t('features.system.news.version', { version: '1.0' }),
		'No screen.'
	]);
	assert.equal(byAttribute(out, 'li', 'id', 'widget').text, 'Widget');
}

/** A system that is not out: its notice, nothing to download and no version. */
async function coming() {
	const data = {
		...SYSTEM,
		system: { ...SYSTEM.system, stage: null },
		notice: 'Not out yet.',
		download: null,
		versions: []
	};
	const { out, t, navigation } = await open(`${APP_ROUTE}/features/[system]`, data);
	assert.equal(given(out, 'PageTitle')[0].lead, 'Not out yet.');
	assert.equal(elements(out, 'p').filter((p) => classes(p).includes('note')).length, 0);
	assert.deepEqual(links(only(out, 'header').inner).slice(2), [
		[navigation.ROUTES.features, t('features.system.compare')]
	]);
	assert.deepEqual(
		given(out, 'Section').map(({ id }) => id),
		[undefined, 'lacks']
	);
}

await run('feature pages', async () => {
	await shortEntry();
	await fullEntry();
	await guidedEntry();
	await guide();
	await shortGuide();
	await productEntry();
	await matrix();
	await systemLinks();
	await phonePictures();
	await compared();
	await system();
	await coming();
});
