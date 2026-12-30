// tools/test/svelte-site/components/component-reading.test.mjs

/**
 * ==============================================================================
 * MODULE: Reading Component Tests
 * DESCRIPTION:
 * The pages made to be read: an article and its sources, a legal page, a list of
 * pages, a layout's measures and the small blocks every page is built from.
 * ==============================================================================
 */

import { run, snippet } from '../../../mutation/modules/svelte-site/index.mjs';
import {
	assert,
	byAttribute,
	classes,
	elements,
	hrefs,
	languagePage,
	only,
	texts
} from '../support/component-page.mjs';

const SITE = 'lib/components/site';

/** One component on a page of a language. */
async function on(language, name, props) {
	const page = await languagePage(language);
	const rendered = await page.site.render(`${SITE}/${name}.svelte`, props);
	return { ...page, out: rendered.html, head: rendered.head };
}

/** A date written in full in a zone. */
const written = (locale, timeZone, iso) =>
	new Intl.DateTimeFormat(locale, { dateStyle: 'long', timeZone }).format(new Date(iso));

const ARTICLE = {
	folder: 'articles',
	title: 'Title',
	aliases: ['One', 'Two'],
	summary: 'Summary',
	// A date that reached the page would be shown by nothing.
	published: '2026-03-01',
	reviewed: '2026-04-02',
	minutes: 7,
	contents: [{ id: 'first', text: 'First' }],
	html: '<p data-text>Body</p>',
	quotes: ['Quoted', 'Again'],
	terms: [{ href: '/learn/glossary/sfb', title: 'SFB' }],
	related: [{ href: '/learn/other', title: 'Other' }],
	sources: [
		{ url: 'https://a.test', title: 'A', publisher: 'Pub', accessed: '2026-01-05' },
		{ url: 'https://b.test', title: 'B', publisher: null, accessed: '2026-01-06' }
	]
};

/** An article: where it sits, its reading time, its contents and its text between the extras. */
async function article() {
	const { out, head, t } = await on('fr', 'Reading', {
		page: ARTICLE,
		before: snippet('<p data-before>Before</p>'),
		after: snippet('<p data-after>After</p>')
	});
	const font = only(head, 'link');
	assert.equal(font.attributes.rel, 'preload');
	assert.equal(font.attributes.as, 'font');
	const [crumb] = elements(out, 'a');
	assert.deepEqual([crumb.attributes.href, crumb.text], ['/fr/learn', t('learn.name')]);
	assert.equal(only(out, 'h1').text, 'Title');
	const lines = texts(out, 'p');
	assert.ok(lines.includes(t('learn.aliases', { names: 'One, Two' })));
	assert.ok(lines.includes('Summary'));
	assert.equal(byAttribute(out, 'p', 'class', 'meta').text, t('learn.reading', { count: 7 }));
	assert.equal(elements(out, 'time').length, 0);
	assert.doesNotMatch(out, /2026/, 'an article shows no date (maintainer, 2026-12-29)');
	assert.equal(only(out, 'nav').attributes['aria-labelledby'], 'contents');
	assert.equal(byAttribute(out, 'summary', 'id', 'contents').text, t('learn.contents'));
	assert.equal(only(out, 'details').attributes.open, '');
	assert.ok(hrefs(out).includes('#first'));
	const body = ['data-before', 'data-text', 'data-after'].map((mark) => out.indexOf(mark));
	assert.ok(body[0] > 0 && body[0] < body[1] && body[1] < body[2], `${body}`);
	footer(out, t);
}

/** The quotes with their way back, the words used, what to read next and the sources. */
function footer(out, t) {
	assert.deepEqual(texts(out, 'h2'), [
		t('learn.quotes.title'),
		t('learn.terms'),
		t('learn.related'),
		t('learn.sources')
	]);
	const quotes = elements(out, 'li').filter((li) => li.attributes.id);
	assert.deepEqual(
		quotes.map((li) => [li.attributes.id, only(li.inner, 'q').text]),
		[
			['original-1', 'Quoted'],
			['original-2', 'Again']
		]
	);
	assert.equal(only(quotes[1].inner, 'q').attributes.lang, 'en');
	assert.deepEqual(
		[only(quotes[1].inner, 'a').attributes.href, only(quotes[1].inner, 'a').text],
		['#quote-2', t('learn.quotes.back', { count: 2 })]
	);
	const links = elements(out, 'a').map((a) => [a.attributes.href, a.text]);
	assert.ok(links.some(([href, text]) => href === '/fr/learn/glossary/sfb' && text === 'SFB'));
	assert.ok(links.some(([href, text]) => href === '/fr/learn/other' && text === 'Other'));
	const sources = elements(out, 'ol').at(-1);
	assert.deepEqual(texts(sources.inner, 'li'), ['A, Pub', 'B']);
	assert.equal(elements(sources.inner, 'a')[0].attributes.rel, 'external');
}

/** A bare page keeps only what it has; each folder has its own way back. */
async function barePage() {
	const bare = {
		...ARTICLE,
		aliases: [],
		contents: [],
		quotes: [],
		terms: [],
		related: []
	};
	const { out, t } = await on('en', 'Reading', { page: bare });
	assert.equal(elements(out, 'nav').length, 0);
	assert.ok(!texts(out, 'p').includes(t('learn.aliases', { names: '' })));
	assert.equal(elements(out, 'p').filter((p) => classes(p).includes('aliases')).length, 0);
	assert.deepEqual(texts(out, 'h2'), [t('learn.sources')]);
	await crumbs(bare);
}

