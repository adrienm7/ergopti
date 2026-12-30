// tools/test/svelte-site/components/component-page-frames.test.mjs

/**
 * ==============================================================================
 * MODULE: Page Frame Tests
 * DESCRIPTION:
 * The layouts around the pages, the Lab's bar, the unknown address and the
 * contributors' documentation.
 * ==============================================================================
 */

import { run, snippet } from '../../../mutation/modules/svelte-site/index.mjs';
import {
	assert,
	byAttribute,
	classes,
	elements,
	given,
	languagePage,
	MARKED_PATHS,
	only,
	stubsOf,
	texts
} from '../support/component-page.mjs';

const ROUTE = '/(site)/[[lang=language]]';
const LAB = 'routes/(site)/[[lang=language]]/lab/+layout.svelte';
const CHILD = snippet('<p data-child>Here</p>');

/** One layout or page of the frame, rendered on a route. */
async function on(file, props, { language = 'en', route = ROUTE, options } = {}) {
	const page = await languagePage(language, route, options);
	const { html, head } = await page.site.render(file, props);
	return { ...page, out: html, head };
}

/** The Lab's bar: its tools, the current one marked and named on the menu button. */
async function labBar(route, shown) {
	const stubs = stubsOf(['ThemeChoice']);
	const page = await on(LAB, { children: CHILD }, { route, language: 'fr', options: { stubs } });
	const { out, head, t, navigation } = page;
	assert.equal(elements(head, 'script')[0].attributes.src, '/js/lab.js');
	const bar = only(out, 'header');
	assert.deepEqual(JSON.parse(bar.attributes['data-hrefs']), {
		lab: '/fr/lab',
		labCompare: '/fr/lab/comparer',
		labOptimize: '/fr/lab/optimiser'
	});
	const button = only(out, 'button');
	assert.equal(button.text, t(`lab.tools.${shown}`));
	assert.equal(
		button.attributes['aria-label'],
		t('lab.open_menu', { tool: t(`lab.tools.${shown}`) })
	);
	assert.equal(button.attributes.popovertarget, 'lab-menu');
	assert.equal(button.attributes.type, 'button');
	const nav = byAttribute(out, 'nav', 'id', 'lab-menu');
	assert.equal(nav.attributes['aria-label'], t('lab.menu'));
	assert.deepEqual(
		elements(out, 'a').map((a) => [a.attributes.href, a.attributes['aria-current'], a.text]),
		navigation.LAB_TOOLS.map(({ name }) => [
			`/fr${navigation.ROUTES[name]}`,
			name === shown ? 'page' : undefined,
			t(`lab.tools.${name}`)
		])
	);
	assert.equal(only(out, 'img').attributes.src, '/img/logo/studio.svg');
	assert.ok(texts(out, 'p').some((text) => text.includes(t('products.lab'))));
	assert.equal(given(out, 'ThemeChoice').length, 1);
	byAttribute(out, 'p', 'data-child', '');
}

/** Each tool of the Lab, the analyzer's own tab counting as the tool it is part of. */
async function lab() {
	await labBar(`${ROUTE}/lab`, 'lab');
	await labBar(`${ROUTE}/lab/comparer`, 'labCompare');
	await labBar(`${ROUTE}/lab/optimiser`, 'labCompare');
	await labBar(`${ROUTE}/lab/essayer`, 'labTry');
}

const FRAME = 'routes/(site)/+layout.svelte';
const FRAME_STUBS = ['SiteHeader', 'ReadingSettings', 'SearchDialog', 'SiteFooter'];
const frame = (data, page = {}) =>
	on(
		FRAME,
		{ children: CHILD, data },
		{ options: { stubs: stubsOf(FRAME_STUBS), page: { route: { id: ROUTE }, data: page } } }
	);

