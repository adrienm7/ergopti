// tools/test/mutation/tools/site-seo/gate.test.js

/**
 * ==============================================================================
 * MODULE: Post-Build SEO Gate Mutation Suite
 * DESCRIPTION:
 * A small clean build passes; each way of breaking it gives exactly the
 * findings named, on both sides of every limit, and the static budget gives
 * exact figures.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { randomBytes } from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import { gzipSync } from 'node:zlib';

import { pageBudget, runGate } from '../../../../site-seo/lib/gate.js';
import { generate } from '../../../../site-seo/lib/generate.js';
import { readSite } from '../../../../site-seo/lib/site-pages.js';
import { config, folder } from './lib/fixtures.js';

const C = config();
const O = 'https://seo.test';
const LD = JSON.stringify({ '@context': 'https://schema.org', '@type': 'WebPage', name: 'n' });
const LINKS = '<a href="/">h</a> <a href="/a">a</a>';

/**
 * The HTML of a sound page, each part replaceable.
 * @param {string} sitePath
 * @param {object} [parts] Parts replaced.
 * @returns {string}
 */
function html(sitePath, parts = {}) {
	const slug = sitePath.replace(/\W/g, '') || 'home';
	const {
		lang = ' lang="en"',
		title = `<title>Title of ${slug.padEnd(6, '.')}</title>`,
		description = `<meta name="description" content="A description of the page ${slug.padEnd(8, '.')}">`,
		canonical = `<link rel="canonical" href="${O}${sitePath}">`,
		ogUrl = `<meta property="og:url" content="${O}${sitePath}">`,
		ogTitle = '<meta property="og:title" content="t">',
		ogDescription = '<meta property="og:description" content="d">',
		card = '<meta name="twitter:card" content="summary">',
		image = `<meta property="og:image" content="${O}/i.png">`,
		jsonld = `<script type="application/ld+json">${LD}</script>`,
		head = '',
		body = `<h1>Heading</h1>${LINKS}`
	} = parts;
	return `<!doctype html><html${lang}><head><meta charset="utf-8">${title}${description}${canonical}${ogUrl}${ogTitle}${ogDescription}${card}${image}${jsonld}${head}</head><body>${body}</body></html>`;
}

/** The files of a sound build, `pages` replacing or adding some. */
const sound = (pages = {}) => ({
	'index.html': html('/'),
	'a.html': html('/a'),
	'i.png': 'png',
	...pages
});

/**
 * Generates and gates a build.
 * @param {import('node:test').TestContext} t
 * @param {Record<string, string>} files
 * @param {{config?: object, base?: string, after?: (root: string) => void}} [options]
 * @returns {Promise<Array<[string, string, string]>>} The findings as rows.
 */
async function gate(t, files, { config: made = C, base = '', after = () => {} } = {}) {
	const root = folder(t, files);
	await generate(made, root, { base });
	after(root);
	return runGate(made, readSite(made, root, { base }), root).map(({ page, rule, message }) => [
		page,
		rule,
		message
	]);
}

/** Gates a sound build whose `/a` has some parts replaced. */
const broken = (t, parts, options) => gate(t, sound({ 'a.html': html('/a', parts) }), options);

test('a sound build has no finding', async (t) => {
	assert.deepEqual(await gate(t, sound()), []);
});

test('lang, title and description must be there', async (t) => {
	assert.deepEqual(await broken(t, { lang: '' }), [['/a', 'lang', '<html> has no lang attribute']]);
	assert.deepEqual(await broken(t, { title: '' }), [['/a', 'title', 'no <title>']]);
	assert.deepEqual(await broken(t, { description: '' }), [
		['/a', 'description', 'no <meta name="description">']
	]);
});

test('title and description lengths, inclusive at both ends', async (t) => {
	for (const size of [10, 20])
		assert.deepEqual(await broken(t, { title: `<title>${'t'.repeat(size)}</title>` }), []);
	for (const size of [9, 21]) {
		const title = 't'.repeat(size);
		assert.deepEqual(await broken(t, { title: `<title>${title}</title>` }), [
			['/a', 'title-length', `title is ${size} characters, keep 10–20: "${title}"`]
		]);
	}
	const described = (size) => ({
		description: `<meta name="description" content="${'d'.repeat(size)}">`
	});
	for (const size of [30, 40]) assert.deepEqual(await broken(t, described(size)), []);
	for (const size of [29, 41])
		assert.deepEqual(await broken(t, described(size)), [
			['/a', 'description-length', `description is ${size} characters, keep 30–40`]
		]);
});

