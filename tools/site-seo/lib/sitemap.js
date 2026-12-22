// tools/site-seo/lib/sitemap.js

/**
 * ==============================================================================
 * MODULE: Sitemaps and robots.txt
 * DESCRIPTION:
 * Writes sitemap.xml (indexable pages with their hreflang alternates),
 * sitemap-images.xml (the images of each page) and robots.txt (every crawler
 * named with its purpose, both sitemaps declared) from the page records.
 *
 * FEATURES & RATIONALE:
 * 1. Only indexable pages are listed; a noindex, redirect or excluded page
 *    never reaches a sitemap, and the gate proves the two sets are equal.
 * 2. `lastmod` is the page's own `article:modified_time`, otherwise omitted:
 *    Google uses lastmod only when it is consistently true, so the build time
 *    is never written.
 * 3. A crawler with its own robots group ignores the `*` group, so each named
 *    group repeats the disallow rules instead of inheriting them.
 * ==============================================================================
 */

import repoPaths from '../../lib/repo-paths.cjs';
import { absoluteUrl } from './config.js';
import { resolveLink } from './site-pages.js';

function xml(text) {
	return String(text)
		.replace(/&/g, '&amp;')
		.replace(/</g, '&lt;')
		.replace(/>/g, '&gt;')
		.replace(/"/g, '&quot;')
		.replace(/'/g, '&apos;');
}

const W3C_DATE = /^\d{4}-\d{2}-\d{2}(T\d{2}:\d{2}(:\d{2}(\.\d+)?)?(Z|[+-]\d{2}:\d{2}))?$/;

/**
 * The pages a sitemap lists.
 * @param {Array<object>} pages Page records.
 * @returns {Array<object>} The indexable pages, sorted by path.
 */
export function sitemapPages(pages) {
	return pages.filter((page) => page.indexable);
}

/**
 * Builds sitemap.xml.
 * @param {Array<object>} pages Page records.
 * @returns {string} The XML document.
 */
export function buildSitemap(pages) {
	const entries = sitemapPages(pages).map((page) => {
		if (page.modified !== null && !W3C_DATE.test(page.modified))
			throw new Error(
				`site-seo sitemap: ${page.path} has an invalid article:modified_time "${page.modified}"`
			);
		const lines = [`\t<url>`, `\t\t<loc>${xml(page.url)}</loc>`];
		if (page.modified) lines.push(`\t\t<lastmod>${xml(page.modified)}</lastmod>`);
		for (const alternate of page.alternates)
			lines.push(
				`\t\t<xhtml:link rel="alternate" hreflang="${xml(alternate.hreflang)}" href="${xml(alternate.href)}" />`
			);
		lines.push(`\t</url>`);
		return lines.join('\n');
	});
	return [
		'<?xml version="1.0" encoding="UTF-8"?>',
		'<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9" xmlns:xhtml="http://www.w3.org/1999/xhtml">',
		...entries,
		'</urlset>',
		''
	].join('\n');
}

/**
 * The absolute URLs of the images a page shows, its share image first.
 * @param {Readonly<object>} config The validated configuration.
 * @param {object} page A page record.
 * @returns {string[]} Unique same-origin image URLs.
 */
export function pageImageUrls(config, page) {
	const urls = [];
	if (page.og.image && page.og.image.startsWith(`${config.origin}/`)) urls.push(page.og.image);
	for (const image of page.images) {
		const src = image.attrs.src;
		if (!src || src.startsWith('data:')) continue;
		const resolved = resolveLink(page, src, config);
		if (resolved) urls.push(absoluteUrl(config, page.base + resolved.path));
	}
	return [...new Set(urls)];
}

/**
 * Builds sitemap-images.xml.
 * @param {Readonly<object>} config The validated configuration.
 * @param {Array<object>} pages Page records.
 * @returns {string} The XML document.
 */
export function buildImageSitemap(config, pages) {
	const entries = [];
	for (const page of sitemapPages(pages)) {
		const images = pageImageUrls(config, page);
		if (images.length === 0) continue;
		entries.push(
			[
				`\t<url>`,
				`\t\t<loc>${xml(page.url)}</loc>`,
				...images.map(
					(image) => `\t\t<image:image><image:loc>${xml(image)}</image:loc></image:image>`
				),
				`\t</url>`
			].join('\n')
		);
	}
	return [
		'<?xml version="1.0" encoding="UTF-8"?>',
		'<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9" xmlns:image="http://www.google.com/schemas/sitemap-image/1.1">',
		...entries,
		'</urlset>',
		''
	].join('\n');
}

/**
 * Lists the `<loc>` URLs (and lastmod) of a sitemap document.
 * @param {string} document A sitemap.xml text.
 * @returns {Map<string, string | null>} URL to lastmod.
 */
export function parseSitemap(document) {
	const out = new Map();
	for (const match of document.matchAll(/<url>([\s\S]*?)<\/url>/g)) {
		const loc = /<loc>([^<]+)<\/loc>/.exec(match[1]);
		if (!loc) continue;
		const lastmod = /<lastmod>([^<]+)<\/lastmod>/.exec(match[1]);
		const decode = (text) =>
			text
				.replace(/&apos;/g, "'")
				.replace(/&quot;/g, '"')
				.replace(/&gt;/g, '>')
				.replace(/&lt;/g, '<')
				.replace(/&amp;/g, '&');
		out.set(decode(loc[1].trim()), lastmod ? decode(lastmod[1].trim()) : null);
	}
	return out;
}

/**
 * Builds robots.txt.
 * @param {Readonly<object>} config The validated configuration.
 * @returns {string} The robots.txt text.
 */
export function buildRobots(config) {
	const rules = ['Allow: /', ...config.robots_disallow.map((rule) => `Disallow: ${rule}`)];
	const lines = [
		`# robots.txt of ${config.origin}, generated by ${repoPaths.rel('tools', 'site-seo')} from seo.config.json.`,
		'# Ergopti is free and open source: every search engine, answer engine and',
		'# AI crawler is welcome to read, index, cite and learn from this site.',
		'',
		'User-agent: *',
		...rules
	];
	for (const crawler of config.crawlers)
		lines.push('', `# ${crawler.purpose}`, `User-agent: ${crawler.agent}`, ...rules);
	lines.push(
		'',
		`Sitemap: ${absoluteUrl(config, '/sitemap.xml')}`,
		`Sitemap: ${absoluteUrl(config, '/sitemap-images.xml')}`,
		''
	);
	return lines.join('\n');
}