/** The frame of a page: the skip link first, the header, the page, the footer. */
async function siteFrame() {
	const data = { early: '<meta data-early content="x">', original: null, counter: null };
	const { out, head, t } = await frame(data);
	assert.equal(elements(head, 'meta')[0].attributes['data-early'], '');
	const [font] = elements(head, 'link');
	assert.equal(font.attributes.rel, 'preload');
	assert.equal(font.attributes.as, 'font');
	assert.equal(font.attributes.crossorigin, 'anonymous');
	assert.equal(elements(head, 'script')[0].attributes.src, '/js/site.js');
	const [skip] = elements(out, 'a');
	assert.deepEqual([skip.attributes.href, skip.text], ['#content', t('site.skip')]);
	assert.equal(elements(out, 'p').filter((p) => classes(p).includes('copy')).length, 0);
	assert.equal(given(out, 'SiteHeader').length, 1);
	assert.equal(given(out, 'ReadingSettings').length, 1);
	assert.equal(given(out, 'SearchDialog').length, 1);
	assert.deepEqual(given(out, 'SiteFooter'), [{ counted: false }]);
	const main = byAttribute(out, 'main', 'id', 'content');
	assert.equal(main.attributes.tabindex, '-1');
	assert.equal(main.attributes['data-pagefind-body'], '');
	byAttribute(out, 'p', 'data-child', '');
}

/** A copy of the site points to the real one, and a counted site says so. */
async function copiedFrame() {
	const data = { early: '', original: 'https://real.test', counter: { endpoint: 'e' } };
	const { out, t } = await frame(data);
	const copy = byAttribute(out, 'p', 'data-pagefind-ignore', 'all');
	assert.ok(copy.text.startsWith(t('site.copy.text')));
	const link = only(copy.inner, 'a');
	assert.deepEqual([link.attributes.href, link.text], ['https://real.test', t('site.copy.link')]);
	assert.deepEqual(given(out, 'SiteFooter'), [{ counted: true }]);
}

/** A tool fills the screen: no footer, and its own main. */
async function workspaceFrame() {
	const data = { early: '', original: null, counter: null };
	const { out } = await frame(data, { workspace: true });
	const main = byAttribute(out, 'main', 'id', 'content');
	assert.equal(main.attributes.class, 'workspace');
	assert.equal(main.attributes.tabindex, '-1');
	assert.equal(main.attributes['data-pagefind-body'], undefined);
	assert.equal(given(out, 'SiteFooter').length, 0);
	byAttribute(out, 'p', 'data-child', '');
}

/** The visit is counted on every page but a former address, and only where a counter is set. */
async function counting() {
	const root = async (data, id, params = {}) =>
		(
			await on(
				'routes/+layout.svelte',
				{ children: CHILD, data },
				{ options: { page: { route: { id }, params } } }
			)
		).head;
	const counter = { endpoint: 'https://c.test/e', origin: 'https://o.test' };
	const counted = only(await root({ counter }, ROUTE), 'script');
	assert.equal(counted.attributes.src, '/js/statistics.js');
	assert.equal(counted.attributes.type, 'module');
	assert.equal(counted.attributes['data-endpoint'], counter.endpoint);
	assert.equal(counted.attributes['data-origin'], counter.origin);
	assert.equal(elements(await root({ counter }, '/editeur'), 'script').length, 0);
	const { site } = await on('routes/+layout.svelte', { children: CHILD, data: { counter: null } });
	const { FORMER_BLOG_ROUTE } = await site.import('lib/js/siteNavigation.js');
	for (const params of [{}, { lang: 'fr', slug: 'how-we-measure-sfb' }])
		assert.equal(elements(await root({ counter }, FORMER_BLOG_ROUTE, params), 'script').length, 0);
	assert.equal(elements(await root({ counter: null }, ROUTE), 'script').length, 0);
	assert.equal(elements(await root({ counter }, null), 'script').length, 1);
}

/** The unknown address speaks every language, each in its own part. */
async function unknownAddress() {
	const { out, head, site } = await on('routes/(site)/404/+page.svelte', {});
	const { translator } = await site.import('lib/i18n/index.js');
	const [en, fr] = [translator('en'), translator('fr')];
	assert.equal(only(head, 'title').text, `${en.t('notfound.title')} · ${fr.t('notfound.title')}`);
	assert.equal(only(head, 'meta').attributes.content, 'noindex');
	assert.equal(only(out, 'kbd').text, '404');
	const sections = elements(out, 'section');
	assert.deepEqual(
		sections.map((section) => section.attributes.lang),
		['en', 'fr']
	);
	assert.deepEqual(texts(out, 'h1'), [en.t('notfound.heading')]);
	assert.deepEqual(texts(out, 'h2'), [fr.t('notfound.heading')]);
	for (const [section, words, prefix] of [
		[sections[0], en, ''],
		[sections[1], fr, '/fr']
	]) {
		assert.ok(texts(section.inner, 'p').includes(words.t('notfound.lead')));
		assert.deepEqual(
			elements(section.inner, 'a').map((a) => [a.attributes.href, a.text]),
			[
				[prefix || '/', words.t('notfound.home')],
				[`${prefix}/learn`, words.t('notfound.learn')]
			]
		);
	}
}