test('a noindex page only needs its head basics, a redirect and an excluded page nothing', async (t) => {
	const files = sound({
		'n.html':
			'<head><meta name="robots" content="noindex"><title>x</title><meta name="description" content="y"></head>',
		'm.html': '<head><meta name="robots" content="noindex"></head>',
		'r.html': '<head><meta http-equiv="refresh" content="0;url=/a"></head>',
		'404.html': '<p><a href="/nowhere">x</a></p>'
	});
	assert.deepEqual(await gate(t, files), [
		['/m', 'lang', '<html> has no lang attribute'],
		['/m', 'title', 'no <title>'],
		['/m', 'description', 'no <meta name="description">'],
		['/n', 'lang', '<html> has no lang attribute']
	]);
});

test('canonical, Open Graph and Twitter card', async (t) => {
	assert.deepEqual(await broken(t, { canonical: '' }), [
		['/a', 'canonical', `no <link rel="canonical">; expected ${O}/a`]
	]);
	assert.deepEqual(await broken(t, { ogUrl: '' }), [
		['/a', 'og-url', `og:url is missing; expected ${O}/a`]
	]);
	assert.deepEqual(await broken(t, { ogUrl: '<meta property="og:url" content="x">' }), [
		['/a', 'og-url', `og:url is x; expected ${O}/a`]
	]);
	assert.deepEqual(await broken(t, { ogTitle: '' }), [['/a', 'og-title', 'no og:title']]);
	assert.deepEqual(await broken(t, { ogDescription: '' }), [
		['/a', 'og-description', 'no og:description']
	]);
	assert.deepEqual(await broken(t, { card: '' }), [['/a', 'twitter-card', 'no twitter:card']]);
	assert.deepEqual(await broken(t, { image: '' }), [['/a', 'og-image', 'no og:image']]);
});

test('the share image is absolute and, when ours, in the build', async (t) => {
	const image = (url) => ({ image: `<meta property="og:image" content="${url}">` });
	for (const url of ['/i.png', 'http://seo.test/i.png', 'x https://'])
		assert.deepEqual(await broken(t, image(url)), [
			['/a', 'og-image', `og:image must be absolute: ${url}`]
		]);
	assert.deepEqual(await broken(t, image('https://cdn.test/none.png')), []);
	assert.deepEqual(await broken(t, image(`${O}/none.png`)), [
		['/a', 'og-image', `og:image ${O}/none.png is not in the build`]
	]);
});

test('under a base path the image and links are read without it', async (t) => {
	const page = (p, links) =>
		html(p, {
			image: `<meta property="og:image" content="${O}/dev/i.png">`,
			body: `<h1>H</h1>${links}`
		});
	const links = '<a href="/dev/">h</a><a href="/dev/a">a</a>';
	const files = { 'index.html': page('/', links), 'a.html': page('/a', links), 'i.png': 'x' };
	assert.deepEqual(await gate(t, files, { base: '/dev' }), []);
	// A hreflang naming the base itself is the home page
	const set = alt('en', `${O}/`) + alt('fr', `${O}/dev`) + alt('x-default', `${O}/`);
	const translated = {
		...files,
		'index.html': html('/', {
			head: set,
			body: `<h1>H</h1>${links}`,
			image: `<meta property="og:image" content="${O}/dev/i.png">`
		})
	};
	assert.deepEqual(await gate(t, translated, { base: '/dev' }), []);
});

test('JSON-LD: present, parsed, valid and its questions visible', async (t) => {
	assert.deepEqual(await broken(t, { jsonld: '' }), [
		['/a', 'jsonld', 'no application/ld+json block']
	]);
	const script = (text) => `<script type="application/ld+json">${text}</script>`;
	const bad = await broken(t, { jsonld: script(LD) + script('{') + script('{"@type":"X"}') });
	assert.deepEqual(bad.length, 2);
	assert.deepEqual(bad[0].slice(0, 2), ['/a', 'jsonld']);
	assert.match(bad[0][2], /^block 2 is not JSON: \S/);
	assert.deepEqual(bad[1], ['/a', 'jsonld', 'block 3: @context must be https://schema.org']);
	const faq = script(
		JSON.stringify({
			'@context': 'https://schema.org',
			'@type': 'FAQPage',
			mainEntity: ['  Why\n  NOT? ', 'Gone?'].map((name) => ({
				'@type': 'Question',
				name,
				acceptedAnswer: { '@type': 'Answer', text: 'a' }
			}))
		})
	);
	assert.deepEqual(
		await broken(t, { jsonld: faq, body: `<main><p>Why NOT? yes</p><h1>H</h1></main>${LINKS}` }),
		[['/a', 'faq-visible', 'FAQ question is not visible on the page: "Gone?"']]
	);
});

