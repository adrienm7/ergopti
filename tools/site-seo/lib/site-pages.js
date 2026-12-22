// tools/site-seo/lib/site-pages.js

/**
 * ==============================================================================
 * MODULE: Prerendered Site Reader
 * DESCRIPTION:
 * Turns a build output folder into page records: URL path, head metadata,
 * headings, links, images, element ids and reading text. The generators
 * (sitemap, llms.txt, share images) and the gate all start from these records,
 * so they describe the pages that are actually published, not a list kept by
 * hand next to them.
 *
 * FEATURES & RATIONALE:
 * 1. URL mapping follows GitHub Pages: `index.html` is `/`, `a/index.html` is
 *    `/a/`, `a.html` is `/a`.
 * 2. A page is indexable unless it says noindex, refreshes elsewhere (a legacy
 *    redirect), canonicalises to another URL or is an excluded path (404).
 * 3. A build for a sub-path (`/dev/`) passes its base, which is removed from
 *    every link before it is resolved, so the same reader serves both builds.
 * ==============================================================================
 */

import fs from 'node:fs';
import path from 'node:path';
import { absoluteUrl } from './config.js';
import { findAll, findFirst, parseHtml, textContent } from './html.js';

/**
 * Lists the files of a folder recursively.
 * @param {string} root The folder.
 * @returns {string[]} Paths relative to root, with forward slashes, sorted.
 */
export function listFiles(root) {
	const out = [];
	const walk = (dir) => {
		for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
			const full = path.join(dir, entry.name);
			if (entry.isDirectory()) walk(full);
			else out.push(path.relative(root, full).split(path.sep).join('/'));
		}
	};
	walk(root);
	return out.sort();
}

/**
 * The URL path GitHub Pages serves an HTML file at.
 * @param {string} relative The file path relative to the output root.
 * @returns {string} The site path.
 */
export function urlPathOf(relative) {
	if (relative === 'index.html') return '/';
	if (relative.endsWith('/index.html')) return `/${relative.slice(0, -'index.html'.length)}`;
	return `/${relative.replace(/\.html$/, '')}`;
}

/**
 * Resolves a site path to the output file GitHub Pages would serve, or null.
 * @param {Set<string>} files The output's relative file paths.
 * @param {string} sitePath A decoded site path without query or fragment.
 * @returns {string | null} The relative file path.
 */
export function fileForPath(files, sitePath) {
	const bare = sitePath.replace(/^\/+/, '');
	const candidates =
		bare === ''
			? ['index.html']
			: bare.endsWith('/')
				? [`${bare}index.html`]
				: [bare, `${bare}.html`, `${bare}/index.html`];
	return candidates.find((candidate) => files.has(candidate)) ?? null;
}

function metaContent(head, selector) {
	const [key, value] = selector;
	const element = findAll(
		head,
		(node) => node.tag === 'meta' && (node.attrs[key] ?? '').toLowerCase() === value
	)[0];
	return element ? (element.attrs.content ?? '') : null;
}

/**
 * Whether a site path is outside the pages the gate and the sitemaps cover:
 * an exact excluded path, or below an excluded entry that ends with "/" (the
 * app's web views published under /ergopti_plus/ are app resources, not
 * site pages).
 * @param {Readonly<object>} config The validated configuration.
 * @param {string} sitePath A site path.
 * @returns {boolean} True when excluded.
 */
export function isExcludedPath(config, sitePath) {
	return config.gate.excluded_paths.some((entry) =>
		entry.endsWith('/') ? sitePath.startsWith(entry) : sitePath === entry
	);
}

/**
 * Reads one prerendered page.
 * @param {Readonly<object>} config The validated configuration.
 * @param {string} root The output folder.
 * @param {string} relative The page file, relative to root.
 * @param {{base?: string}} [options] The build's base path ("" or "/dev").
 * @returns {object} The page record.
 */
