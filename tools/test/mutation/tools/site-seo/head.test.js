// tools/test/mutation/tools/site-seo/head.test.js

/**
 * ==============================================================================
 * MODULE: Page Head Builder Mutation Suite
 * DESCRIPTION:
 * Pins the whole ordered tag list of a page, each optional tag on both sides,
 * the refusals, the share image slug and the HTML rendering.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { headTagList, headTags, shareImagePath } from '../../../../site-seo/lib/head.js';
import { config, rawConfig } from './lib/fixtures.js';

/** A meta tag. */
const meta = (key, name, content) => ({ tag: 'meta', attrs: { [key]: name, content } });
/** A named meta tag. */
const named = (name, content) => meta('name', name, content);
/** An Open Graph meta tag. */
const og = (name, content) => meta('property', name, content);

const PAGE = { path: '/a', title: 'T', description: 'D' };
const llms = {
	tag: 'link',
	attrs: {
		rel: 'alternate',
		type: 'text/plain',
		title: 'Acme for LLMs',
		href: 'https://seo.test/llms.txt'
	}
};
const alternate = (hreflang, href) => ({
	tag: 'link',
	attrs: { rel: 'alternate', hreflang, href }
});

test('a minimal page has exactly these tags in this order', () => {
	assert.deepEqual(headTagList(rawConfig(), PAGE), [
		{ tag: 'title', text: 'T' },
		named('description', 'D'),
		{ tag: 'link', attrs: { rel: 'canonical', href: 'https://seo.test/a' } },
		named('robots', 'index, follow, max-image-preview:large'),
		og('og:type', 'website'),
		og('og:site_name', 'Acme'),
		og('og:title', 'T'),
		og('og:description', 'D'),
		og('og:url', 'https://seo.test/a'),
		og('og:locale', 'en_GB'),
		og('og:image', 'https://seo.test/og/a.png'),
		og('og:image:alt', 'T'),
		og('og:image:width', '1200'),
		og('og:image:height', '630'),
		og('og:image:type', 'image/png'),
		named('twitter:card', 'summary_large_image'),
		llms
	]);
});

test('a translated page lists alternates, x-default and the other locales', () => {
	const tags = headTagList(rawConfig(), {
		...PAGE,
		path: '/fr/a',
		translations: ['en', 'fr'],
		noindex: true,
		type: 'article',
		image: '/i.jpg',
		imageAlt: 'alt',
		imageSize: { width: 2, height: 3, type: 'image/jpeg' },
		modified: '2026-01-02',
		jsonld: [{ '@type': 'X', name: '<' }]
	});
	assert.deepEqual(tags.slice(2), [
		{ tag: 'link', attrs: { rel: 'canonical', href: 'https://seo.test/fr/a' } },
		named('robots', 'noindex, follow'),
		alternate('en', 'https://seo.test/a'),
		alternate('fr-FR', 'https://seo.test/fr/a'),
		alternate('x-default', 'https://seo.test/a'),
		og('og:type', 'article'),
		og('og:site_name', 'Acme'),
		og('og:title', 'T'),
		og('og:description', 'D'),
		og('og:url', 'https://seo.test/fr/a'),
		og('og:locale', 'fr_FR'),
		og('og:image', 'https://seo.test/i.jpg'),
		og('og:image:alt', 'alt'),
		og('og:image:width', '2'),
		og('og:image:height', '3'),
		og('og:image:type', 'image/jpeg'),
		og('og:locale:alternate', 'en_GB'),
		og('article:modified_time', '2026-01-02'),
		named('twitter:card', 'summary_large_image'),
		llms,
		{
			tag: 'script',
			attrs: { type: 'application/ld+json' },
			text: '{"@context":"https://schema.org","@graph":[{"@type":"X","name":"\\u003c"}]}'
		}
	]);
});

test('x-default follows the configured locale and needs it translated', () => {
	const fr = config((c) => (c.x_default_locale = 'fr'));
	const both = headTagList(fr, { ...PAGE, translations: ['en', 'fr'] });
	assert.equal(
		both.find((tag) => tag.attrs?.hreflang === 'x-default').attrs.href,
		'https://seo.test/fr/a'
	);
	const three = config((c) => {
		c.locales.push({ code: 'de', hreflang: 'de', og_locale: 'de_DE', prefix: '/de' });
		c.x_default_locale = 'de';
	});
	const tags = headTagList(three, { ...PAGE, translations: ['en', 'fr'] });
	assert.equal(
		tags.some((tag) => tag.attrs?.hreflang === 'x-default'),
		false
	);
	assert.equal(tags.filter((tag) => tag.attrs?.hreflang).length, 2);
});