test('an article gives no date, to its reader or to who shares it', async (t) => {
	const script = (node) =>
		`<script type="application/ld+json">${JSON.stringify({ '@context': 'https://schema.org', ...node })}</script>`;
	const dated =
		'<meta property="article:published_time" content="2026"><meta property="article:x" content="x">';
	const article = { '@type': 'Article', headline: 'h', author: 'a' };
	const body = `<main><h1>H</h1><p>On <time datetime="2026-01-02">a day</time></p></main>${LINKS}`;
	const found = (jsonld) => broken(t, { jsonld: script(jsonld) + dated, body });
	const problems = ['<meta article:published_time>', '<time 2026-01-02>'].map((date) => [
		'/a',
		'article-date',
		`${date} dates an article, and the site shows no such date`
	]);
	assert.deepEqual(await found(article), problems);
	assert.deepEqual(
		await found({ '@graph': [{ '@type': 'WebSite', name: 'n', url: 'u' }, article] }),
		problems
	);
	assert.deepEqual(await found({ '@type': 'WebSite', name: 'n', url: 'u' }), []);
});

test('the heading outline', async (t) => {
	const outline = async (headings) =>
		(await broken(t, { body: headings + LINKS })).map(([, rule, message]) => [rule, message]);
	assert.deepEqual(await outline(''), [['outline', '0 <h1>; a page has exactly one']]);
	assert.deepEqual(await outline('<h1>a</h1><h1>b</h1>'), [
		['outline', '2 <h1>; a page has exactly one']
	]);
	assert.deepEqual(await outline('<h2>a</h2><h1>b</h1>'), [
		['outline', 'the first heading is <h2>, not <h1>']
	]);
	assert.deepEqual(await outline('<h1>a</h1><h2>b</h2><h3>c</h3><h2>d</h2><h4>Four</h4>'), [
		['outline', '<h4> "Four" skips a level after <h2>']
	]);
	assert.deepEqual(await outline('<h1>a</h1><h2> </h2>'), [['outline', 'an empty <h2>']]);
});

test('images need an alt and dimensions', async (t) => {
	const images = async (tags) =>
		(await broken(t, { body: `<h1>H</h1>${tags}${LINKS}` })).map(([, rule, message]) => [
			rule,
			message
		]);
	const dimensions = (label) => [
		'image-dimensions',
		`<img src="${label}"> has no width and height: it shifts the layout (CLS)`
	];
	assert.deepEqual(await images('<img src="i.png" alt="" width="1" height="1">'), []);
	assert.deepEqual(await images('<img src="i.png" alt="" style="aspect-ratio: 1">'), []);
	assert.deepEqual(await images('<img src="i.png" width="1" height="1">'), [
		['image-alt', '<img src="i.png"> has no alt (use alt="" when decorative)']
	]);
	for (const size of ['width="1"', 'height="1"', 'style="color: red"', ''])
		assert.deepEqual(await images(`<img src="i.png" alt="x" ${size}>`), [dimensions('i.png')]);
	assert.deepEqual(await images('<img>'), [
		['image-alt', '<img src="(no src)"> has no alt (use alt="" when decorative)'],
		dimensions('(no src)')
	]);
});

/** A hreflang link. */
const alt = (hreflang, href) => `<link rel="alternate" hreflang="${hreflang}" href="${href}">`;

test('hreflang: itself, x-default, targets and reciprocity', async (t) => {
	const set = alt('en', `${O}/`) + alt('fr', `${O}/a`) + alt('x-default', `${O}/`);
	const both = (home, other, options) =>
		gate(
			t,
			sound({ 'index.html': html('/', { head: home }), 'a.html': html('/a', { head: other }) }),
			options
		);
	assert.deepEqual(await both(set, set), []);
	const noSelf = alt('en', `${O}/`) + alt('x-default', `${O}/a`);
	assert.deepEqual(await both('', noSelf), [
		['/a', 'hreflang', 'the hreflang set does not include the page itself']
	]);
	assert.deepEqual(await both(set, alt('en', `${O}/`) + alt('fr', `${O}/a`)), [
		['/a', 'hreflang', 'the hreflang set has no x-default']
	]);
	for (const href of [`${O}/gone`, 'https://cdn.test/', '/'])
		assert.deepEqual(
			await both(
				'',
				alt('en', href) + alt('fr', `${O}/a`) + alt('x-default', 'https://nowhere.test/')
			),
			[['/a', 'hreflang', `hreflang en points at ${href}, which is not a page of the build`]]
		);
	const back = ['/a', 'hreflang', `/ does not link back to ${O}/a (hreflang must be reciprocal)`];
	assert.deepEqual(await both('', set), [back]);
	// Linking back under another language is not reciprocal
	const wrong = alt('en', `${O}/`) + alt('de', `${O}/a`) + alt('x-default', `${O}/`);
	assert.deepEqual(await both(wrong, set), [back]);
});

