// tools/test/svelte-site/components/site-svelte4-components.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Shared Page Parts Mutation Tests
 * DESCRIPTION:
 * Renders the comparisons' menu, the keyboard drawing, the opening of a reading
 * page and the sideways scroller.
 *
 * FEATURES & RATIONALE:
 * 1. The words come from the site's own translator, so a wrong key shows.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { elements, openSite, run, snippet } from '../../../mutation/modules/svelte-site/index.mjs';

const LANG = '/(site)/[[lang=language]]';
/** Each comparison in menu order: its name and its page. */
const COMPARISONS = [
	['layouts', '/compare'],
	['analyzers', '/compare/analyzers'],
	['optimizers', '/compare/optimizers'],
	['editors', '/compare/editors'],
	['apps', '/compare/apps'],
	['expanders', '/compare/text-expanders'],
	['remappers', '/compare/remappers'],
	['trainers', '/compare/trainers']
];
const KEYS = COMPARISONS.map(([key]) => key);
const PATHS = COMPARISONS.map(([, path]) => path);

/** The menu of the comparisons: each page marks itself and only itself. */
async function menu() {
	const pages = [
		{ at: '/compare', current: 0 },
		{ at: '/compare/apps', current: 4 },
		{ at: '/compare/trainers', current: 7 },
		{ at: '/learn', current: -1 }
	];
	for (const language of ['en', 'fr'])
		for (const { at, current } of pages) {
			const site = openSite({ page: { params: { lang: language }, route: { id: LANG + at } } });
			const { translator } = await site.import('lib/i18n/index.js');
			const { t } = translator(language);
			const { html } = await site.render('lib/components/site/CompareNav.svelte');
			assert.equal(elements(html, 'nav')[0].attributes['aria-label'], t('compare.subnav.label'));
			assert.equal(elements(html, 'li').length, 8);
			assert.deepEqual(
				elements(html, 'a').map((a) => [a.attributes.href, a.text, a.attributes['aria-current']]),
				PATHS.map((path, index) => [
					(language === 'fr' ? '/fr' : '') + path,
					t(`compare.subnav.${KEYS[index]}`),
					index === current ? 'page' : undefined
				]),
				`${language} at ${at}`
			);
		}
}

/** A drawing: empty and without a width by default, then with what it is given. */
async function drawing(site) {
	const component = 'lib/components/site/Drawing.svelte';
	const bare = elements((await site.render(component, { label: 'A keyboard' })).html, 'div')[0];
	assert.deepEqual(bare.attributes, {
		class: 'keyviz-root',
		role: 'img',
		'aria-label': 'A keyboard'
	});
	assert.equal(bare.inner, '');
	const given = { label: 'L', svg: '<svg></svg>', width: 'wide', 'data-extra': 'x' };
	const drawn = elements((await site.render(component, given)).html, 'div')[0];
	assert.deepEqual(drawn.attributes, {
		class: 'keyviz-root wide',
		role: 'img',
		'aria-label': 'L',
		'data-extra': 'x'
	});
	assert.equal(drawn.inner, '<svg></svg>');
}

/** The opening of a page, with and without the page above it. */
async function opening(site) {
	const component = 'lib/components/site/Opening.svelte';
	const alone = await site.render(component, { title: 'Title', lead: 'Lead' });
	assert.equal(elements(alone.html, 'a').length, 0);
	assert.equal(elements(alone.html, 'h1')[0].text, 'Title');
	assert.deepEqual(
		elements(alone.html, 'p').map((p) => p.text),
		['Lead']
	);
	const preload = elements(alone.head, 'link')[0].attributes;
	assert.match(preload.href, /^\/@site\/.*instrument-serif-latin-400-normal\.woff2$/);
	const under = await site.render(component, {
		title: 'Title',
		lead: 'Lead',
		parent: { route: '/learn', label: 'Learn' }
	});
	assert.deepEqual(
		elements(under.html, 'a').map((a) => [a.attributes.href, a.text]),
		[['/learn', 'Learn']]
	);
}

/** The scroller names its box, takes the focus and keeps what it holds. */
async function scroller(site) {
	const { html } = await site.render('lib/components/site/Scroller.svelte', {
		label: 'Wide table',
		children: snippet('<b>held</b>')
	});
	const [box] = elements(html, 'section');
	assert.equal(box.attributes['aria-label'], 'Wide table');
	assert.equal(box.attributes.tabindex, '0');
	assert.equal(elements(box.inner, 'b')[0].text, 'held');
}

await run('site shared page parts', async () => {
	await menu();
	const site = openSite();
	for (const part of [drawing, opening, scroller]) await part(site);
});
