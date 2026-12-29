// tools/test/svelte-site/components/component-page-learn.test.mjs

/**
 * ==============================================================================
 * MODULE: Learning Page Tests
 * DESCRIPTION:
 * The reading part: its front page, glossary, blog, layouts and one layout's
 * page.
 * ==============================================================================
 */

import { run, svelteStub } from '../../../mutation/modules/svelte-site/index.mjs';
import {
	assert,
	byAttribute,
	elements,
	given,
	only,
	renderPage,
	stubsOf,
	texts
} from '../support/component-page.mjs';

const STUBS = ['Board', 'LayoutMeasures', 'Opening', 'Section', 'Stories'];

/** A page with the head every one of them carries. */
async function open(path, data, language = 'en', stubs = {}) {
	const page = await renderPage(path, {
		language,
		data: { head: '<meta data-page content="x">', ...data },
		stubbed: STUBS,
		options: { stubs: { ...stubsOf(STUBS), ...stubs } }
	});
	assert.equal(elements(page.head, 'meta')[0].attributes['data-page'], '');
	return page;
}

const above = (t, navigation, title, lead) => ({
	title: t(title),
	lead: t(lead),
	parent: { route: navigation.ROUTES.learn, label: t('learn.name') }
});

/** The front page: the articles, the latest posts, the layouts and the glossary. */
async function learn() {
	const data = { articles: ['a'], posts: ['p'], layouts: 5, terms: 80 };
	const { out, t, navigation } = await open('learn', data, 'fr');
	assert.deepEqual(given(out, 'Opening'), [{ title: t('learn.heading'), lead: t('learn.lead') }]);
	assert.deepEqual(given(out, 'Section'), [
		{
			tone: 'alt',
			kicker: t('learn.start.kicker'),
			title: t('learn.articles'),
			lead: t('learn.start.lead')
		},
		{ kicker: t('learn.blog'), title: t('learn.posts'), lead: t('learn.blog_lead') },
		{
			kicker: t('learn.layouts.name'),
			title: t('learn.layouts.heading'),
			lead: t('learn.layouts.lead')
		},
		{
			tone: 'alt',
			kicker: t('learn.glossary'),
			title: t('learn.glossary_title'),
			lead: t('learn.glossary_lead')
		}
	]);
	assert.deepEqual(given(out, 'Stories'), [{ pages: ['a'] }, { pages: ['p'] }]);
	const { ROUTES } = navigation;
	assert.deepEqual(
		elements(out, 'a').map((a) => [a.attributes.href, a.text]),
		[
			[`/fr${ROUTES.blog}`, t('learn.all_posts')],
			[`/fr${ROUTES.layouts}`, t('learn.layouts.all', { count: 5 })],
			[`/fr${ROUTES.glossary}`, t('learn.all_terms', { count: 80 })]
		]
	);
}

/** The glossary: its categories to jump to, then each term with its anchor. */
async function glossary() {
	const term = (slug) => ({ href: `/learn/glossary/${slug}`, title: slug, summary: `S ${slug}` });
	const data = {
		groups: [
			{ id: 'metrics', terms: [term('sfb'), term('sfs')] },
			{ id: 'input', terms: [term('layer')] }
		]
	};
	const { out, t, navigation } = await open('learn/glossary', data);
	assert.deepEqual(given(out, 'Opening'), [
		above(t, navigation, 'learn.glossary', 'learn.glossary_lead')
	]);
	assert.equal(only(out, 'nav').attributes['aria-label'], t('learn.glossary'));
	const jumps = elements(only(out, 'nav').inner, 'a');
	assert.deepEqual(
		jumps.map((a) => [a.attributes.href, a.text]),
		['metrics', 'input'].map((id) => [`#category-${id}`, t(`learn.category.${id}`)])
	);
	const sections = elements(out, 'section');
	assert.deepEqual(
		sections.map((s) => [s.attributes.id, only(s.inner, 'h2').text]),
		['metrics', 'input'].map((id) => [`category-${id}`, t(`learn.category.${id}`)])
	);
	assert.deepEqual(
		elements(out, 'div').map((div) => div.attributes.id),
		['sfb', 'sfs', 'layer']
	);
	assert.equal(byAttribute(out, 'a', 'href', '/learn/glossary/sfs').text, 'sfs');
	assert.deepEqual(texts(out, 'dd'), ['S sfb', 'S sfs', 'S layer']);
}

