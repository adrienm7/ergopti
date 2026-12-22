// tools/site-seo/lib/indexnow.js

/**
 * ==============================================================================
 * MODULE: IndexNow Submission
 * DESCRIPTION:
 * Tells IndexNow engines (Bing, which feeds Copilot and ChatGPT search, Yandex,
 * Seznam, Naver, Yep, Amazon) which URLs a production deploy added or changed.
 * The URL list is the difference between the previously published sitemap and
 * the new one, so an unchanged deploy submits nothing.
 *
 * FEATURES & RATIONALE:
 * 1. The key file `<key>.txt` is published by the build (the key is public by
 *    design: it proves the host, it is not a secret).
 * 2. A URL is submitted when it is new or its lastmod changed; with no
 *    previous sitemap, every URL is.
 * 3. Any answer other than 200 or 202 is an error: a refused key or a
 *    malformed list must turn the deploy job red, not pass unnoticed.
 * ==============================================================================
 */

import { parseSitemap } from './sitemap.js';

/**
 * The URLs to submit after a deploy.
 * @param {string | null} previous The previously published sitemap.xml, or null.
 * @param {string} current The new sitemap.xml.
 * @returns {string[]} New or changed URLs, sorted.
 */
export function changedUrls(previous, current) {
	const before = previous === null ? new Map() : parseSitemap(previous);
	const after = parseSitemap(current);
	const out = [];
	for (const [url, lastmod] of after)
		if (!before.has(url) || before.get(url) !== lastmod) out.push(url);
	return out.sort();
}

/**
 * The IndexNow request body.
 * @param {Readonly<object>} config The validated configuration.
 * @param {string[]} urls Absolute URLs on the configured origin.
 * @returns {{host: string, key: string, keyLocation: string, urlList: string[]}} The body.
 */
export function indexNowPayload(config, urls) {
	const host = new URL(config.origin).host;
	for (const url of urls)
		if (new URL(url).host !== host) throw new Error(`site-seo IndexNow: ${url} is not on ${host}`);
	if (urls.length > config.indexnow.max_urls)
		throw new Error(
			`site-seo IndexNow: ${urls.length} URLs is over indexnow.max_urls (${config.indexnow.max_urls})`
		);
	return {
		host,
		key: config.indexnow.key,
		keyLocation: `${config.origin}/${config.indexnow.key}.txt`,
		urlList: urls
	};
}

/**
 * Submits URLs to IndexNow.
 * @param {Readonly<object>} config The validated configuration.
 * @param {string[]} urls Absolute URLs.
 * @param {{fetchImpl?: typeof fetch}} [options] The fetch port (tests inject one).
 * @returns {Promise<number>} The HTTP status (200 or 202).
 * @throws {Error} On any other status.
 */
export async function submitIndexNow(config, urls, { fetchImpl = fetch } = {}) {
	if (urls.length === 0) return 200;
	const response = await fetchImpl(config.indexnow.endpoint, {
		method: 'POST',
		headers: { 'content-type': 'application/json; charset=utf-8' },
		body: JSON.stringify(indexNowPayload(config, urls))
	});
	if (response.status !== 200 && response.status !== 202)
		throw new Error(`site-seo IndexNow: ${config.indexnow.endpoint} answered ${response.status}`);
	return response.status;
}
