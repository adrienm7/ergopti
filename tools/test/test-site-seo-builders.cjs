// tools/test/test-site-seo-builders.cjs

/**
 * ==============================================================================
 * MODULE: Site SEO Builders
 * DESCRIPTION:
 * Executes the framework-agnostic SEO builders of {tools}/site-seo: the config
 * validator refuses what would publish a wrong canonical or an ineffective
 * policy; JSON-LD builders and the shared validator accept built nodes and
 * refuse incomplete ones; the head builder emits a self canonical, reciprocal
 * hreflang and a share image; robots.txt names every crawler with the
 * disallow rules repeated in its group; the feeds, the meta CSP hashes, the
 * IndexNow difference and the HTML reader behave on their edge cases.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const products = require('../lib/product/products.cjs');
const repoPaths = require('../lib/repo-paths.cjs');

const lib = (name) => import(repoPaths.abs('tools', 'site-seo', 'lib', name));

async function main() {
	const { CONFIG_PATH, loadConfig, validateConfig, localeOf, localisedPath } =
		await lib('config.js');
	const jsonld = await lib('jsonld.js');
	const { headTagList, headTags, shareImagePath } = await lib('head.js');
	const { buildRobots, parseSitemap } = await lib('sitemap.js');
	const { buildRss, buildAtom, feedEntries } = await lib('feed.js');
	const { buildCsp, injectCsp, hashSource } = await lib('csp.js');
	const { changedUrls, indexNowPayload, submitIndexNow } = await lib('indexnow.js');
	const { parseHtml, findAll, textContent, decodeEntities } = await lib('html.js');
	const { wrapText, shareCardSvg } = await lib('share-image.js');

	const config = loadConfig();
	const raw = JSON.parse(JSON.stringify(config));

	// Config: the canonical file is valid, and each class of error is refused.
	const refuse = (mutate, pattern) => {
		const copy = JSON.parse(JSON.stringify(raw));
		mutate(copy);
		assert.throws(() => validateConfig(copy), pattern);
	};
	refuse((c) => (c.origin = 'https://ergopti.fr/'), /origin/);
	refuse((c) => (c.origin = 'http://ergopti.fr'), /origin/);
	refuse((c) => (c.locales[1].prefix = 'fr'), /prefix/);
	refuse((c) => (c.default_locale = 'de'), /default_locale/);
	refuse((c) => c.crawlers.push({ agent: 'gptbot', purpose: 'again' }), /duplicate crawler/);
	refuse((c) => (c.csp['frame-ancestors'] = ["'none'"]), /no effect in a meta policy/);
	refuse((c) => c.csp['script-src'].push("'unsafe-eval'"), /unsafe-eval/);
	refuse((c) => (c.indexnow.key = 'short'), /indexnow.key/);
	refuse((c) => (c.gate.title_min = 99), /minimums/);
	refuse((c) => (c.summary = 'About {app.display}'), /unfilled/);
	refuse((c) => (c.gate.excluded_public = ['{ergoptia}']), /excluded_public/);
	assert.ok(Object.isFrozen(config.locales[0]), 'the validated config is frozen');

	// The product names and the app's public folder come from the manifests.
	const manifests = {
		products: { products: { app: { current: { display: 'Name', route: 'name' } } } },
		paths: { public: [{ url: 'served', from: 'zz_app' }] }
	};
	const template = JSON.parse(fs.readFileSync(CONFIG_PATH, 'utf8'));
	template.gate.excluded_public = ['{zz_app}'];
	const filled = validateConfig(template, manifests);
	assert.match(filled.summary, / with Name, /);
	assert.ok(filled.llms.sections.some((section) => section.prefixes.includes('/name')));
	assert.ok(filled.gate.excluded_paths.includes('/served/'));
	assert.throws(
		() => validateConfig({ ...template, tagline: '{app.nothing}' }, manifests),
		/app\.nothing/
	);
	assert.throws(
		() => validateConfig(template, { ...manifests, paths: { public: [] } }),
		/publishes no/
	);

	// Locale mapping.
	assert.deepEqual(localeOf(config, '/fr/layout').neutral, '/layout');
	assert.equal(localeOf(config, '/fr').neutral, '/');
	assert.equal(
		localeOf(config, '/french').locale.code,
		'en',
		'a path that only starts with "fr" stays English'
	);
	assert.equal(localisedPath(config.locales[1], '/'), '/fr');
	assert.equal(localisedPath(config.locales[0], '/layout'), '/layout');

	// JSON-LD: built nodes validate; incomplete ones are refused by builder and validator.
	const nodes = [
		jsonld.organization(config),
		jsonld.person(config),
		jsonld.website(config),
		jsonld.webPage(config, {
			path: '/layout',
			name: 'Layout',
			description: 'The layout.',
			inLanguage: 'en'
		}),
		jsonld.softwareApplication(config, {
			name: products.name('app', 'display'),
			description: 'App',
			path: '/app',
			category: 'UtilitiesApplication',
			operatingSystem: 'Windows, macOS, Linux'
		}),
		jsonld.softwareSourceCode(config, {
			name: 'ergopti',
			description: 'Source',
			programmingLanguage: ['Lua']
		}),
		jsonld.breadcrumbList(config, [
			{ name: 'Home', path: '/' },
			{ name: 'Layout', path: '/layout' }
		]),
		jsonld.faqPage([{ question: 'Is it free?', answer: 'Yes.' }]),
		jsonld.howTo(config, {
			name: 'Install',
			description: 'Install it',
			path: '/layout/install',
			steps: [{ name: 'Download', text: 'Download it', anchor: 'download' }]
		}),
		jsonld.dataset(config, {
			name: 'Benchmarks',
			description:
				'Same-finger bigrams, rolls and effort of twenty layouts on French and English corpora.',
			path: '/layout/benchmarks',
			dateModified: '2026-12-01'
		}),
		jsonld.definedTermSet(config, {
			name: 'Glossary',
			path: '/glossary',
			terms: [{ id: 'sfb', name: 'SFB', description: 'Same-finger bigram.' }]
		})
	];
	nodes.push(
		jsonld.article(config, {
			type: 'TechArticle',
			path: '/learn/what-is-an-sfb',
			headline: 'What is a same-finger bigram?',
			description: 'An SFB is two letters typed in a row by the same finger.',
			inLanguage: 'en',
			dateModified: '2026-12-21',
			sources: ['https://example.org/study']
		})
	);
	assert.deepEqual(jsonld.validateJsonLd(jsonld.graph(nodes)), []);
	assert.deepEqual(nodes.at(-1).citation, ['https://example.org/study']);
	assert.throws(
		() =>
			jsonld.article(config, {
				path: '/a',
				headline: 'x'.repeat(111),
				description: 'd',
				inLanguage: 'en',
				dateModified: '2026-01-01'
			}),
		/110 characters/
	);
	assert.ok(
		jsonld
			.validateJsonLd({ '@context': 'https://schema.org', '@type': 'BlogPosting', headline: 'H' })
			.some((p) => /missing author/.test(p))
	);
	const aliased = jsonld.definedTermSet(config, {
		name: 'G',
		path: '/glossary',
		terms: [{ id: 'sfb', name: 'SFB', description: 'd', aliases: ['same-finger bigram'] }]
	});
	assert.deepEqual(aliased.hasDefinedTerm[0].alternateName, ['same-finger bigram']);
	assert.equal(nodes[9].distribution, undefined);
	assert.equal(nodes[10].hasDefinedTerm[0].url, 'https://ergopti.fr/glossary#sfb');
	assert.throws(() => jsonld.faqPage([{ question: 'Q', answer: '' }]), /FAQ answer is required/);
	assert.throws(
		() =>
			jsonld.dataset(config, {
				name: 'D',
				description: 'too short',
				path: '/d',
				dateModified: '2026-01-01'
			}),
		/50 characters/
	);
	assert.throws(() => jsonld.breadcrumbList(config, []), /required/);
	const problems = jsonld.validateJsonLd({
		'@context': 'https://example.org',
		'@graph': [
			{ '@type': 'SoftwareApplication', name: 'X' },
			{ name: 'untyped' },
			{
				'@type': 'BreadcrumbList',
				itemListElement: [
					{ '@type': 'ListItem', position: 2, name: 'A' },
					{ '@type': 'ListItem', position: 2, name: 'B' }
				]
			},
			{ '@type': 'FAQPage', mainEntity: [{ '@type': 'Question', name: 'Q' }] }
		]
	});
	for (const expected of [
		/@context/,
		/missing applicationCategory/,
		/no @type/,
		/position 1 is out of order/,
		/item 1 has no URL/,
		/missing acceptedAnswer/
	])
		assert.ok(
			problems.some((problem) => expected.test(problem)),
			`validator reports ${expected}: ${problems.join(' | ')}`
		);
	assert.deepEqual(jsonld.faqQuestions(jsonld.faqPage([{ question: 'A?', answer: 'B' }])), ['A?']);
	assert.equal(jsonld.serializeJsonLd({ a: '</script><b>' }), '{"a":"\\u003c/script>\\u003cb>"}');

	// Head: self canonical per language, reciprocal hreflang with x-default, share image.
	const tags = headTagList(config, {
		path: '/fr/layout',
		title: 'Disposition Ergopti',
		description: 'La disposition.',
		translations: ['en', 'fr'],
		jsonld: [nodes[0]]
	});
	const attr = (predicate) => tags.filter(predicate).map((tag) => tag.attrs);
	assert.equal(attr((t) => t.attrs?.rel === 'canonical')[0].href, 'https://ergopti.fr/fr/layout');
	assert.deepEqual(
		attr((t) => t.attrs?.hreflang).map((a) => `${a.hreflang}=${a.href}`),
		[
			'en=https://ergopti.fr/layout',
			'fr=https://ergopti.fr/fr/layout',
			'x-default=https://ergopti.fr/layout'
		]
	);
	const og = Object.fromEntries(attr((t) => t.attrs?.property).map((a) => [a.property, a.content]));
	assert.equal(og['og:url'], 'https://ergopti.fr/fr/layout');
	assert.equal(og['og:image'], 'https://ergopti.fr/og/fr-layout.png');
	assert.equal(og['og:locale'], 'fr_FR');
	assert.equal(og['og:locale:alternate'], 'en_GB');
	assert.equal(shareImagePath(config, '/'), '/og/home.png');
	// A page's own image says its size, its type and its words, as a drawn card does.
	const own = Object.fromEntries(
		headTagList(config, {
			path: '/',
			title: 'T',
			description: 'D',
			image: '/img/own.jpg',
			imageAlt: 'Its words',
			imageSize: { width: 1200, height: 630, type: 'image/jpeg' }
		}).map(({ attrs }) => [attrs?.property, attrs?.content])
	);
	assert.deepEqual(
		['', ':width', ':height', ':type', ':alt'].map((part) => own[`og:image${part}`]),
		['https://ergopti.fr/img/own.jpg', '1200', '630', 'image/jpeg', 'Its words']
	);
	assert.throws(
		() => headTagList(config, { path: '/a', title: 'T', description: 'D', translations: ['fr'] }),
		/must include en/
	);
	assert.throws(
		() => headTagList(config, { path: '/a', title: '', description: 'D' }),
		/title is required/
	);
	const html = headTags(config, {
		path: '/',
		title: 'A "quoted" <title>',
		description: 'D & more',
		jsonld: [nodes[0]]
	});
	assert.match(html, /<title>A &quot;quoted&quot; &lt;title&gt;<\/title>/);
	assert.match(html, /content="D &amp; more"/);
	assert.ok(!html.includes('hreflang'), 'a page with one language has no hreflang set');
	assert.match(html, /<script type="application\/ld\+json">\{"@context":"https:\/\/schema.org"/);

	// robots.txt: every crawler has its own group with the full rule set.
	const robots = buildRobots(validateConfig({ ...raw, robots_disallow: ['/private/'] }));
	for (const crawler of config.crawlers)
		assert.match(
			robots,
			new RegExp(`User-agent: ${crawler.agent}\\nAllow: /\\nDisallow: /private/`)
		);
	assert.match(robots, /^Sitemap: https:\/\/ergopti\.fr\/sitemap\.xml$/m);
	assert.match(robots, /^Sitemap: https:\/\/ergopti\.fr\/sitemap-images\.xml$/m);
	for (const token of [
		'GPTBot',
		'OAI-SearchBot',
		'ClaudeBot',
		'Claude-SearchBot',
		'PerplexityBot',
		'Google-Extended',
		'Applebot-Extended',
		'CCBot'
	])
		assert.ok(
			config.crawlers.some((crawler) => crawler.agent === token),
			`${token} is named`
		);

	// Feeds: drafts and prereleases left out, newest first, invalid dates refused.
	const releases = [
		{
			tag_name: 'v1.0.0',
			name: 'One',
			html_url: 'https://github.com/a/b/releases/v1.0.0',
			published_at: '2026-01-01T10:00:00Z',
			body: 'First <b>'
		},
		{
			tag_name: 'v1.1.0',
			name: '',
			html_url: 'https://github.com/a/b/releases/v1.1.0',
			published_at: '2026-02-01T10:00:00Z',
			body: 'Second'
		},
		{
			tag_name: 'v1.2.0-dev',
			html_url: 'https://github.com/a/b/releases/dev',
			published_at: '2026-03-01T10:00:00Z',
			prerelease: true
		},
		{
			tag_name: 'v9',
			html_url: 'https://github.com/a/b/releases/v9',
			published_at: 'soon',
			draft: true
		}
	];
	assert.deepEqual(
		feedEntries(releases).map((entry) => entry.tag),
		['v1.1.0', 'v1.0.0']
	);
	assert.deepEqual(
		feedEntries(releases, { includePrereleases: true }).map((entry) => entry.tag),
		['v1.2.0-dev', 'v1.1.0', 'v1.0.0']
	);
	const rss = buildRss(config, releases);
	assert.match(rss, /<title>v1\.1\.0<\/title>/, 'an unnamed release takes its tag as title');
	assert.match(rss, /First &lt;b&gt;/);
	assert.match(rss, /<atom:link href="https:\/\/ergopti\.fr\/changelog\.xml" rel="self"/);
	assert.match(buildAtom(config, releases), /<updated>2026-02-01T10:00:00\.000Z<\/updated>/);
	assert.throws(
		() => feedEntries([{ tag_name: 'v1', html_url: 'https://x', published_at: 'never' }]),
		/published_at/
	);
	assert.throws(() => buildAtom(config, []), /at least one release/);

	// CSP: hashes are the browser's, meta-only directives refused, handlers refused.
	const script = 'window.a = 1;';
	const expectedHash = `'sha256-${crypto.createHash('sha256').update(script).digest('base64')}'`;
	assert.equal(hashSource(script), expectedHash);
	const page = `<!doctype html><html><head><meta charset="utf-8"><script>${script}</script><script type="application/ld+json">{}</script><script src="/a.js"></script></head><body></body></html>`;
	const withCsp = injectCsp(config, page);
	assert.match(
		withCsp,
		/^<!doctype html><html><head><meta charset="utf-8"><meta http-equiv="Content-Security-Policy" content="default-src 'self'; script-src [^"]*'sha256-/
	);
	assert.equal(
		(withCsp.match(/'sha256-/g) || []).length,
		1,
		'only the executable inline script is hashed'
	);
	assert.ok(
		withCsp.includes(expectedHash.replace(/'/g, '&#39;')) || withCsp.includes(expectedHash),
		'its hash is in the policy'
	);
	assert.match(buildCsp(config), /upgrade-insecure-requests(;|$)/);
	assert.throws(() => injectCsp(config, withCsp), /already has/);
	assert.throws(
		() =>
			injectCsp(config, '<html><head></head><body><button onclick="x()">x</button></body></html>'),
		/inline event handler/
	);

	// IndexNow: only new or changed URLs; refused answers throw.
	const sitemap = (entries) =>
		`<urlset>${entries.map(([loc, lastmod]) => `<url><loc>${loc}</loc>${lastmod ? `<lastmod>${lastmod}</lastmod>` : ''}</url>`).join('')}</urlset>`;
	const before = sitemap([
		['https://ergopti.fr/', '2026-01-01'],
		['https://ergopti.fr/a', null],
		['https://ergopti.fr/gone', null]
	]);
	const after = sitemap([
		['https://ergopti.fr/', '2026-02-01'],
		['https://ergopti.fr/a', null],
		['https://ergopti.fr/new', null]
	]);
	assert.deepEqual(changedUrls(before, after), ['https://ergopti.fr/', 'https://ergopti.fr/new']);
	assert.deepEqual(changedUrls(null, after).length, 3);
	assert.deepEqual(
		parseSitemap(sitemap([['https://ergopti.fr/a&amp;b', null]]))
			.keys()
			.next().value,
		'https://ergopti.fr/a&b'
	);
	assert.equal(
		indexNowPayload(config, ['https://ergopti.fr/']).keyLocation,
		`https://ergopti.fr/${config.indexnow.key}.txt`
	);
	assert.throws(() => indexNowPayload(config, ['https://example.com/']), /not on ergopti\.fr/);
	let sent = null;
	const status = await submitIndexNow(config, ['https://ergopti.fr/'], {
		fetchImpl: async (url, init) => {
			sent = { url, body: JSON.parse(init.body) };
			return { status: 202 };
		}
	});
	assert.equal(status, 202);
	assert.deepEqual(sent.body.urlList, ['https://ergopti.fr/']);
	await assert.rejects(
		submitIndexNow(config, ['https://ergopti.fr/'], { fetchImpl: async () => ({ status: 403 }) }),
		/answered 403/
	);
	assert.equal(
		await submitIndexNow(config, [], { fetchImpl: async () => assert.fail('nothing to send') }),
		200
	);

	// HTML reader: raw text, entities, recovery from unclosed and stray tags.
	const tree = parseHtml(
		'<html lang="en"><head><title>A &amp; B</title><script type="application/ld+json">{"x":"<p>"}</script></head><body><main><h1 id=t>Hi<br>there</h1><p>One<p>Two</main></span><img src="a.png" alt></body></html>'
	);
	assert.equal(textContent(findAll(tree, (n) => n.tag === 'title')[0]), 'A & B');
	assert.equal(findAll(tree, (n) => n.tag === 'script')[0].children[0].text, '{"x":"<p>"}');
	assert.equal(findAll(tree, (n) => n.tag === 'h1')[0].attrs.id, 't');
	assert.equal(findAll(tree, (n) => n.tag === 'img')[0].attrs.alt, '');
	assert.equal(decodeEntities('&#x41;&#66;&rsquo;&unknown;'), 'AB\u2019&unknown;');
	assert.equal(
		textContent(parseHtml('<div>a<script>b</script><span hidden>c</span>d</div>'), {
			visibleOnly: true
		}),
		'a d'
	);

	// Share cards: wrapping keeps the limit and marks a cut.
	assert.deepEqual(wrapText('one two three four', 9, 2), ['one two', 'three…']);
	assert.deepEqual(wrapText('short', 10, 2), ['short']);
	assert.match(
		shareCardSvg(config, { title: 'A <b>', description: 'D', label: 'ergopti.fr' }),
		/A &lt;b&gt;/
	);

	console.log('site-seo builders: OK');
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