/** Where each kind of page comes from. */
async function crumbs(bare) {
	for (const [folder, href, label] of [
		['glossary', '/learn/glossary', 'learn.glossary'],
		['layouts', '/learn/layouts', 'learn.layouts.name']
	]) {
		const { out, t } = await on('en', 'Reading', { page: { ...bare, folder } });
		const [crumb] = elements(out, 'a');
		assert.deepEqual([crumb.attributes.href, crumb.text], [href, t(label)], folder);
	}
}

/** A legal page with the day of its change in Paris time, or none. */
async function legal() {
	const props = { title: 'Legal', html: '<p data-law>L</p>', updated: '2026-03-01T23:30:00Z' };
	const { out, t, locale } = await on('en', 'Legal', props);
	assert.equal(only(out, 'h1').text, 'Legal');
	assert.equal(only(out, 'time').attributes.datetime, props.updated);
	assert.equal(only(out, 'time').text, written(locale, 'Europe/Paris', props.updated));
	assert.ok(byAttribute(out, 'p', 'class', 'meta').text.startsWith(t('legal.updated')));
	byAttribute(out, 'p', 'data-law', '');
	const undated = await on('en', 'Legal', { ...props, updated: null });
	assert.equal(elements(undated.out, 'time').length, 0);
}

/** A title, its lead and the page it sits under. */
async function opening() {
	const props = { title: 'T', lead: 'L', parent: { route: '/learn', label: 'Up' } };
	const { out, head } = await on('fr', 'Opening', props);
	assert.equal(only(head, 'link').attributes.rel, 'preload');
	assert.deepEqual([only(out, 'a').attributes.href, only(out, 'a').text], ['/fr/learn', 'Up']);
	assert.equal(only(out, 'h1').text, 'T');
	assert.equal(byAttribute(out, 'p', 'class', 'lead').text, 'L');
	const top = await on('en', 'Opening', { title: 'T', lead: 'L' });
	assert.equal(elements(top.out, 'a').length, 0);
}

/** Pages to read, under the heading level of their page. */
async function stories() {
	const pages = [
		{ href: '/learn/a', title: 'A', summary: 'SA', published: '2026-05-06' },
		{ href: '/learn/b', title: 'B', summary: 'SB' }
	];
	const { out } = await on('fr', 'Stories', { pages });
	assert.deepEqual(texts(out, 'h3'), ['A', 'B']);
	assert.deepEqual(hrefs(out), ['/fr/learn/a', '/fr/learn/b']);
	assert.doesNotMatch(out, /<time|2026/, 'a list shows no date (maintainer, 2026-12-29)');
	assert.deepEqual(texts(out, 'p'), ['SA', 'SB']);
	const second = await on('en', 'Stories', { pages, level: 2 });
	assert.deepEqual(texts(second.out, 'h2'), ['A', 'B']);
}

/** The parts of a list to jump to, those after its subjects last. */
async function subjectLinks() {
	const props = {
		subjects: [{ id: 'metrics' }, { id: 'input' }],
		label: 'Parts',
		more: [{ id: 'glossary', name: 'Words' }]
	};
	const { out, t } = await on('fr', 'SubjectLinks', props);
	assert.equal(only(out, 'nav').attributes['aria-label'], 'Parts');
	assert.deepEqual(
		elements(out, 'a').map((a) => [a.attributes.href, a.text]),
		[
			['#category-metrics', t('learn.category.metrics')],
			['#category-input', t('learn.category.input')],
			['#glossary', 'Words']
		]
	);
	const alone = await on('en', 'SubjectLinks', { ...props, more: undefined });
	assert.equal(elements(alone.out, 'a').length, 2);
}

const TABLES = [
	{
		language: 'fr',
		layouts: ['Ours', 'Usual'],
		score: [
			{ value: 1234.5, digits: 1, best: true },
			{ value: 2, digits: 2, best: false }
		],
		measures: [
			{
				id: 'sfb',
				name: 'SFB',
				unit: '%',
				cells: [
					{ value: 1, digits: 2, best: false },
					{ value: 3, digits: 0, best: true }
				]
			}
		]
	}
];

/** The measures of each language, the better value in bold. */
async function layoutMeasures() {
	const { out, t, number } = await on('en', 'LayoutMeasures', { tables: TABLES });
	const french = new Intl.DisplayNames('en-GB', { type: 'language' }).of('fr');
	const caption = t('learn.layouts.measures.on', { language: french });
	assert.equal(byAttribute(out, 'h2', 'id', 'measures').text, t('learn.layouts.measures.title'));
	assert.ok(texts(out, 'p')[0].startsWith(t('learn.layouts.measures.lead')));
	const how = only(out, 'a');
	assert.deepEqual(
		[how.attributes.href, how.text],
		['/learn/how-ergopti-scores-a-layout', t('compare.layouts.how')]
	);
	assert.equal(only(out, 'section').attributes['aria-label'], caption);
	assert.equal(only(out, 'caption').text, caption);
	assert.deepEqual(texts(only(out, 'thead').inner, 'th'), [
		t('learn.layouts.measures.name'),
		'Ours',
		'Usual'
	]);
	const rows = elements(only(out, 'tbody').inner, 'tr');
	assert.deepEqual(
		rows.map((row) => only(row.inner, 'th').text),
		[t('compare.layouts.score'), 'SFB (%)']
	);
	const digits = (value, minimumFractionDigits) => number(value, { minimumFractionDigits });
	assert.deepEqual(texts(rows[0].inner, 'td'), [digits(1234.5, 1), digits(2, 2)]);
	assert.deepEqual(texts(rows[1].inner, 'td'), [digits(1, 2), digits(3, 0)]);
	assert.deepEqual(texts(out, 'strong'), [digits(1234.5, 1), digits(3, 0)]);
}

await run('reading components', async () => {
	await article();
	await barePage();
	await legal();
	await opening();
	await stories();
	await subjectLinks();
	await layoutMeasures();
});
