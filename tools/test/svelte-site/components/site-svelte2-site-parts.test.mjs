// tools/test/svelte-site/components/site-svelte2-site-parts.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Shared Parts Mutation Tests
 * DESCRIPTION:
 * Renders the app's page tabs, the sourced comparison, the layered keyboard
 * and the ranking, and mounts the frame of a shared static page.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import {
	componentStub,
	elements,
	openSite,
	run
} from '../../../mutation/modules/svelte-site/index.mjs';

/** The props each stub of a given name was given, in order. */
const stubbed = (html, name) =>
	elements(html, 'site-stub')
		.filter((element) => element.attributes['data-stub'] === name)
		.map((element) => JSON.parse(element.attributes['data-props']));

/** The tabs: each page, and the route that marks it. */
const TABS = [
	['app', 'products.app'],
	['expansion', 'expansion.name'],
	['ai', 'ai.name'],
	['settings', 'settings.name'],
	['help', 'help.name']
];

async function appPages() {
	const shared = openSite();
	const { ROUTES } = await shared.import('lib/navigation.js');
	const { translator } = await shared.import('lib/i18n/index.js');
	const cases = [...TABS.map(([id], index) => [ROUTES[id], index]), ['/learn', -1]];
	for (const [route, current] of cases) {
		const site = openSite({
			page: { params: { lang: 'fr' }, route: { id: `/(site)/[[lang=language]]${route}` } }
		});
		const { html } = await site.render('lib/components/site/AppPages.svelte');
		const { t } = translator('fr');
		assert.equal(elements(html, 'nav')[0].attributes['aria-label'], t('app.subnav.label'));
		const links = elements(html, 'a');
		assert.deepEqual(
			links.map((a) => [a.text, a.attributes.href, a.attributes['aria-current']]),
			TABS.map(([id, key], index) => [
				t(key),
				`/fr${ROUTES[id]}`,
				index === current ? 'page' : undefined
			]),
			route
		);
	}
}

async function compareCatalogue() {
	const site = openSite({
		stubs: Object.fromEntries(
			['Catalogue', 'CompareNav', 'FeatureTable', 'PageTitle', 'Section'].map((name) => [
				`#lib/components/site/${name}.svelte`,
				componentStub(name)
			])
		)
	});
	const { translator } = await site.import('lib/i18n/index.js');
	const { t } = translator('en');
	const features = ['one'];
	const entries = [{ name: 'x' }];
	for (const id of ['apps', 'trainers']) {
		const { html } = await site.render('lib/components/site/CompareCatalogue.svelte', {
			id,
			features,
			entries
		});
		assert.deepEqual(stubbed(html, 'PageTitle'), [
			{
				kicker: t('compare.subnav.label'),
				title: t(`compare.${id}.heading`),
				lead: t(`compare.${id}.lead`)
			}
		]);
		assert.equal(stubbed(html, 'CompareNav').length, 1);
		assert.deepEqual(stubbed(html, 'Section'), [
			{
				tone: 'alt',
				kicker: t('compare.table.kicker'),
				title: t('compare.table.title'),
				lead: t('compare.table.lead')
			},
			{
				kicker: t('compare.honest.kicker'),
				title: t('compare.honest.title'),
				lead: t('compare.honest.lead')
			}
		]);
		assert.deepEqual(stubbed(html, 'FeatureTable'), [
			{ label: t(`compare.subnav.${id}`), features, entries }
		]);
		assert.deepEqual(stubbed(html, 'Catalogue'), [{ entries }]);
	}
}

/** A layer of the fake board. */
const layer = (id) => ({ id, name: `Name ${id}`, caption: `Caption ${id}` });