/** The blog: every post under the page's title. */
async function blog() {
	const { out, t, navigation } = await open('learn/blog', { posts: ['p'] });
	assert.deepEqual(given(out, 'Opening'), [above(t, navigation, 'learn.blog', 'learn.blog_lead')]);
	assert.deepEqual(given(out, 'Stories'), [{ pages: ['p'], level: 2 }]);
}

/** The layouts by language, the comparison after the last group. */
async function layouts() {
	const three = { groups: ['french', 'english'].map((id, i) => ({ id, layouts: [`l${i}`] })) };
	const { out, t, navigation } = await open('learn/layouts', three, 'fr');
	assert.deepEqual(given(out, 'Opening'), [
		above(t, navigation, 'learn.layouts.name', 'learn.layouts.lead')
	]);
	const group = (id, tone) => ({
		...(tone && { tone }),
		title: t(`learn.layouts.groups.${id}.title`),
		lead: t(`learn.layouts.groups.${id}.lead`)
	});
	assert.deepEqual(given(out, 'Section'), [group('french'), group('english', 'alt')]);
	assert.deepEqual(given(out, 'Stories'), [{ pages: ['l0'] }, { pages: ['l1'] }]);
	assert.deepEqual(
		elements(out, 'a').map((link) => [link.attributes.href, link.text]),
		[
			['/fr/compare', t('learn.layouts.compare')],
			[`/fr${navigation.ROUTES.phone}`, t('phone.link')]
		]
	);
	const [first, second] = elements(out, 'site-stub').filter(
		(stub) => stub.attributes['data-stub'] === 'Section'
	);
	assert.equal(elements(first.inner, 'a').length, 0);
	assert.equal(elements(second.inner, 'a').length, 2);
}

/** The bands keep alternating however many languages the layouts come in. */
async function alternation() {
	const words = {
		'lib/i18n/page.js':
			'export const pageTranslator = () => ({ t: (key) => key, link: (route) => ({ href: route }) });'
	};
	const groups = ['a', 'b', 'c'].map((id) => ({ id, layouts: [] }));
	const { out } = await open('learn/layouts', { groups }, 'en', words);
	assert.deepEqual(
		given(out, 'Section').map((section) => section.tone),
		[undefined, 'alt', undefined]
	);
}

/** A reading page that shows what a page puts before and after its text. */
const READING = svelteStub(
	'<script>let { page, before, after } = $props();</script>' +
		'<site-stub data-stub="Reading" data-props={JSON.stringify({ page })}>' +
		'<div data-before>{@render before?.()}</div><div data-after>{@render after?.()}</div></site-stub>'
);

/** A layout's page: its drawing before the text and our measures after it. */
async function layout() {
	const board = { svg: '<svg/>', name: 'Name', geometry: 'iso', rows: 4 };
	const data = { page: { title: 'x' }, board, tables: [{ language: 'fr' }] };
	const stubs = { 'lib/components/site/Reading.svelte': READING };
	const { out, t } = await open('learn/layouts/[slug]', data, 'en', stubs);
	assert.deepEqual(given(out, 'Reading'), [{ page: { title: 'x' } }]);
	const [before, after] = elements(out, 'div');
	assert.deepEqual(given(before.inner, 'Board'), [
		{
			svg: '<svg/>',
			label: t('learn.layouts.board.label', { layout: 'Name', rows: 4 }),
			caption: t('learn.layouts.board.iso', { layout: 'Name' })
		}
	]);
	assert.deepEqual(given(after.inner, 'LayoutMeasures'), [{ tables: data.tables }]);
	const pressed = { source: '/boards/iso/name' };
	const filed = { ...data, board: { ...board, pressed } };
	const keys = await open('learn/layouts/[slug]', filed, 'en', stubs);
	const [drawn] = given(keys.out, 'Board');
	assert.deepEqual(drawn.pressed, pressed);
	// Its keys change the letters: its words no longer say that each is pressed alone.
	assert.equal(drawn.caption, t('learn.layouts.board.pressed', { layout: 'Name' }));
	const bare = await open(
		'learn/layouts/[slug]',
		{ ...data, board: null, tables: [] },
		'en',
		stubs
	);
	assert.equal(given(bare.out, 'Board').length, 0);
	assert.equal(given(bare.out, 'LayoutMeasures').length, 0);
}

await run('learning pages', async () => {
	await learn();
	await glossary();
	await blog();
	await layouts();
	await alternation();
	await layout();
});
