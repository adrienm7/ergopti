// tools/site-seo/lib/feed.js

/**
 * ==============================================================================
 * MODULE: Release Feeds
 * DESCRIPTION:
 * Builds the RSS 2.0 and Atom feeds of the project's releases from the GitHub
 * releases API shape (`tag_name`, `name`, `html_url`, `published_at`, `body`,
 * `draft`, `prerelease`). Readers, aggregators and answer engines use them to
 * learn about a release on the site's own domain.
 *
 * FEATURES & RATIONALE:
 * 1. Drafts never appear; prereleases only when asked (the dev channel).
 * 2. Entries are newest first, dated by `published_at`; a release with no date
 *    or no tag stops the build instead of producing an undated entry.
 * 3. The release notes go in as plain text: they are Markdown, and a feed
 *    reader showing the raw text loses nothing a broken HTML rendering would.
 * ==============================================================================
 */

import { absoluteUrl } from './config.js';
import { compareText } from './text.js';

function xml(text) {
	return String(text)
		.replace(/&/g, '&amp;')
		.replace(/</g, '&lt;')
		.replace(/>/g, '&gt;')
		.replace(/"/g, '&quot;');
}

/**
 * The releases a feed lists, validated and sorted newest first.
 * @param {Array<object>} releases GitHub releases API objects.
 * @param {{includePrereleases?: boolean, limit?: number}} [options] Selection.
 * @returns {Array<{tag: string, title: string, url: string, date: Date, notes: string}>} Entries.
 */
export function feedEntries(releases, { includePrereleases = false, limit = 30 } = {}) {
	if (!Array.isArray(releases)) throw new Error('site-seo feed: releases must be a list');
	return releases
		.filter((release) => !release.draft && (includePrereleases || !release.prerelease))
		.map((release) => {
			if (typeof release.tag_name !== 'string' || !release.tag_name)
				throw new Error('site-seo feed: a release has no tag_name');
			const date = new Date(release.published_at);
			if (Number.isNaN(date.getTime()))
				throw new Error(`site-seo feed: release ${release.tag_name} has no valid published_at`);
			if (typeof release.html_url !== 'string' || !release.html_url.startsWith('https://'))
				throw new Error(`site-seo feed: release ${release.tag_name} has no html_url`);
			return {
				tag: release.tag_name,
				title: release.name || release.tag_name,
				url: release.html_url,
				date,
				notes: typeof release.body === 'string' ? release.body.trim() : ''
			};
		})
		.sort((a, b) => b.date - a.date || compareText(b.tag, a.tag))
		.slice(0, limit);
}

/**
 * Builds the RSS 2.0 feed.
 * @param {Readonly<object>} config The validated configuration.
 * @param {Array<object>} releases GitHub releases API objects.
 * @param {{path?: string, pagePath?: string, includePrereleases?: boolean}} [options]
 *   The feed's own path and the changelog page it describes.
 * @returns {string} The XML document.
 */
export function buildRss(
	config,
	releases,
	{ path = '/changelog.xml', pagePath = '/changelog', ...selection } = {}
) {
	const entries = feedEntries(releases, selection);
	const lines = [
		'<?xml version="1.0" encoding="UTF-8"?>',
		'<rss version="2.0" xmlns:atom="http://www.w3.org/2005/Atom">',
		'<channel>',
		`<title>${xml(`${config.site_name} releases`)}</title>`,
		`<link>${xml(absoluteUrl(config, pagePath))}</link>`,
		`<atom:link href="${xml(absoluteUrl(config, path))}" rel="self" type="application/rss+xml" />`,
		`<description>${xml(config.tagline)}</description>`,
		`<language>${xml(config.default_locale)}</language>`
	];
	if (entries.length) lines.push(`<lastBuildDate>${entries[0].date.toUTCString()}</lastBuildDate>`);
	for (const entry of entries)
		lines.push(
			'<item>',
			`<title>${xml(entry.title)}</title>`,
			`<link>${xml(entry.url)}</link>`,
			`<guid isPermaLink="true">${xml(entry.url)}</guid>`,
			`<pubDate>${entry.date.toUTCString()}</pubDate>`,
			`<description>${xml(entry.notes || entry.title)}</description>`,
			'</item>'
		);
	lines.push('</channel>', '</rss>', '');
	return lines.join('\n');
}

/**
 * Builds the Atom feed.
 * @param {Readonly<object>} config The validated configuration.
 * @param {Array<object>} releases GitHub releases API objects.
 * @param {{path?: string, pagePath?: string, includePrereleases?: boolean}} [options] See buildRss.
 * @returns {string} The XML document.
 */
export function buildAtom(
	config,
	releases,
	{ path = '/changelog.atom', pagePath = '/changelog', ...selection } = {}
) {
	const entries = feedEntries(releases, selection);
	if (entries.length === 0)
		throw new Error('site-seo feed: an Atom feed needs at least one release (its updated date)');
	const lines = [
		'<?xml version="1.0" encoding="UTF-8"?>',
		`<feed xmlns="http://www.w3.org/2005/Atom" xml:lang="${xml(config.default_locale)}">`,
		`<title>${xml(`${config.site_name} releases`)}</title>`,
		`<subtitle>${xml(config.tagline)}</subtitle>`,
		`<id>${xml(absoluteUrl(config, path))}</id>`,
		`<link rel="self" type="application/atom+xml" href="${xml(absoluteUrl(config, path))}" />`,
		`<link rel="alternate" type="text/html" href="${xml(absoluteUrl(config, pagePath))}" />`,
		`<updated>${entries[0].date.toISOString()}</updated>`,
		`<author><name>${xml(config.author.name)}</name><uri>${xml(config.author.url)}</uri></author>`
	];
	for (const entry of entries)
		lines.push(
			'<entry>',
			`<title>${xml(entry.title)}</title>`,
			`<id>${xml(entry.url)}</id>`,
			`<link rel="alternate" type="text/html" href="${xml(entry.url)}" />`,
			`<updated>${entry.date.toISOString()}</updated>`,
			`<published>${entry.date.toISOString()}</published>`,
			`<content type="text">${xml(entry.notes || entry.title)}</content>`,
			'</entry>'
		);
	lines.push('</feed>', '');
	return lines.join('\n');
}
