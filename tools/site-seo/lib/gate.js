// tools/site-seo/lib/gate.js

/**
 * ==============================================================================
 * MODULE: Post-Build SEO Gate
 * DESCRIPTION:
 * Checks a prerendered site before it is published: every page has its title,
 * description, canonical, valid JSON-LD, share image and heading outline;
 * titles and descriptions are unique; no internal link is broken and no page
 * is an orphan; the sitemap, the image sitemap, robots.txt and llms.txt match
 * the pages; hreflang is reciprocal; every image has an alt and dimensions;
 * and each page stays inside its request and weight budget.
 *
 * FEATURES & RATIONALE:
 * 1. Each finding names its page, its rule and what to change, so a red gate
 *    is a to-do list, not a mystery.
 * 2. Generated files are compared with what the generators would write now, so
 *    a page added after generation (or a hand-edited sitemap) is caught.
 * 3. The budget is static (it reads the HTML and the files it references): it
 *    runs without a browser in every CI lane. An image without width and
 *    height is the layout shift the browser budget would measure later.
 * ==============================================================================
 */

import fs from 'node:fs';
import path from 'node:path';
import { gzipSync } from 'node:zlib';
import { findAll } from './html.js';
import { faqQuestions, isArticle, validateJsonLd } from './jsonld.js';
import { buildLlmsTxt, llmsFullFile, llmsFullLocales } from './llms.js';
import { fileForPath, resolveLink } from './site-pages.js';
import { buildImageSitemap, buildRobots, buildSitemap } from './sitemap.js';

const TEXT_TYPES = /\.(html|css|js|mjs|json|svg|txt|xml|map)$/i;

/**
 * The site path a URL of our origin names. A sub-path build links both its own
 * files (under the base) and production URLs (canonical, hreflang: without it),
 * so the base is removed only where the path starts with it.
 * @param {string} url An absolute URL.
 * @param {string} base The build's base path ("" or "/dev").
 * @returns {string}
 */
function sitePathOf(url, base) {
	const { pathname } = new URL(url);
	if (base && (pathname === base || pathname.startsWith(`${base}/`)))
		return pathname.slice(base.length) || '/';
	return pathname;
}

/**
 * The requests a page makes on load and the bytes they weigh, read statically.
 * @param {Readonly<object>} config The validated configuration.
 * @param {object} page A page record.
 * @param {string} root The output folder.
 * @param {Set<string>} files The output's relative file paths.
 * @returns {{requests: number, thirdParty: string[], weight: number, htmlGzip: number, missing: string[]}} The budget figures.
 */