test('an image of one’s own states its size only when all three are known', () => {
	const sizes = [
		undefined,
		{ height: 3, type: 'x' },
		{ width: 2, type: 'x' },
		{ width: 2, height: 3 },
		{ width: 0, height: 3, type: 'x' }
	];
	for (const imageSize of sizes) {
		const tags = headTagList(rawConfig(), { ...PAGE, image: 'https://cdn.test/i.png', imageSize });
		assert.equal(
			tags.some((tag) => tag.attrs?.property?.startsWith('og:image:width')),
			false
		);
		assert.equal(
			tags.some((tag) => tag.attrs?.property === 'og:image:type'),
			false
		);
		assert.equal(
			tags.find((tag) => tag.attrs?.property === 'og:image').attrs.content,
			'https://cdn.test/i.png'
		);
	}
});

test('an empty jsonld list and a single unknown translation add nothing', () => {
	const tags = headTagList(rawConfig(), { ...PAGE, jsonld: [], translations: ['en'] });
	assert.equal(
		tags.some((tag) => tag.tag === 'script'),
		false
	);
	assert.equal(
		tags.some((tag) => tag.attrs?.hreflang),
		false
	);
	assert.equal(
		tags.some((tag) => tag.attrs?.property?.startsWith('og:locale:alternate')),
		false
	);
});

test('twitter site and verification tokens appear when set', () => {
	const made = config((c) => {
		c.twitter_site = '@acme';
		c.verification = { google: 'g1', bing: 'b1', yandex: 'y1' };
	});
	const tags = headTagList(made, PAGE);
	const at = tags.findIndex((tag) => tag.attrs?.name === 'twitter:card');
	assert.deepEqual(tags.slice(at + 1, -1), [
		named('twitter:site', '@acme'),
		named('google-site-verification', 'g1'),
		named('msvalidate.01', 'b1'),
		named('yandex-verification', 'y1')
	]);
});

test('what a page lacks is refused', () => {
	const refuses = (page, message) =>
		assert.throws(() => headTagList(rawConfig(), page), {
			message: `site-seo head: ${message}`
		});
	for (const key of ['path', 'title', 'description'])
		for (const value of [undefined, 5, '', '  '])
			refuses({ ...PAGE, [key]: value }, `page ${key} is required`);
	refuses({ ...PAGE, path: 'a/' }, '"a/" must start with /');
	refuses({ ...PAGE, translations: ['fr'] }, 'translations of /a must include en');
	refuses({ ...PAGE, translations: ['en', 'xx'] }, 'unknown locale xx');
});

test('the share image slug', () => {
	const made = rawConfig();
	const cases = [
		['/', '/og/home.png'],
		['/a', '/og/a.png'],
		['//A/b.c//', '/og/a-b-c.png'],
		['/x__--y/', '/og/x-y.png']
	];
	for (const [page, image] of cases) assert.equal(shareImagePath(made, page), image);
});

test('headTags renders one escaped line per tag', () => {
	const html = headTags(
		config((c) => (c.site_name = 'A<')),
		{
			path: '/a',
			title: 'T & <U>',
			description: 'a "b"',
			jsonld: [{ '@type': 'X', name: '&' }]
		}
	);
	const lines = html.split('\n');
	assert.equal(lines[0], '<title>T &amp; &lt;U&gt;</title>');
	assert.equal(lines[1], '<meta name="description" content="a &quot;b&quot;" />');
	assert.equal(lines[2], '<link rel="canonical" href="https://seo.test/a" />');
	assert.equal(
		lines.at(-1),
		'<script type="application/ld+json">{"@context":"https://schema.org","@graph":[{"@type":"X","name":"&"}]}</script>'
	);
	assert.equal(lines.length, 18);
});

test('the default page names the other locale as its alternate', () => {
	const tags = headTagList(rawConfig(), { ...PAGE, translations: ['en', 'fr'] });
	assert.deepEqual(
		tags
			.filter((tag) => tag.attrs?.property === 'og:locale:alternate')
			.map((tag) => tag.attrs.content),
		['fr_FR']
	);
});