const DOCS = {
	head: '<meta data-docs content="x">',
	groups: ['recipes', 'apps', 'packages'].map((id) => ({
		id,
		entries: [{ title: `T ${id}`, route: `/developers/${id}`, text: `About ${id}` }]
	}))
};

/** The documentation: a search form sent to the search page, then each group. */
async function documentation() {
	const stubs = { ...stubsOf(['PageTitle', 'Section']), ...MARKED_PATHS };
	const page = await on('routes/(site)/docs/+page.svelte', { data: DOCS }, { options: { stubs } });
	const { out, head, t, navigation } = page;
	assert.equal(elements(head, 'meta')[0].attributes['data-docs'], '');
	assert.deepEqual(given(out, 'PageTitle'), [
		{ kicker: t('nav.docs'), title: t('docs.heading'), lead: t('docs.lead') }
	]);
	docsSearch(out, t, navigation);
	assert.deepEqual(given(out, 'Section'), [
		{
			tone: 'alt',
			kicker: t('docs.recipes.kicker'),
			title: t('docs.recipes.title'),
			lead: t('docs.recipes.lead')
		},
		{ tone: '', kicker: t('docs.apps.kicker'), title: t('docs.apps.title') },
		{
			tone: 'alt',
			kicker: t('docs.packages.kicker'),
			title: t('docs.packages.title'),
			lead: t('docs.packages.lead')
		}
	]);
	assert.deepEqual(texts(out, 'h3'), ['T recipes', 'T apps', 'T packages']);
	assert.equal(elements(out, 'a').at(-1).attributes.href, '/at[/developers/packages]');
	assert.ok(texts(out, 'p').includes('About apps'));
}

/** The form's fields, which work with no script. */
function docsSearch(out, t, navigation) {
	const form = only(out, 'form');
	assert.equal(form.attributes.method, 'get');
	assert.equal(form.attributes.action, `/at[${navigation.ROUTES.search}]`);
	assert.equal(only(out, 'search').attributes['data-pagefind-ignore'], 'all');
	assert.equal(byAttribute(out, 'label', 'for', 'docs-query').text, t('docs.search.label'));
	const query = byAttribute(out, 'input', 'id', 'docs-query');
	assert.deepEqual([query.attributes.name, query.attributes.type], ['q', 'search']);
	const scope = byAttribute(out, 'input', 'name', 'in');
	assert.deepEqual([scope.attributes.type, scope.attributes.value], ['hidden', 'docs']);
	const submit = only(out, 'button');
	assert.deepEqual([submit.attributes.type, submit.text], ['submit', t('docs.search.submit')]);
	const start = elements(out, 'a')[0];
	assert.equal(start.attributes.href, `${navigation.REPOSITORY}/blob/dev/CONTRIBUTING.md`);
	assert.equal(start.text, t('docs.start'));
}

/** One documentation file: its way back, its sections with their anchors and its source. */
async function documentationPage() {
	const data = {
		head: '<meta data-file content="x">',
		title: 'Title',
		intro: '<p data-intro>Intro</p>',
		source: 'https://s.test/f.md',
		sections: [{ id: 'one', heading: 'One', html: '<p data-one>Body</p>' }]
	};
	const { out, head, t } = await on('routes/(site)/docs/[page]/+page.svelte', { data });
	assert.equal(elements(head, 'meta')[0].attributes['data-file'], '');
	assert.equal(only(out, 'article').attributes['data-pagefind-filter'], 'section:docs');
	const [back, source] = elements(out, 'a');
	assert.deepEqual([back.attributes.href, back.text], ['/docs', t('nav.docs')]);
	assert.deepEqual(
		[source.attributes.href, source.text],
		['https://s.test/f.md', t('docs.source')]
	);
	assert.equal(only(out, 'h1').text, 'Title');
	assert.equal(byAttribute(out, 'h2', 'id', 'one').text, 'One');
	assert.equal(byAttribute(out, 'p', 'data-intro', '').text, 'Intro');
	assert.equal(byAttribute(out, 'p', 'data-one', '').text, 'Body');
}

await run('page frames', async () => {
	await lab();
	await siteFrame();
	await copiedFrame();
	await workspaceFrame();
	await counting();
	await unknownAddress();
	await documentation();
	await documentationPage();
});