async function layeredBoard() {
	const site = openSite({
		stubs: { '#lib/components/site/Drawing.svelte': componentStub('drawing') }
	});
	const { translator } = await site.import('lib/i18n/index.js');
	const { t } = translator('en');
	const board = {
		shown: [
			{ width: 'wide', id: 'all', name: 'All', caption: 'Every layer', svg: '<svg>a</svg>' },
			{ width: 'narrow', id: 'base', name: 'Base', caption: 'The key', svg: '<svg>b</svg>' }
		],
		groups: [
			{ id: 'dead', layers: [layer('a'), layer('b')] },
			{ id: 'keys', layers: [layer('c')] },
			{ id: 'rolls', layers: [] }
		]
	};
	const props = { board, label: 'The board', version: 'v9', route: '/ergopti' };
	const render = (more) =>
		site.render('lib/components/site/LayeredBoard.svelte', { ...props, ...more });
	const { html, head } = await render();

	// The instrumented component writes blanks inside the empty script.
	assert.match(head, /^<script type="module" src="\/js\/board\.js">\s*<\/script>$/);
	const [figure] = elements(html, 'figure');
	assert.equal(figure.attributes.class, 'board layered');
	assert.equal(figure.attributes['data-source'], '/ergopti/layers');
	assert.equal(figure.attributes['data-label'], 'The board');
	assert.equal(figure.attributes['data-failed'], t('board.failed'));
	assert.deepEqual(stubbed(html, 'drawing'), [
		{ svg: '<svg>a</svg>', width: 'on-wide', label: 'The board. All', 'data-layer': 'all' },
		{ svg: '<svg>b</svg>', width: 'on-narrow', label: 'The board. Base', 'data-layer': 'base' },
		{ label: 'The board', width: 'chosen', hidden: true }
	]);
	assert.equal(elements(html, 'label')[0].text.startsWith(t('board.layer')), true);
	// Only a group of several layers is headed.
	const groups = elements(html, 'optgroup');
	assert.deepEqual(
		groups.map((group) => group.attributes.label),
		[t('board.groups.dead')]
	);
	assert.deepEqual(
		elements(groups[0].inner, 'option').map((o) => o.attributes.value),
		['a', 'b']
	);
	assert.deepEqual(
		elements(html, 'option').map((o) => [o.attributes.value, o.attributes['data-caption'], o.text]),
		['a', 'b', 'c'].map((id) => [id, `Caption ${id}`, `Name ${id}`])
	);
	const [caption] = elements(html, 'figcaption');
	assert.ok(caption.text.startsWith('v9'));
	assert.deepEqual(
		elements(caption.inner, 'p').map((p) => [p.attributes.class, p.text]),
		[
			['on-wide', 'Every layer'],
			['on-narrow', 'The key'],
			['chosen', '']
		]
	);
	const [staged] = elements((await render({ stage: true })).html, 'figure');
	assert.equal(staged.attributes.class, 'board layered stage');
}

async function ranking() {
	const site = openSite();
	const rows = [
		{ id: 'a', name: 'First', score: 1234.6, share: 100, ours: true },
		{ id: 'b', name: 'Second', score: 7.4, share: 40, ours: false }
	];
	const { html } = await site.render('lib/components/site/Ranking.svelte', {
		title: 'French',
		note: 'A corpus',
		rows
	});
	assert.equal(elements(html, 'strong')[0].text, 'French');
	assert.equal(elements(html, 'small')[0].text, 'A corpus');
	const items = elements(html, 'li');
	assert.deepEqual(
		items.map((li) => li.attributes.class ?? ''),
		['ours', '']
	);
	assert.deepEqual(
		items.map((li) => elements(li.inner, 'span').map((s) => s.attributes.style ?? s.text)),
		[
			['First', '', '--share: 100%', '1,235'],
			['Second', '', '--share: 40%', '7']
		]
	);
}

/** The frame: what it is given, and what the iframe then carries. */
const FRAMES = [
	[{}, { class: '', style: null }],
	[
		{ class: 'wide', height: 320 },
		{ class: 'wide', style: 'height: 320px;' }
	],
	[{ height: 0 }, { class: '', style: 'height: 0px;' }]
];

async function siteFrame() {
	const site = openSite();
	const COMPONENT = 'lib/components/SiteFrame.svelte';
	// The server writes no address: the frame must load once, on the client.
	const { html } = await site.render(COMPONENT, { src: '/a.html', title: 'A page' });
	const [served] = elements(html, 'iframe');
	assert.deepEqual(served.attributes, { title: 'A page' });
	for (const [props, expected] of FRAMES) {
		const view = await site.mount(
			COMPONENT,
			{ src: '/a.html', title: 'A page', ...props },
			{ routes: { '/a.html': { contentType: 'text/html', body: '<p>a</p>' } } }
		);
		const frame = view.page.locator('iframe');
		assert.equal(await frame.getAttribute('src'), '/a.html');
		assert.equal(await frame.getAttribute('title'), 'A page');
		assert.equal((await frame.getAttribute('class')) ?? '', expected.class);
		assert.equal(await frame.getAttribute('style'), expected.style);
		await view.close();
	}
}

await run('site shared parts', async () => {
	await appPages();
	await compareCatalogue();
	await layeredBoard();
	await ranking();
	await siteFrame();
});
