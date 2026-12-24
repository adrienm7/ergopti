// tools/site-seo/lib/head.js

/**
 * ==============================================================================
 * MODULE: Page Head Builder
 * DESCRIPTION:
 * Builds every SEO tag of one page's `<head>` from one description of the page:
 * title, description, canonical, hreflang alternates with x-default, robots,
 * Open Graph, Twitter card, verification tokens and JSON-LD. Framework
 * agnostic: it returns an HTML string a Svelte `{@html}` in `<svelte:head>`, a
 * template engine or a post-processor can insert, and `headTagList` returns the
 * same tags as data.
 *
 * FEATURES & RATIONALE:
 * 1. The canonical and og:url are the page's own absolute URL in its own
 *    language, never another language's (Google ignores cross-language ones).
 * 2. hreflang lists every existing translation, the page itself included, so
 *    the set is reciprocal when every version is built from the same data.
 * 3. og:image defaults to the share image the post-build step generates for
 *    the page (`shareImagePath`), so no page ships without one.
 * ==============================================================================
 */

import { absoluteUrl, localeOf, localisedPath } from './config.js';
import { escapeHtml } from './html.js';
import { graph, serializeJsonLd } from './jsonld.js';

/**
 * The site path of a page's generated share image.
 * @param {Readonly<object>} config The validated configuration.
 * @param {string} sitePath The page path.
 * @returns {string} `/<directory>/<slug>.png`.
 */
export function shareImagePath(config, sitePath) {
	const slug =
		sitePath
			.replace(/^\/+|\/+$/g, '')
			.replace(/[^a-zA-Z0-9]+/g, '-')
			.toLowerCase() || 'home';
	return `/${config.share_image.directory}/${slug}.png`;
}

/**
 * The SEO tags of one page, as data.
 * @param {Readonly<object>} config The validated configuration.
 * @param {{path: string, title: string, description: string,
 *   translations?: string[], image?: string, imageAlt?: string,
 *   imageSize?: {width: number, height: number, type: string},
 *   type?: 'website' | 'article', modified?: string, noindex?: boolean,
 *   jsonld?: Array<object>}} page The page; `translations` lists the locale
 *   codes the page exists in (its own included), `jsonld` its schema.org nodes.
 * @returns {Array<{tag: string, attrs?: Record<string, string>, text?: string}>} The tags.
 */
export function headTagList(config, page) {
	for (const key of ['path', 'title', 'description'])
		if (typeof page[key] !== 'string' || page[key].trim() === '')
			throw new Error(`site-seo head: page ${key} is required`);
	if (!page.path.startsWith('/'))
		throw new Error(`site-seo head: "${page.path}" must start with /`);
	const { locale, neutral } = localeOf(config, page.path);
	const url = absoluteUrl(config, page.path);
	const translations = page.translations ?? [locale.code];
	if (!translations.includes(locale.code))
		throw new Error(`site-seo head: translations of ${page.path} must include ${locale.code}`);
	const image = absoluteUrl(config, page.image ?? shareImagePath(config, page.path));
	const tags = [
		{ tag: 'title', text: page.title },
		{ tag: 'meta', attrs: { name: 'description', content: page.description } },
		{ tag: 'link', attrs: { rel: 'canonical', href: url } }
	];
	if (page.noindex)
		tags.push({ tag: 'meta', attrs: { name: 'robots', content: 'noindex, follow' } });
	else
		tags.push({
			tag: 'meta',
			attrs: { name: 'robots', content: 'index, follow, max-image-preview:large' }
		});
	if (translations.length > 1) {
		for (const code of translations) {
			const target = config.locales.find((entry) => entry.code === code);
			if (!target) throw new Error(`site-seo head: unknown locale ${code}`);
			tags.push({
				tag: 'link',
				attrs: {
					rel: 'alternate',
					hreflang: target.hreflang,
					href: absoluteUrl(config, localisedPath(target, neutral))
				}
			});
		}
		const fallback = config.locales.find((entry) => entry.code === config.x_default_locale);
		if (translations.includes(fallback.code))
			tags.push({
				tag: 'link',
				attrs: {
					rel: 'alternate',
					hreflang: 'x-default',
					href: absoluteUrl(config, localisedPath(fallback, neutral))
				}
			});
	}
	const og = {
		'og:type': page.type ?? 'website',
		'og:site_name': config.site_name,
		'og:title': page.title,
		'og:description': page.description,
		'og:url': url,
		'og:locale': locale.og_locale,
		'og:image': image,
		'og:image:alt': page.imageAlt ?? page.title
	};
	const { width, height, type } = page.image
		? (page.imageSize ?? {})
		: { ...config.share_image, type: 'image/png' };
	if (width && height && type)
		Object.assign(og, {
			'og:image:width': String(width),
			'og:image:height': String(height),
			'og:image:type': type
		});
	for (const code of translations) {
		const other = config.locales.find((entry) => entry.code === code);
		if (other && other.code !== locale.code)
			og[`og:locale:alternate#${other.code}`] = other.og_locale;
	}
	if (page.modified) og['article:modified_time'] = page.modified;
	for (const [property, content] of Object.entries(og))
		tags.push({ tag: 'meta', attrs: { property: property.replace(/#.*$/, ''), content } });
	tags.push({ tag: 'meta', attrs: { name: 'twitter:card', content: 'summary_large_image' } });
	if (config.twitter_site)
		tags.push({ tag: 'meta', attrs: { name: 'twitter:site', content: config.twitter_site } });
	const verification = {
		google: 'google-site-verification',
		bing: 'msvalidate.01',
		yandex: 'yandex-verification'
	};
	for (const [engine, name] of Object.entries(verification))
		if (config.verification[engine])
			tags.push({ tag: 'meta', attrs: { name, content: config.verification[engine] } });
	tags.push({
		tag: 'link',
		attrs: {
			rel: 'alternate',
			type: 'text/plain',
			title: `${config.site_name} for LLMs`,
			href: absoluteUrl(config, '/llms.txt')
		}
	});
	if (page.jsonld?.length)
		tags.push({
			tag: 'script',
			attrs: { type: 'application/ld+json' },
			text: serializeJsonLd(graph(page.jsonld))
		});
	return tags;
}

/**
 * The SEO tags of one page, as HTML.
 * @param {Readonly<object>} config The validated configuration.
 * @param {object} page See headTagList.
 * @returns {string} The tags, one per line.
 */
export function headTags(config, page) {
	return headTagList(config, page)
		.map(({ tag, attrs = {}, text }) => {
			const attributes = Object.entries(attrs)
				.map(([name, value]) => ` ${name}="${escapeHtml(value)}"`)
				.join('');
			if (tag === 'meta' || tag === 'link') return `<${tag}${attributes} />`;
			const body = tag === 'script' ? text : escapeHtml(text);
			return `<${tag}${attributes}>${body}</${tag}>`;
		})
		.join('\n');
}
