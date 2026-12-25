// tools/test/mutation/tools/site-seo/feed.test.js

/**
 * ==============================================================================
 * MODULE: Release Feeds Mutation Suite
 * DESCRIPTION:
 * Pins the entry selection, order and refusals, and both feeds as exact XML.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { buildAtom, buildRss, feedEntries } from '../../../../site-seo/lib/feed.js';
import { config, rawConfig } from './lib/fixtures.js';

/**
 * A release as the API gives it.
 * @param {string} tag
 * @param {number} day Day of January 2026.
 * @param {object} [more] Other fields.
 * @returns {object}
 */
const release = (tag, day, more = {}) => ({
	tag_name: tag,
	html_url: `https://forge.test/${tag}`,
	published_at: `2026-01-${String(day).padStart(2, '0')}T00:00:00Z`,
	...more
});

test('entries: drafts out, prereleases on demand, newest first', () => {
	const releases = [
		release('a', 1, { name: '', body: '  notes \n' }),
		release('b', 3, { name: 'Bee', body: null }),
		release('d', 4, { draft: true }),
		release('p', 2, { prerelease: true })
	];
	const entries = feedEntries(releases);
	assert.deepEqual(entries, [
		{
			tag: 'b',
			title: 'Bee',
			url: 'https://forge.test/b',
			date: new Date('2026-01-03T00:00:00Z'),
			notes: ''
		},
		{
			tag: 'a',
			title: 'a',
			url: 'https://forge.test/a',
			date: new Date('2026-01-01T00:00:00Z'),
			notes: 'notes'
		}
	]);
	assert.deepEqual(
		feedEntries(releases, { includePrereleases: true }).map((entry) => entry.tag),
		['b', 'p', 'a']
	);
});

test('entries: same date sorts by tag, later tag first, and the limit cuts', () => {
	const tags = (list, options) => feedEntries(list, options).map((entry) => entry.tag);
	assert.deepEqual(tags([release('a', 1), release('c', 1), release('b', 1)]), ['c', 'b', 'a']);
	assert.deepEqual(tags([release('c', 1), release('b', 1), release('a', 1)]), ['c', 'b', 'a']);
	const many = Array.from({ length: 31 }, (_, index) => release(`v${index}`, 1));
	assert.equal(feedEntries(many).length, 30);
	assert.deepEqual(tags([release('a', 1), release('b', 2)], { limit: 1 }), ['b']);
});

test('entries: refusals', () => {
	const refuses = (releases, message) =>
		assert.throws(() => feedEntries(releases), { message: `site-seo feed: ${message}` });
	refuses(null, 'releases must be a list');
	refuses({}, 'releases must be a list');
	for (const tag of [undefined, '', 5])
		refuses([release('a', 1, { tag_name: tag })], 'a release has no tag_name');
	refuses([release('a', 1, { published_at: 'x' })], 'release a has no valid published_at');
	for (const url of [undefined, 'http://x', 'x https://', ['https://x']])
		refuses([release('a', 1, { html_url: url })], 'release a has no html_url');
});

const SPECIAL = [release('v2', 3, { name: 'T<&>"', body: 'N & <n>' }), release('v1', 1)];
const made = config((c) => {
	c.site_name = 'A&B';
	c.author = { ...c.author, name: '<Ann>', url: 'https://ann.test/?a&b' };
});

test('RSS is exactly this', () => {
	assert.equal(
		buildRss(made, SPECIAL),
		[
			'<?xml version="1.0" encoding="UTF-8"?>',
			'<rss version="2.0" xmlns:atom="http://www.w3.org/2005/Atom">',
			'<channel>',
			'<title>A&amp;B releases</title>',
			'<link>https://seo.test/changelog</link>',
			'<atom:link href="https://seo.test/changelog.xml" rel="self" type="application/rss+xml" />',
			'<description>Tag &amp; line</description>',
			'<language>en</language>',
			'<lastBuildDate>Sat, 03 Jan 2026 00:00:00 GMT</lastBuildDate>',
			'<item>',
			'<title>T&lt;&amp;&gt;&quot;</title>',
			'<link>https://forge.test/v2</link>',
			'<guid isPermaLink="true">https://forge.test/v2</guid>',
			'<pubDate>Sat, 03 Jan 2026 00:00:00 GMT</pubDate>',
			'<description>N &amp; &lt;n&gt;</description>',
			'</item>',
			'<item>',
			'<title>v1</title>',
			'<link>https://forge.test/v1</link>',
			'<guid isPermaLink="true">https://forge.test/v1</guid>',
			'<pubDate>Thu, 01 Jan 2026 00:00:00 GMT</pubDate>',
			'<description>v1</description>',
			'</item>',
			'</channel>',
			'</rss>',
			''
		].join('\n')
	);
});

test('RSS takes its own paths and selection, and may be empty', () => {
	const rss = buildRss(rawConfig(), [release('p', 1, { prerelease: true })], {
		path: '/dev.xml',
		pagePath: '/dev',
		includePrereleases: true
	});
	assert.match(
		rss,
		/<link>https:\/\/seo\.test\/dev<\/link>\n<atom:link href="https:\/\/seo\.test\/dev\.xml"/
	);
	assert.match(rss, /<title>p<\/title>/);
	const empty = buildRss(rawConfig(), []);
	assert.equal(empty.includes('lastBuildDate'), false);
	assert.equal(empty.endsWith('<language>en</language>\n</channel>\n</rss>\n'), true);
});

test('Atom is exactly this', () => {
	const date = (day) => `2026-01-0${day}T00:00:00.000Z`;
	assert.equal(
		buildAtom(made, SPECIAL),
		[
			'<?xml version="1.0" encoding="UTF-8"?>',
			'<feed xmlns="http://www.w3.org/2005/Atom" xml:lang="en">',
			'<title>A&amp;B releases</title>',
			'<subtitle>Tag &amp; line</subtitle>',
			'<id>https://seo.test/changelog.atom</id>',
			'<link rel="self" type="application/atom+xml" href="https://seo.test/changelog.atom" />',
			'<link rel="alternate" type="text/html" href="https://seo.test/changelog" />',
			`<updated>${date(3)}</updated>`,
			'<author><name>&lt;Ann&gt;</name><uri>https://ann.test/?a&amp;b</uri></author>',
			'<entry>',
			'<title>T&lt;&amp;&gt;&quot;</title>',
			'<id>https://forge.test/v2</id>',
			'<link rel="alternate" type="text/html" href="https://forge.test/v2" />',
			`<updated>${date(3)}</updated>`,
			`<published>${date(3)}</published>`,
			'<content type="text">N &amp; &lt;n&gt;</content>',
			'</entry>',
			'<entry>',
			'<title>v1</title>',
			'<id>https://forge.test/v1</id>',
			'<link rel="alternate" type="text/html" href="https://forge.test/v1" />',
			`<updated>${date(1)}</updated>`,
			`<published>${date(1)}</published>`,
			'<content type="text">v1</content>',
			'</entry>',
			'</feed>',
			''
		].join('\n')
	);
});

test('Atom takes its own paths and needs a release', () => {
	const atom = buildAtom(rawConfig(), [release('p', 1, { prerelease: true })], {
		path: '/dev.atom',
		pagePath: '/dev',
		includePrereleases: true
	});
	assert.match(atom, /<id>https:\/\/seo\.test\/dev\.atom<\/id>/);
	assert.match(atom, /href="https:\/\/seo\.test\/dev" \/>/);
	assert.throws(() => buildAtom(rawConfig(), []), {
		message: 'site-seo feed: an Atom feed needs at least one release (its updated date)'
	});
});
