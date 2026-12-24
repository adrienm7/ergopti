// tools/test/svelte-site/components/site-svelte1-chrome.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Header, Entry Finder and Story List Mutation Tests
 * DESCRIPTION:
 * Renders the three components with a translator that writes each key it is
 * asked for, so every word, link and date they compute is read exactly.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import {
	componentStub,
	elements,
	openSite,
	run
} from '../../../mutation/modules/svelte-site/index.mjs';
import siteNames from '../support/site-names.cjs';

const { APP_ROUTE } = siteNames;

const PAGE_WORDS = '#lib/i18n/page.js';

/**
 * The stand-in of the page's translator. Every export is a plain function.
 * @returns {object} The exports of lib/i18n/page.js.
 */
const words = () => ({
	pageTranslator: () => ({
		locale: 'en-GB',
		t: (key) => `t:${key}`,
		list: (key) => [`${key}#1`, `${key}#2`],
		link: (route) => ({ href: `to:${route}` })
	}),
	otherLanguages: () => [
		{ language: 'fr', href: '/fr/here' },
		{ language: 'de', href: '/de/here' }
	]
});

/**
 * The attributes of the first element of a tag.
 * @param {string} html The markup.
 * @param {string} tag The tag name.
 * @returns {Record<string, string>} Its attributes.
 */
const first = (html, tag) => elements(html, tag)[0].attributes;

/** The field of the entry finder: its words, its script and its given source. */
async function entryFinder() {
	const site = openSite({ stubs: { [PAGE_WORDS]: words() } });
	const component = 'lib/components/site/EntryFinder.svelte';
	const { html, head } = await site.render(component, { lang: 'fr', source: '/entries.json' });

	assert.deepEqual(
		elements(head, 'script').map((script) => script.attributes),
		[{ type: 'module', src: '/js/find.js' }]
	);
	assert.deepEqual(first(html, 'search'), {
		class: 'wrap finder',
		'data-none': 't:expansion.find.none',
		'data-one': 't:expansion.find.one',
		'data-other': 't:expansion.find.other',
		'data-first': 't:expansion.find.first',
		'data-failed': 't:expansion.find.failed',
		'data-source': '/entries.json'
	});
	assert.equal(elements(html, 'label')[0].text, 't:expansion.find.label');
	assert.deepEqual(
		elements(html, 'button').map((button) => button.text),
		['expansion.find.tries#1', 'expansion.find.tries#2']
	);
	assert.equal(elements(html, 'caption')[0].text, 't:expansion.find.results');
	assert.deepEqual(
		elements(html, 'th').map((cell) => cell.text),
		['t:expansion.family.typed', 't:expansion.family.written']
	);
	assert.equal(first(html, 'tbody').lang, 'fr');

	const bare = await site.render(component, {});
	assert.equal('data-source' in first(bare.html, 'search'), false);
	assert.equal('lang' in first(bare.html, 'tbody'), false);
}

/** The menu's entries, in the header's order, with their address. */
const MENU = [
	['layout', '/ergopti'],
	['app', `/${APP_ROUTE}`],
	['lab', '/lab'],
	['learn', '/learn'],
	['compare', '/compare'],
	['search', '/search']
];

/** A route file, and the menu entry it lights: on the page itself or below it. */
const CURRENT = [
	['/(site)/[[lang=language]]', null],
	['/(site)/[[lang=language]]/ergopti', 'layout'],
	[`/(site)/[[lang=language]]/${APP_ROUTE}/help`, 'app'],
	['/lab', 'lab'],
	['/lab/optimiser', 'lab'],
	['/(site)/[[lang=language]]/learn/blog', 'learn'],
	['/(site)/[[lang=language]]/compare/apps', 'compare'],
	['/(site)/[[lang=language]]/search', 'search'],
	['/(site)/[[lang=language]]/laboratory', null]
];

/** The header: brand, other languages, buttons and menu. */
async function siteHeader() {
	const component = 'lib/components/site/SiteHeader.svelte';
	const open = (id) =>
		openSite({
			page: { route: { id } },
			stubs: {
				[PAGE_WORDS]: words(),
				'lib/components/site/CommunityIcons.svelte': componentStub('icons'),
				'lib/components/site/CommunityLinks.svelte': componentStub('links')
			}
		});

	for (const [id, current] of CURRENT) {
		const { html } = await open(id).render(component);
		const menu = elements(html, 'nav')[0].inner;
		assert.deepEqual(
			elements(menu, 'a').map(({ attributes, text }) => [
				attributes.href,
				attributes['aria-current'],
				text
			]),
			[
				...MENU.map(([name, route]) => [
					`to:${route}`,
					name === current ? 'page' : undefined,
					`t:nav.${name}`
				]),
				['to:/download', undefined, 't:nav.download']
			],
			id
		);
	}

	const { html } = await open('/').render(component);
	const [brand, ...others] = elements(html, 'a');
	assert.deepEqual(brand.attributes, {
		class: 'brand',
		href: 'to:/',
		'aria-label': 't:site.home'
	});
	assert.equal(brand.text, 't:site.name');
	assert.equal(first(brand.inner, 'img').src, '/img/logo/logo_simple.svg');
	assert.deepEqual(
		others
			.filter((link) => link.attributes.class === 'language')
			.map(({ attributes, text }) => [attributes.href, attributes.hreflang, attributes.lang, text]),
		[
			['/fr/here', 'fr', 'fr', 't:languages.fr'],
			['/de/here', 'de', 'de', 't:languages.de']
		]
	);
	const [settings, menuButton] = elements(html, 'button');
	assert.equal(settings.attributes['aria-label'], 't:reading.title');
	assert.equal(settings.attributes.title, 't:reading.title');
	assert.equal(menuButton.attributes.popovertarget, 'site-menu');
	assert.equal(menuButton.text, 't:site.menu');
	assert.equal(first(html, 'nav')['aria-label'], 't:nav.label');
}

/** The list of stories: heading level, link, date in UTC and in full. */
async function stories() {
	const site = openSite({ stubs: { [PAGE_WORDS]: words() } });
	const component = 'lib/components/site/Stories.svelte';
	const pages = [
		// Late in the day: a date read in another time zone would be the next one.
		{ href: '/a', title: 'A', summary: 'sa', published: '2026-03-04T23:30:00Z' },
		{ href: '/b', title: 'B', summary: 'sb' }
	];
	// The formatter must read the day in UTC whatever the zone of the machine.
	process.env.TZ = 'Pacific/Kiritimati';
	const { html } = await site.render(component, { pages });

	assert.deepEqual(
		elements(html, 'h3').map((heading) => heading.text),
		['A', 'B']
	);
	assert.deepEqual(
		elements(html, 'a').map((link) => link.attributes.href),
		['to:/a', 'to:/b']
	);
	assert.deepEqual(
		elements(html, 'time').map(({ attributes, text }) => [attributes.datetime, text]),
		[['2026-03-04T23:30:00Z', '4 March 2026']]
	);
	assert.deepEqual(
		elements(html, 'p').map((paragraph) => paragraph.text),
		['sa', 'sb']
	);

	const second = await site.render(component, { pages, level: 2 });
	assert.equal(elements(second.html, 'h2').length, 2);
	assert.equal(elements(second.html, 'h3').length, 0);
}

await run('site header, entry finder and story list', async () => {
	await entryFinder();
	await siteHeader();
	await stories();
});
