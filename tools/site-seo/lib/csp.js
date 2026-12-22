// tools/site-seo/lib/csp.js

/**
 * ==============================================================================
 * MODULE: Content-Security-Policy in a Meta Tag
 * DESCRIPTION:
 * GitHub Pages sends no custom header, so the only CSP the site can have is a
 * `<meta http-equiv="Content-Security-Policy">`. This module builds it from the
 * config and injects it into prerendered pages with a SHA-256 hash for every
 * inline script, since a static page cannot carry a per-response nonce.
 *
 * FEATURES & RATIONALE:
 * 1. Directives a meta policy ignores (frame-ancestors, report-uri, report-to,
 *    sandbox) are refused: writing them would claim a protection the site
 *    does not have.
 * 2. Inline event-handler attributes (`onclick=`) cannot be allowed by a hash
 *    without 'unsafe-hashes'; a page that has one stops the injection.
 * 3. The meta goes right after `<meta charset>` so it governs every script and
 *    style that follows it; a page with a CSP already is refused, not doubled.
 * ==============================================================================
 */

import { createHash } from 'node:crypto';
import { escapeHtml, findAll, parseHtml } from './html.js';
import { statisticsEndpoint } from './statistics.js';

const META_IGNORED = new Set(['frame-ancestors', 'report-uri', 'report-to', 'sandbox']);

/**
 * The SHA-256 source expression of an inline script or style.
 * @param {string} text The exact element content.
 * @returns {string} `'sha256-…'`.
 */
export function hashSource(text) {
	return `'sha256-${createHash('sha256').update(text, 'utf8').digest('base64')}'`;
}

/**
 * Builds the policy text.
 * @param {Readonly<object>} config The validated configuration.
 * @param {{scriptHashes?: string[]}} [extra] Hash sources added to script-src.
 * @returns {string} The policy.
 */
export function buildCsp(config, { scriptHashes = [] } = {}) {
	const parts = [];
	const endpoint = statisticsEndpoint(config);
	const added = {
		'script-src': scriptHashes,
		'connect-src': endpoint === null ? [] : [new URL(endpoint).origin]
	};
	for (const [directive, sources] of Object.entries(config.csp)) {
		if (META_IGNORED.has(directive))
			throw new Error(`site-seo CSP: ${directive} has no effect in a meta policy`);
		const list = [...sources, ...(added[directive] ?? [])];
		parts.push(list.length ? `${directive} ${[...new Set(list)].join(' ')}` : directive);
	}
	return parts.join('; ');
}

/**
 * Adds the CSP meta to one prerendered page.
 * @param {Readonly<object>} config The validated configuration.
 * @param {string} html The page source.
 * @returns {string} The page with its policy.
 * @throws {Error} On an existing policy, an inline handler or no `<head>`.
 */
export function injectCsp(config, html) {
	const tree = parseHtml(html);
	if (
		findAll(
			tree,
			(node) =>
				node.tag === 'meta' &&
				(node.attrs['http-equiv'] ?? '').toLowerCase() === 'content-security-policy'
		).length
	)
		throw new Error('site-seo CSP: the page already has a Content-Security-Policy meta');
	const handler = findAll(tree, (node) =>
		Object.keys(node.attrs).some((name) => /^on[a-z]+$/.test(name))
	)[0];
	if (handler)
		throw new Error(
			`site-seo CSP: <${handler.tag}> has an inline event handler, which the policy would block`
		);
	const hashes = findAll(
		tree,
		(node) =>
			node.tag === 'script' &&
			node.attrs.src === undefined &&
			!/json|template/i.test(node.attrs.type ?? '')
	).map((node) => hashSource(node.children.map((child) => child.text).join('')));
	const meta = `<meta http-equiv="Content-Security-Policy" content="${escapeHtml(buildCsp(config, { scriptHashes: hashes }))}">`;
	const charset = /<meta\s+charset=["']?[\w-]+["']?\s*\/?>/i.exec(html);
	if (charset)
		return (
			html.slice(0, charset.index + charset[0].length) +
			meta +
			html.slice(charset.index + charset[0].length)
		);
	const head = /<head(\s[^>]*)?>/i.exec(html);
	if (!head) throw new Error('site-seo CSP: the page has no <head>');
	return (
		html.slice(0, head.index + head[0].length) + meta + html.slice(head.index + head[0].length)
	);
}