test('the budget limits, at and over each', async (t) => {
	const made = (budget) => config((c) => Object.assign(c.gate.budget, budget));
	const assets = sound({
		'a.html': html('/a', {
			head: '<script src="/s.js"></script><script src="https://cdn.test/t.js"></script><script src="//cdn.two/u.js"></script>'
		}),
		's.js': 'x'
	});
	const root = folder(t, assets);
	const site = readSite(C, root);
	const figures = pageBudget(C, site.pages[1], root, site.files);
	assert.equal(figures.requests, 4);
	const at = made({
		max_requests: 4,
		max_third_party_requests: 2,
		max_weight_bytes: figures.weight,
		max_html_gzip_bytes: figures.htmlGzip
	});
	// The home page has no asset, and is lighter than /a
	assert.deepEqual(await gate(t, assets, { config: at }), []);
	const under = made({
		max_requests: 3,
		max_third_party_requests: 1,
		max_weight_bytes: figures.weight - 1,
		max_html_gzip_bytes: figures.htmlGzip - 1
	});
	assert.deepEqual(await gate(t, assets, { config: under }), [
		['/a', 'budget-requests', '4 requests on load, budget 3'],
		[
			'/a',
			'budget-third-party',
			'2 third-party requests (https://cdn.test/t.js, https://cdn.two/u.js), budget 1'
		],
		['/a', 'budget-weight', `${figures.weight} bytes on load, budget ${figures.weight - 1}`],
		['/a', 'budget-html', `${figures.htmlGzip} gzip bytes of HTML, budget ${figures.htmlGzip - 1}`]
	]);
});

test('pageBudget counts what loads and weighs text gzipped', (t) => {
	const text = 'abc '.repeat(200);
	const binary = randomBytes(64);
	const zeros = Buffer.alloc(500);
	const textNames = 'b.css c.js d.mjs e.json f.svg g.txt h.xml i.map j.html'.split(' ');
	const source = [
		'<link rel="STYLESHEET" href="/b.css">',
		'<link rel="modulepreload" href="/d.mjs">',
		'<link rel="x preload" href="/e.json">',
		'<link rel="shortcut icon" href="/f.svg">',
		'<link rel="canonical" href="/no1"><link rel="preloadx" href="/no2"><link rel="xicon" href="/no3">',
		'<link href="/no4">',
		'<script src="/c.js"></script><script src="/c.js#again"></script><script>inline</script>',
		'<script src="data:,x"></script><script src="#x"></script><script src="mailto:x"></script>',
		'<img src="/g.txt"><img src="/h.xml" loading="eager"><img src="/no5" loading="lazy">',
		'<iframe src="/i.map"></iframe><audio src="/j.html"></audio>',
		'<video src="/k.bin" poster="/l.css.bin"></video>',
		'<div src="/no6" href="/no7"><img src="/gone"></div>',
		'<img src="https://cdn.test/x"><img src="https://cdn.test/x"><img src="/k.bin?v=2">',
		// Not a request to another host, though its text holds two slashes
		'<script src="blob:https://cdn.test/b"></script>'
	].join('');
	const files = Object.fromEntries(textNames.map((name) => [name, text]));
	const root = folder(t, { ...files, 'k.bin': binary, 'l.css.bin': zeros, 'p.html': source });
	const site = readSite(C, root);
	const page = site.pages.find((candidate) => candidate.path === '/p');
	const htmlGzip = gzipSync(Buffer.from(source)).length;
	assert.deepEqual(pageBudget(C, page, root, site.files), {
		requests: 1 + 12 + 1,
		thirdParty: ['https://cdn.test/x'],
		weight:
			textNames.length * gzipSync(Buffer.from(text)).length +
			binary.length +
			zeros.length +
			htmlGzip,
		htmlGzip,
		missing: ['/gone']
	});
});