export function pageBudget(config, page, root, files) {
	const urls = new Set();
	const thirdParty = new Set();
	const add = (raw) => {
		if (!raw || raw.startsWith('data:') || raw.startsWith('#')) return;
		const resolved = resolveLink(page, raw, config);
		if (resolved === null) {
			if (/^(https?:)?\/\//.test(raw)) thirdParty.add(new URL(raw, config.origin).href);
			return;
		}
		urls.add(resolved.path);
	};
	const walk = (node) => {
		for (const child of node.children) {
			if (child.type !== 'element') continue;
			const { tag, attrs } = child;
			const rel = (attrs.rel ?? '').toLowerCase();
			if (tag === 'script' && attrs.src) add(attrs.src);
			else if (tag === 'link' && /(^|\s)(stylesheet|modulepreload|preload|icon)(\s|$)/.test(rel))
				add(attrs.href);
			else if (
				(tag === 'img' || tag === 'iframe' || tag === 'video' || tag === 'audio') &&
				attrs.loading !== 'lazy'
			) {
				add(attrs.src);
				if (tag === 'video') add(attrs.poster);
			}
			walk(child);
		}
	};
	walk(page.tree);
	const missing = [];
	let weight = 0;
	for (const sitePath of urls) {
		const file = fileForPath(files, sitePath);
		if (file === null) {
			missing.push(sitePath);
			continue;
		}
		const bytes = fs.readFileSync(path.join(root, file));
		weight += TEXT_TYPES.test(file) ? gzipSync(bytes).length : bytes.length;
	}
	const htmlGzip = gzipSync(Buffer.from(page.source)).length;
	return {
		requests: 1 + urls.size + thirdParty.size,
		thirdParty: [...thirdParty],
		weight: weight + htmlGzip,
		htmlGzip,
		missing
	};
}

/**
 * Where a page gives a date: to its reader, or to the sites that share it.
 * @param {{tree: object}} page A page of the build.
 * @returns {string[]} The elements, as written.
 */
const articleDates = ({ tree }) =>
	findAll(
		tree,
		({ tag, attrs }) => tag === 'time' || /^article:\w+_time$/.test(attrs.property)
	).map(({ tag, attrs }) => `<${tag} ${attrs.datetime ?? attrs.property ?? ''}>`);

/**
 * Runs every check over a build output.
 * @param {Readonly<object>} config The validated configuration.
 * @param {{files: Set<string>, pages: Array<object>}} site The output read by readSite.
 * @param {string} root The output folder.
 * @returns {Array<{page: string, rule: string, message: string}>} Findings; empty when the site passes.
 */
export function runGate(config, site, root) {
	const findings = [];
	const report = (page, rule, message) => findings.push({ page, rule, message });
	const { pages, files } = site;
	const byPath = new Map(pages.map((page) => [page.path, page]));
	const indexable = pages.filter((page) => page.indexable);
	const { gate } = config;

	for (const page of pages) {
		// A redirect stub (a former URL) only has to send readers on.
		if (page.excluded || page.refresh !== null) continue;
		const at = page.path;
		if (!page.lang) report(at, 'lang', '<html> has no lang attribute');
		if (!page.title) report(at, 'title', 'no <title>');
		else if (
			page.indexable &&
			(page.title.length < gate.title_min || page.title.length > gate.title_max)
		)
			report(
				at,
				'title-length',
				`title is ${page.title.length} characters, keep ${gate.title_min}–${gate.title_max}: "${page.title}"`
			);
		if (!page.description) report(at, 'description', 'no <meta name="description">');
		else if (
			page.indexable &&
			(page.description.length < gate.description_min ||
				page.description.length > gate.description_max)
		)
			report(
				at,
				'description-length',
				`description is ${page.description.length} characters, keep ${gate.description_min}–${gate.description_max}`
			);
		if (!page.indexable) continue;

		if (page.canonical === null)
			report(at, 'canonical', `no <link rel="canonical">; expected ${page.url}`);
		if (page.og.url !== page.url)
			report(at, 'og-url', `og:url is ${page.og.url ?? 'missing'}; expected ${page.url}`);
		if (!page.og.title) report(at, 'og-title', 'no og:title');
		if (!page.og.description) report(at, 'og-description', 'no og:description');
		if (!page.twitterCard) report(at, 'twitter-card', 'no twitter:card');
		if (!page.og.image) report(at, 'og-image', 'no og:image');
		else if (!/^https:\/\//.test(page.og.image))
			report(at, 'og-image', `og:image must be absolute: ${page.og.image}`);
		else if (page.og.image.startsWith(`${config.origin}/`)) {
			const imagePath = sitePathOf(page.og.image, page.base);
			if (fileForPath(files, imagePath) === null)
				report(at, 'og-image', `og:image ${page.og.image} is not in the build`);
		}

		if (page.jsonld.length === 0) report(at, 'jsonld', 'no application/ld+json block');
		for (const [index, block] of page.jsonld.entries()) {
			let parsed;
			try {
				parsed = JSON.parse(block);
			} catch (error) {
				report(at, 'jsonld', `block ${index + 1} is not JSON: ${error.message}`);
				continue;
			}
			for (const problem of validateJsonLd(parsed))
				report(at, 'jsonld', `block ${index + 1}: ${problem}`);
			if (isArticle(parsed))
				for (const date of articleDates(page))
					report(at, 'article-date', `${date} dates an article, and the site shows no such date`);
			const visible = page.text.toLowerCase();
			for (const question of faqQuestions(parsed))
				if (!visible.includes(question.replace(/\s+/g, ' ').trim().toLowerCase()))
					report(at, 'faq-visible', `FAQ question is not visible on the page: "${question}"`);
		}

		const levels = page.headings.map((heading) => heading.level);
		const h1 = levels.filter((level) => level === 1).length;
		if (h1 !== 1) report(at, 'outline', `${h1} <h1>; a page has exactly one`);
		if (levels.length && levels[0] !== 1)
			report(at, 'outline', `the first heading is <h${levels[0]}>, not <h1>`);
		for (let index = 1; index < levels.length; index++)
			if (levels[index] > levels[index - 1] + 1)
				report(
					at,
					'outline',
					`<h${levels[index]}> "${page.headings[index].text}" skips a level after <h${levels[index - 1]}>`
				);
		for (const heading of page.headings)
			if (!heading.text) report(at, 'outline', `an empty <h${heading.level}>`);

		for (const image of page.images) {
			const label = image.attrs.src ?? '(no src)';
			if (image.attrs.alt === undefined)
				report(at, 'image-alt', `<img src="${label}"> has no alt (use alt="" when decorative)`);
			if (
				!(image.attrs.width && image.attrs.height) &&
				!/aspect-ratio/.test(image.attrs.style ?? '')
			)
				report(
					at,
					'image-dimensions',
					`<img src="${label}"> has no width and height: it shifts the layout (CLS)`
				);
		}

		const alternates = new Map(
			page.alternates.map((alternate) => [alternate.hreflang, alternate.href])
		);
		if (page.alternates.length) {
			const own = page.alternates.find(
				(alternate) => alternate.href === page.url && alternate.hreflang !== 'x-default'
			);
			if (!own) report(at, 'hreflang', 'the hreflang set does not include the page itself');
			if (!alternates.has('x-default')) report(at, 'hreflang', 'the hreflang set has no x-default');
			for (const [hreflang, href] of alternates) {
				if (hreflang === 'x-default') continue;
				const target = href.startsWith(`${config.origin}/`)
					? byPath.get(sitePathOf(href, page.base))
					: undefined;
				if (!target)
					report(
						at,
						'hreflang',
						`hreflang ${hreflang} points at ${href}, which is not a page of the build`
					);
				else if (
					own &&
					!target.alternates.some(
						(back) => back.href === page.url && back.hreflang === own.hreflang
					)
				)
					report(
						at,
						'hreflang',
						`${target.path} does not link back to ${page.url} (hreflang must be reciprocal)`
					);
			}
		}

		const budget = pageBudget(config, page, root, files);
		for (const missing of budget.missing)
			report(at, 'asset', `the page loads ${missing}, which is not in the build`);
		if (budget.requests > gate.budget.max_requests)
			report(
				at,
				'budget-requests',
				`${budget.requests} requests on load, budget ${gate.budget.max_requests}`
			);
		if (budget.thirdParty.length > gate.budget.max_third_party_requests)
			report(
				at,
				'budget-third-party',
				`${budget.thirdParty.length} third-party requests (${budget.thirdParty.join(', ')}), budget ${gate.budget.max_third_party_requests}`
			);
		if (budget.weight > gate.budget.max_weight_bytes)
			report(
				at,
				'budget-weight',
				`${budget.weight} bytes on load, budget ${gate.budget.max_weight_bytes}`
			);
		if (budget.htmlGzip > gate.budget.max_html_gzip_bytes)
			report(
				at,
				'budget-html',
				`${budget.htmlGzip} gzip bytes of HTML, budget ${gate.budget.max_html_gzip_bytes}`
			);
	}

	const inbound = new Map(indexable.map((page) => [page.path, 0]));
	for (const page of pages) {
		if (page.excluded) continue;
		for (const link of page.links) {
			const resolved = resolveLink(page, link.href, config);
			if (resolved === null) continue;
			const file = fileForPath(files, resolved.path);
			if (file === null) {
				report(
					page.path,
					'broken-link',
					`link to ${link.href} ("${link.text}") has no target in the build`
				);
				continue;
			}
			const target =
				byPath.get(resolved.path) ?? pages.find((candidate) => candidate.file === file);
			if (resolved.fragment && target && !target.ids.has(resolved.fragment))
				report(
					page.path,
					'broken-anchor',
					`link to ${link.href} names #${resolved.fragment}, which ${target.path} does not have`
				);
			if (target && target !== page && page.indexable && inbound.has(target.path))
				inbound.set(target.path, inbound.get(target.path) + 1);
		}
	}
	for (const [sitePath, count] of inbound)
		if (sitePath !== '/' && count === 0)
			report(sitePath, 'orphan', 'no other indexable page links here');

	const duplicates = (key, rule) => {
		const seen = new Map();
		for (const page of indexable) {
			const value = page[key];
			if (!value) continue;
			if (seen.has(value)) report(page.path, rule, `same ${key} as ${seen.get(value)}: "${value}"`);
			else seen.set(value, page.path);
		}
	};
	duplicates('title', 'duplicate-title');
	duplicates('description', 'duplicate-description');

	const generated = {
		'sitemap.xml': buildSitemap(pages),
		'sitemap-images.xml': buildImageSitemap(config, pages),
		'robots.txt': buildRobots(config),
		'llms.txt': buildLlmsTxt(config, pages)
	};
	for (const [file, expected] of Object.entries(generated)) {
		if (!files.has(file))
			report(
				`/${file}`,
				'generated',
				`${file} is missing; run the site-seo generate step after the build`
			);
		else if (fs.readFileSync(path.join(root, file), 'utf8') !== expected)
			report(
				`/${file}`,
				'generated',
				`${file} is out of sync with the pages; regenerate it after the last page change`
			);
	}
	const texts = llmsFullLocales(config, pages).map(llmsFullFile);
	for (const file of [...texts, `${config.indexnow.key}.txt`])
		if (!files.has(file))
			report(
				`/${file}`,
				'generated',
				`${file} is missing; run the site-seo generate step after the build`
			);
	return findings;
}