export function readPage(config, root, relative, { base = '' } = {}) {
	const source = fs.readFileSync(path.join(root, relative), 'utf8');
	const tree = parseHtml(source);
	const html = findFirst(tree, 'html');
	const head = findFirst(tree, 'head') ?? tree;
	const body = findFirst(tree, 'body') ?? tree;
	const sitePath = urlPathOf(relative);
	const titleElement = findFirst(head, 'title');
	const canonicalElement = findAll(
		head,
		(node) => node.tag === 'link' && (node.attrs.rel ?? '').toLowerCase() === 'canonical'
	)[0];
	const robots = (metaContent(head, ['name', 'robots']) ?? '').toLowerCase();
	const refresh = metaContent(tree, ['http-equiv', 'refresh']);
	const canonical = canonicalElement ? (canonicalElement.attrs.href ?? '') : null;
	const ownUrl = absoluteUrl(config, sitePath);
	const excluded = isExcludedPath(config, sitePath);
	const jsonld = findAll(
		tree,
		(node) =>
			node.tag === 'script' && (node.attrs.type ?? '').toLowerCase() === 'application/ld+json'
	).map((node) => textContent(node));
	const scope = findFirst(body, 'main') ?? body;
	const links = findAll(
		body,
		(node) => node.tag === 'a' && typeof node.attrs.href === 'string'
	).map((node) => ({
		href: node.attrs.href,
		text: textContent(node)
	}));
	const images = findAll(body, (node) => node.tag === 'img').map((node) => ({ attrs: node.attrs }));
	const headings = findAll(body, (node) => /^h[1-6]$/.test(node.tag)).map((node) => ({
		level: Number(node.tag[1]),
		text: textContent(node),
		id: node.attrs.id ?? null
	}));
	const ids = new Set(
		findAll(tree, (node) => typeof node.attrs.id === 'string').map((node) => node.attrs.id)
	);
	for (const node of findAll(
		tree,
		(element) => element.tag === 'a' && typeof element.attrs.name === 'string'
	))
		ids.add(node.attrs.name);
	const alternates = findAll(
		head,
		(node) =>
			node.tag === 'link' &&
			(node.attrs.rel ?? '').toLowerCase() === 'alternate' &&
			typeof node.attrs.hreflang === 'string'
	).map((node) => ({ hreflang: node.attrs.hreflang, href: node.attrs.href ?? '' }));
	return {
		file: relative,
		path: sitePath,
		url: ownUrl,
		base,
		source,
		tree,
		scope,
		lang: html?.attrs.lang ?? null,
		title: titleElement ? textContent(titleElement) : null,
		description: metaContent(head, ['name', 'description']),
		canonical,
		robots,
		refresh,
		og: {
			title: metaContent(head, ['property', 'og:title']),
			description: metaContent(head, ['property', 'og:description']),
			image: metaContent(head, ['property', 'og:image']),
			url: metaContent(head, ['property', 'og:url'])
		},
		twitterCard: metaContent(head, ['name', 'twitter:card']),
		modified: metaContent(head, ['property', 'article:modified_time']),
		alternates,
		jsonld,
		links,
		images,
		headings,
		ids,
		text: textContent(scope, { visibleOnly: true }),
		excluded,
		indexable:
			!excluded &&
			!robots.includes('noindex') &&
			refresh === null &&
			(canonical === null || canonical === ownUrl)
	};
}

/**
 * Reads every HTML page of a build output.
 * @param {Readonly<object>} config The validated configuration.
 * @param {string} root The output folder.
 * @param {{base?: string}} [options] The build's base path.
 * @returns {{files: Set<string>, pages: Array<object>}} The output's files and its pages, sorted by path.
 */
export function readSite(config, root, options = {}) {
	if (!fs.existsSync(root) || !fs.statSync(root).isDirectory())
		throw new Error(`site-seo: output folder ${root} does not exist`);
	const files = listFiles(root);
	const pages = files
		.filter((file) => file.endsWith('.html'))
		.map((file) => readPage(config, root, file, options));
	pages.sort((a, b) => (a.path < b.path ? -1 : a.path > b.path ? 1 : 0));
	return { files: new Set(files), pages };
}

/**
 * Resolves a link of a page to a site path, or null for an external or
 * non-navigational link.
 * @param {object} page A page record.
 * @param {string} href The raw href.
 * @param {Readonly<object>} config The validated configuration.
 * @returns {{path: string, fragment: string} | null} The decoded site path and fragment.
 */
export function resolveLink(page, href, config) {
	if (/^(mailto|tel|javascript|data|blob):/i.test(href)) return null;
	let url;
	try {
		url = new URL(href, `${config.origin}${page.base}${page.path}`);
	} catch {
		return { path: href, fragment: '' };
	}
	if (url.origin !== config.origin) return null;
	let sitePath = decodeURIComponent(url.pathname);
	if (page.base) {
		if (sitePath !== page.base && !sitePath.startsWith(`${page.base}/`)) return null;
		sitePath = sitePath.slice(page.base.length) || '/';
	}
	return { path: sitePath, fragment: decodeURIComponent(url.hash.replace(/^#/, '')) };
}