test('a missing asset, broken links and anchors, and orphans', async (t) => {
	assert.deepEqual(await broken(t, { head: '<script src="/none.js"></script>' }), [
		['/a', 'asset', 'the page loads /none.js, which is not in the build']
	]);
	const body = (links) => ({ body: `<h1>H</h1>${links}${LINKS}` });
	assert.deepEqual(await broken(t, body('<a href="/gone">Go  there</a>')), [
		['/a', 'broken-link', 'link to /gone ("Go there") has no target in the build']
	]);
	assert.deepEqual(
		await broken(t, body('<a href="https://o.test/x">o</a><a href="mailto:a">m</a>')),
		[]
	);
	assert.deepEqual(await broken(t, body('<a href="/#no">n</a>')), [
		['/a', 'broken-anchor', 'link to /#no names #no, which / does not have']
	]);
	assert.deepEqual(await broken(t, body('<a href="#here">n</a><p id="here">x</p>')), []);
	// A file that is no page has no anchors to check
	assert.deepEqual(await broken(t, body('<a href="/i.png#x">n</a>')), []);
	// A target reached through its file name is the same page
	assert.deepEqual(await broken(t, body('<a href="/index.html#no">n</a>')), [
		['/a', 'broken-anchor', 'link to /index.html#no names #no, which / does not have']
	]);
	const orphan = await gate(
		t,
		sound({
			'b.html': html('/b', { body: '<h1>H</h1><a href="/b">self</a>' }),
			'n.html':
				'<html lang="en"><head><meta name="robots" content="noindex"><title>n</title><meta name="description" content="n"></head><a href="/b">b</a>'
		})
	);
	assert.deepEqual(orphan, [['/b', 'orphan', 'no other indexable page links here']]);
	// The home page needs no link to it
	const lonely = { 'index.html': html('/', { body: '<h1>H</h1>' }), 'i.png': 'x' };
	assert.deepEqual(await gate(t, lonely), []);
	// Linked through the file name, a page is no orphan
	const byFile = sound({
		'index.html': html('/', { body: '<h1>H</h1><a href="/a.html">a</a>' })
	});
	assert.deepEqual(await gate(t, byFile), []);
});

test('titles and descriptions are unique among indexable pages', async (t) => {
	const same = {
		title: '<title>Same title!</title>',
		description: `<meta name="description" content="${'s'.repeat(30)}">`
	};
	const files = sound({
		'index.html': html('/', same),
		'a.html': html('/a', same),
		'n.html': html('/n', { ...same, head: '<meta name="robots" content="noindex">' })
	});
	assert.deepEqual(await gate(t, files), [
		['/a', 'duplicate-title', 'same title as /: "Same title!"'],
		['/a', 'duplicate-description', `same description as /: "${'s'.repeat(30)}"`]
	]);
	const none = sound({
		'index.html': html('/', { title: '' }),
		'a.html': html('/a', { title: '' })
	});
	assert.deepEqual(
		(await gate(t, none)).map(([, rule]) => rule),
		['title', 'title']
	);
});

test('generated files must exist and be what would be written now', async (t) => {
	const names = ['sitemap.xml', 'sitemap-images.xml', 'robots.txt', 'llms.txt'];
	const missing = (file) => [
		`/${file}`,
		'generated',
		`${file} is missing; run the site-seo generate step after the build`
	];
	const all = [...names, 'llms-full.txt', `${C.indexnow.key}.txt`];
	const gone = await gate(t, sound(), {
		after: (root) => all.forEach((file) => fs.rmSync(path.join(root, file)))
	});
	assert.deepEqual(gone, all.map(missing));
	const stale = await gate(t, sound(), {
		after: (root) => names.forEach((file) => fs.appendFileSync(path.join(root, file), 'x'))
	});
	assert.deepEqual(
		stale,
		names.map((file) => [
			`/${file}`,
			'generated',
			`${file} is out of sync with the pages; regenerate it after the last page change`
		])
	);
});

test('only stylesheet-like links and video posters load something', (t) => {
	const source = [
		'<a rel="icon" href="/no-link">a</a>',
		'<audio poster="/no-video"></audio>',
		'<img src="http://plain.test/x.png" alt="x">'
	].join('');
	const root = folder(t, { 'index.html': source });
	const site = readSite(C, root);
	const figures = pageBudget(C, site.pages[0], root, site.files);
	assert.deepEqual(figures.thirdParty, ['http://plain.test/x.png']);
	assert.deepEqual(figures.missing, []);
});

test('a link back under the right language but to another address is not reciprocal', async (t) => {
	const set = alt('en', `${O}/`) + alt('fr', `${O}/a`) + alt('x-default', `${O}/`);
	const astray = alt('en', `${O}/`) + alt('fr', `${O}/`) + alt('x-default', `${O}/`);
	const pages = { 'index.html': html('/', { head: astray }), 'a.html': html('/a', { head: set }) };
	assert.deepEqual(await gate(t, sound(pages)), [
		['/a', 'hreflang', `/ does not link back to ${O}/a (hreflang must be reciprocal)`]
	]);
});
