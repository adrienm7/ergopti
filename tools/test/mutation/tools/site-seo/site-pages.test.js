// tools/test/mutation/tools/site-seo/site-pages.test.js

/**
 * ==============================================================================
 * MODULE: Prerendered Site Reader Mutation Suite
 * DESCRIPTION:
 * Pins the file listing, the URL mapping both ways, link resolution and every
 * field of a page record read from a temporary build.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import path from 'node:path';
import test from 'node:test';

import {
	fileForPath,
	isExcludedPath,
	listFiles,
	readSite,
	resolveLink,
	urlPathOf
} from '../../../../site-seo/lib/site-pages.js';
import { folder, rawConfig } from './lib/fixtures.js';

const C = rawConfig();

test('listFiles is recursive, relative and sorted', (t) => {
	const root = folder(t, { 'b.txt': '', 'a/z.txt': '', 'a/b/c.txt': '', 'c.txt': '', 'a.txt': '' });
	assert.deepEqual(listFiles(root), ['a.txt', 'a/b/c.txt', 'a/z.txt', 'b.txt', 'c.txt']);
});

test('URL paths follow GitHub Pages', () => {
	assert.equal(urlPathOf('index.html'), '/');
	assert.equal(urlPathOf('a/index.html'), '/a/');
	assert.equal(urlPathOf('a/b.html'), '/a/b');
	assert.equal(urlPathOf('a.html.b.html'), '/a.html.b');
	assert.equal(urlPathOf('xindex.html'), '/xindex');
});

test('fileForPath finds what would be served', () => {
	const files = new Set(['index.html', 'a.html', 'b/index.html', 'c.css', 'd', 'd.html']);
	assert.equal(fileForPath(files, '/'), 'index.html');
	assert.equal(fileForPath(files, ''), 'index.html');
	assert.equal(fileForPath(files, '//a'), 'a.html');
	assert.equal(fileForPath(files, 'b/index.html'), 'b/index.html');
	assert.equal(fileForPath(files, '/b'), 'b/index.html');
	assert.equal(fileForPath(files, '/b/'), 'b/index.html');
	assert.equal(fileForPath(files, '/a/'), null);
	assert.equal(fileForPath(files, '/c.css'), 'c.css');
	assert.equal(fileForPath(files, '/d'), 'd');
	assert.equal(fileForPath(files, '/none'), null);
});

test('excluded paths are exact, or prefixes when they end with a slash', () => {
	assert.equal(isExcludedPath(C, '/404'), true);
	assert.equal(isExcludedPath(C, '/404x'), false);
	assert.equal(isExcludedPath(C, '/404/a'), false);
	assert.equal(isExcludedPath(C, '/views/a'), true);
	assert.equal(isExcludedPath(C, '/views'), false);
	assert.equal(isExcludedPath(C, '/a/views/'), false);
});

test('resolveLink', () => {
	const page = { base: '', path: '/a/b' };
	const resolve = (href, from = page) => resolveLink(from, href, C);
	for (const href of ['mailto:x', 'TEL:1', 'javascript:x', 'data:,', 'blob:x'])
		assert.equal(resolve(href), null, href);
	assert.deepEqual(resolve('a-mailto:x'), null);
	// A blob URL has the origin of the page that made it, yet is no page
	assert.equal(resolve('blob:https://seo.test/a'), null);
	assert.deepEqual(resolve('/x-data:'), { path: '/x-data:', fragment: '' });
	assert.deepEqual(resolve('c?q=1#d%20e'), { path: '/a/c', fragment: 'd e' });
	assert.deepEqual(resolve('#f'), { path: '/a/b', fragment: 'f' });
	assert.deepEqual(resolve('/%C3%A9'), { path: '/é', fragment: '' });
	assert.deepEqual(resolve('https://seo.test/z'), { path: '/z', fragment: '' });
	assert.equal(resolve('https://other.test/z'), null);
	assert.equal(resolve('http://seo.test/z'), null);
	assert.deepEqual(resolve('http://['), { path: 'http://[', fragment: '' });
	const dev = { base: '/dev', path: '/a/b' };
	assert.deepEqual(resolve('/dev', dev), { path: '/', fragment: '' });
	assert.deepEqual(resolve('/dev/', dev), { path: '/', fragment: '' });
	assert.deepEqual(resolve('/dev/x', dev), { path: '/x', fragment: '' });
	assert.deepEqual(resolve('c', dev), { path: '/a/c', fragment: '' });
	assert.equal(resolve('/x', dev), null);
	assert.equal(resolve('/device', dev), null);
});

const FULL = `<!doctype html><html lang="en"><head>
<title> A  title </title>
<meta NAME="Description" content="desc">
<meta name="robots" content="INDEX">
<meta property="og:title" content="ot">
<meta property="og:description" content="od">
<meta property="og:image" content="oi">
<meta property="og:url" content="ou">
<meta name="twitter:card" content="tc">
<meta property="article:modified_time" content="2026">
<link rel="icon" href="i.ico">
<a rel="canonical" href="not-a-link"></a>
<link REL="Canonical" href="https://seo.test/a">
<link rel="Alternate" hreflang="fr" href="h1">
<link rel="alternate" hreflang="de">
<link rel="alternate" href="no-lang">
<link rel="stylesheet" hreflang="x" href="no">
<script type="APPLICATION/LD+JSON">{"a":1}</script>
<script type="text/javascript">x</script>
</head><body>
<a href="/out" id="one">  Out  link </a><a name="old">no href</a><span name="not-anchor"></span>
<main><h2 id="h">Two</h2><p>Read <svg>no</svg> me</p><img src="i.png"></main>
<h1>One</h1><div id="d"></div><h1x>no</h1x><ah1>no</ah1></body></html>`;

test('a page record has every field', (t) => {
	const root = folder(t, { 'a.html': FULL, 'x.css': '' });
	const site = readSite(C, root, { base: '/dev' });
	assert.deepEqual([...site.files], ['a.html', 'x.css']);
	assert.equal(site.pages.length, 1);
	const [page] = site.pages;
	const { tree, scope, source, ids, images, ...rest } = page;
	assert.deepEqual(rest, {
		file: 'a.html',
		path: '/a',
		url: 'https://seo.test/a',
		base: '/dev',
		lang: 'en',
		title: 'A title',
		description: 'desc',
		canonical: 'https://seo.test/a',
		robots: 'index',
		refresh: null,
		og: { title: 'ot', description: 'od', image: 'oi', url: 'ou' },
		twitterCard: 'tc',
		modified: '2026',
		alternates: [
			{ hreflang: 'fr', href: 'h1' },
			{ hreflang: 'de', href: '' }
		],
		jsonld: ['{"a":1}'],
		links: [{ href: '/out', text: 'Out link' }],
		headings: [
			{ level: 2, text: 'Two', id: 'h' },
			{ level: 1, text: 'One', id: null }
		],
		text: 'Two Read me',
		excluded: false,
		indexable: true
	});
	assert.equal(source, FULL);
	assert.equal(tree.type, 'root');
	assert.equal(scope.tag, 'main');
	assert.deepEqual([...ids].sort(), ['d', 'h', 'old', 'one']);
	assert.deepEqual(images, [{ attrs: { src: 'i.png' } }]);
});

test('a bare page record falls back to empty values', (t) => {
	const root = folder(t, { 'index.html': '<p>hi</p>' });
	const [page] = readSite(C, root).pages;
	assert.equal(page.base, '');
	assert.equal(page.lang, null);
	assert.equal(page.title, null);
	assert.equal(page.description, null);
	assert.equal(page.canonical, null);
	assert.equal(page.robots, '');
	assert.equal(page.refresh, null);
	assert.equal(page.scope.type, 'root');
	assert.equal(page.text, 'hi');
	assert.equal(page.indexable, true);
});

test('head metadata is read from the head only', (t) => {
	const root = folder(t, {
		'a.html': '<head></head><body><title>body</title><meta name="description" content="d"></body>'
	});
	const [page] = readSite(C, root).pages;
	assert.equal(page.title, null);
	assert.equal(page.description, null);
});

test('head-less and empty attributes', (t) => {
	const root = folder(t, {
		'a.html':
			'<html><body><title>T</title><link rel="canonical"><meta name="description"></body></html>'
	});
	const [page] = readSite(C, root).pages;
	assert.equal(page.lang, null);
	// Without a <head>, the whole tree is searched
	assert.equal(page.title, 'T');
	assert.equal(page.canonical, '');
	assert.equal(page.description, '');
	assert.equal(page.scope.tag, 'body');
});

test('what makes a page not indexable', (t) => {
	const head = (inner) => `<head>${inner}</head>`;
	const root = folder(t, {
		'noindex.html': head('<meta name="robots" content="NOINDEX, follow">'),
		'redirect.html': head('<meta http-equiv="Refresh" content="0;url=/a">'),
		'moved.html': head('<link rel="canonical" href="https://seo.test/other">'),
		'own.html': head('<link rel="canonical" href="https://seo.test/own">'),
		'404.html': head(''),
		'body-refresh.html': '<head></head><body><meta http-equiv="refresh" content=""></body>'
	});
	const { pages } = readSite(C, root);
	assert.deepEqual(
		pages.map((page) => [page.path, page.indexable, page.excluded]),
		[
			['/404', false, true],
			['/body-refresh', false, false],
			['/moved', false, false],
			['/noindex', false, false],
			['/own', true, false],
			['/redirect', false, false]
		]
	);
	assert.equal(pages[1].refresh, '');
});

test('pages sort by path, not by file name', (t) => {
	const root = folder(t, { 'b.html': '', 'b-c.html': '', 'a/index.html': '', 'index.html': '' });
	assert.deepEqual(
		readSite(C, root).pages.map((page) => page.path),
		['/', '/a/', '/b', '/b-c']
	);
});

test('a missing folder or a file is refused', (t) => {
	const root = folder(t, { f: '' });
	for (const bad of [path.join(root, 'none'), path.join(root, 'f')])
		assert.throws(() => readSite(C, bad), {
			message: `site-seo: output folder ${bad} does not exist`
		});
});

test('a record reads its links and metadata from their own elements only', (t) => {
	const html = [
		'<html lang="en"><head><title>t</title>',
		'<div name="description" content="not a meta"></div>',
		'<meta name="description" content="d"></head><body>',
		'<a rel="alternate" hreflang="de" href="/de">de</a>',
		'<area href="/map">',
		'<div type="application/ld+json">{}</div>',
		'</body></html>'
	].join('');
	const [page] = readSite(C, folder(t, { 'index.html': html })).pages;
	assert.equal(page.description, 'd');
	assert.deepEqual(page.alternates, []);
	assert.deepEqual(
		page.links.map((link) => link.href),
		['/de']
	);
	assert.deepEqual(page.jsonld, []);
});

test('only a link element of the head declares an alternate', (t) => {
	const html =
		'<html lang="en"><head><title>t</title><a rel="alternate" hreflang="de" href="/de">de</a>' +
		'</head><body></body></html>';
	const [page] = readSite(C, folder(t, { 'index.html': html })).pages;
	assert.deepEqual(page.alternates, []);
});
