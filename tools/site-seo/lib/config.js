// tools/site-seo/lib/config.js

/**
 * ==============================================================================
 * MODULE: SEO Configuration
 * DESCRIPTION:
 * Validates the single source of SEO settings (seo.config.json): origin,
 * locales, verification tokens, crawler policy, share-image style, gate
 * thresholds and the Content-Security-Policy. Every generator and the gate take
 * the validated object, so a missing or malformed value stops the build instead
 * of publishing a page with a wrong canonical or an empty robots.txt.
 * The file names a product as {product.field} (manifest/products.json) and a
 * published folder by its {path id} (gate.excluded_public, the public map of
 * manifest/paths.json); both are filled before validation, so a rename or a
 * move never leaves a stale name here.
 * ==============================================================================
 */

import fs from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

/** The canonical config file next to this library. */
export const CONFIG_PATH = path.resolve(
	path.dirname(fileURLToPath(import.meta.url)),
	'../seo.config.json'
);

function fail(message) {
	throw new Error(`site-seo config: ${message}`);
}

function requireString(value, name) {
	if (typeof value !== 'string' || value.trim() === '') fail(`${name} must be a non-empty string`);
}

function requireNullableString(value, name) {
	if (value !== null) requireString(value, name);
}

function requireStringList(value, name) {
	if (!Array.isArray(value) || value.some((item) => typeof item !== 'string' || item === ''))
		fail(`${name} must be a list of non-empty strings`);
}

function requirePositiveInteger(value, name) {
	if (!Number.isSafeInteger(value) || value <= 0) fail(`${name} must be a positive integer`);
}

/** A product field in a configuration text, as release_media of the paths manifest writes it. */
const PRODUCT_FIELD = /\{(\w+)\.(\w+)\}/g;

/** Copies a JSON value with every product field of its strings filled. */
function fillProductFields(value, products) {
	if (typeof value === 'string')
		return value.replace(PRODUCT_FIELD, (placeholder, product, field) => {
			const name = products.products?.[product]?.current?.[field];
			if (typeof name !== 'string' || name === '') fail(`${placeholder} names no product field`);
			return name;
		});
	if (Array.isArray(value)) return value.map((item) => fillProductFields(item, products));
	if (value && typeof value === 'object')
		return Object.fromEntries(
			Object.entries(value).map(([key, item]) => [key, fillProductFields(item, products)])
		);
	return value;
}

/** Fills the product fields, and turns gate.excluded_public into excluded paths. */
function fillConfig(config, { products, paths }) {
	const { excluded_public: folders, ...gate } = config.gate ?? {};
	requireStringList(folders, 'gate.excluded_public');
	requireStringList(gate.excluded_paths, 'gate.excluded_paths');
	const served = folders.map((folder) => {
		const entry = paths.public.find((candidate) => folder === `{${candidate.from}}`);
		if (!entry) fail(`the public map publishes no ${folder}`);
		return `/${entry.url}/`;
	});
	return fillProductFields(
		{ ...config, gate: { ...gate, excluded_paths: [...gate.excluded_paths, ...served] } },
		products
	);
}

/**
 * Validates a parsed SEO configuration and returns it frozen.
 * @param {object} source The parsed seo.config.json, or a configuration already filled.
 * @param {{products: object, paths: object}} [manifests] The parsed manifest/products.json and
 *   manifest/paths.json, which fill the names; required for the file as written.
 * @returns {Readonly<object>} The configuration, names filled, deeply frozen.
 * @throws {Error} On the first invalid, missing or unfilled value.
 */
export function validateConfig(source, manifests) {
	if (!source || typeof source !== 'object') fail('must be an object');
	const config = manifests ? fillConfig(source, manifests) : source;
	const unfilled = JSON.stringify(config).match(PRODUCT_FIELD);
	if (unfilled) fail(`unfilled ${unfilled[0]}; pass the manifests`);
	if (config.gate?.excluded_public) fail('gate.excluded_public needs the manifests');
	if (config.schema_version !== 1) fail('schema_version must be 1');
	requireString(config.origin, 'origin');
	if (!/^https:\/\/[a-z0-9.-]+$/.test(config.origin))
		fail('origin must be https://host with no path or slash');
	for (const key of [
		'site_name',
		'tagline',
		'summary',
		'default_locale',
		'x_default_locale',
		'repository',
		'license_url'
	])
		requireString(config[key], key);
	if (!Array.isArray(config.locales) || config.locales.length === 0)
		fail('locales must be a non-empty list');
	const codes = new Set();
	const prefixes = new Set();
	for (const locale of config.locales) {
		requireString(locale.code, 'locales[].code');
		requireString(locale.hreflang, 'locales[].hreflang');
		requireString(locale.og_locale, 'locales[].og_locale');
		if (typeof locale.prefix !== 'string' || !/^(|\/[a-z]{2}(-[a-z]{2})?)$/.test(locale.prefix))
			fail(`locales[${locale.code}].prefix must be "" or "/xx"`);
		if (codes.has(locale.code) || prefixes.has(locale.prefix))
			fail(`duplicate locale ${locale.code}`);
		codes.add(locale.code);
		prefixes.add(locale.prefix);
	}
	if (!codes.has(config.default_locale)) fail('default_locale must be one of locales');
	if (!codes.has(config.x_default_locale)) fail('x_default_locale must be one of locales');
	if (config.locales.find((locale) => locale.code === config.default_locale).prefix !== '')
		fail('the default locale must have the empty prefix');
	for (const key of ['author', 'organization']) {
		requireString(config[key]?.name, `${key}.name`);
		requireString(config[key]?.url, `${key}.url`);
		requireStringList(config[key]?.same_as, `${key}.same_as`);
	}
	requireString(config.organization.logo, 'organization.logo');
	requireNullableString(config.twitter_site, 'twitter_site');
	for (const engine of ['google', 'bing', 'yandex'])
		requireNullableString(config.verification?.[engine], `verification.${engine}`);
	const key = config.indexnow?.key;
	if (typeof key !== 'string' || !/^[a-zA-Z0-9-]{8,128}$/.test(key))
		fail('indexnow.key must be 8-128 letters, digits or dashes');
	requireString(config.indexnow.endpoint, 'indexnow.endpoint');
	requirePositiveInteger(config.indexnow.max_urls, 'indexnow.max_urls');
	// Empty until the counter's account exists; then its code, the account's subdomain.
	if (!/^[a-z0-9-]{0,63}$/.test(config.statistics?.goatcounter_code ?? '?'))
		fail('statistics.goatcounter_code must be a GoatCounter code, or empty');
	const image = config.share_image;
	requireString(image?.directory, 'share_image.directory');
	requirePositiveInteger(image.width, 'share_image.width');
	requirePositiveInteger(image.height, 'share_image.height');
	for (const colour of ['background', 'accent', 'foreground'])
		if (!/^#[0-9a-f]{6}$/i.test(image[colour])) fail(`share_image.${colour} must be #rrggbb`);
	if (!Array.isArray(config.crawlers) || config.crawlers.length === 0)
		fail('crawlers must be a non-empty list');
	const agents = new Set();
	for (const crawler of config.crawlers) {
		requireString(crawler.agent, 'crawlers[].agent');
		requireString(crawler.purpose, 'crawlers[].purpose');
		if (agents.has(crawler.agent.toLowerCase())) fail(`duplicate crawler ${crawler.agent}`);
		agents.add(crawler.agent.toLowerCase());
	}
	requireStringList(config.robots_disallow, 'robots_disallow');
	if (!Array.isArray(config.llms?.sections)) fail('llms.sections must be a list');
	for (const section of config.llms.sections) {
		requireString(section.title, 'llms.sections[].title');
		requireStringList(section.prefixes, `llms.sections[${section.title}].prefixes`);
	}
	requireString(config.llms.other_section, 'llms.other_section');
	requirePositiveInteger(config.llms.full_max_bytes, 'llms.full_max_bytes');
	for (const key of ['full_leaves_out', 'full_once'])
		if (config.llms[key] !== undefined) requireStringList(config.llms[key], `llms.${key}`);
	const gate = config.gate;
	for (const key of ['title_min', 'title_max', 'description_min', 'description_max'])
		requirePositiveInteger(gate?.[key], `gate.${key}`);
	if (gate.title_min >= gate.title_max || gate.description_min >= gate.description_max)
		fail('gate minimums must be below maximums');
	requireStringList(gate.excluded_paths, 'gate.excluded_paths');
	for (const key of [
		'max_requests',
		'max_third_party_requests',
		'max_weight_bytes',
		'max_html_gzip_bytes'
	])
		if (!Number.isSafeInteger(gate.budget?.[key]) || gate.budget[key] < 0)
			fail(`gate.budget.${key} must be an integer ≥ 0`);
	const browser = gate.browser;
	for (const key of ['latency_ms', 'download_kbps', 'upload_kbps', 'cpu_slowdown', 'settle_ms'])
		requirePositiveInteger(browser?.profile?.[key], `gate.browser.profile.${key}`);
	for (const key of [
		'fcp_target_ms',
		'fcp_max_ms',
		'lcp_target_ms',
		'lcp_max_ms',
		'cls_max',
		'tbt_max_ms'
	])
		if (typeof browser[key] !== 'number' || !(browser[key] >= 0))
			fail(`gate.browser.${key} must be a number ≥ 0`);
	if (browser.fcp_target_ms > browser.fcp_max_ms || browser.lcp_target_ms > browser.lcp_max_ms)
		fail('gate.browser targets must not exceed their limits');
	if (!config.csp || typeof config.csp !== 'object') fail('csp must be an object');
	for (const [directive, sources] of Object.entries(config.csp)) {
		if (!/^[a-z-]+$/.test(directive)) fail(`csp directive "${directive}" is invalid`);
		if (!Array.isArray(sources)) fail(`csp.${directive} must be a list`);
		if (['frame-ancestors', 'report-uri', 'report-to', 'sandbox'].includes(directive))
			fail(`csp.${directive} has no effect in a meta policy`);
		if (sources.includes("'unsafe-eval'")) fail(`csp.${directive} must not allow 'unsafe-eval'`);
	}
	return deepFreeze(structuredClone(config));
}

function deepFreeze(value) {
	if (value && typeof value === 'object') {
		for (const child of Object.values(value)) deepFreeze(child);
		Object.freeze(value);
	}
	return value;
}

/**
 * Reads and validates a configuration file.
 * @param {string} [file] Path of the JSON file; the canonical one by default.
 * @returns {Readonly<object>} The validated configuration.
 */
export function loadConfig(file = CONFIG_PATH) {
	// Loaded here, not at the top: a page may import this module for its pure functions.
	const require = createRequire(import.meta.url);
	return validateConfig(JSON.parse(fs.readFileSync(file)), {
		products: require('../../lib/product/products.cjs').manifest,
		paths: require('../../lib/repo-paths.cjs').manifest
	});
}

/**
 * The absolute URL of a site path.
 * @param {Readonly<object>} config The validated configuration.
 * @param {string} sitePath A path starting with "/".
 * @returns {string} The absolute URL on the configured origin.
 */
export function absoluteUrl(config, sitePath) {
	if (/^https?:\/\//.test(sitePath)) return sitePath;
	if (!sitePath.startsWith('/')) throw new Error(`site-seo: "${sitePath}" is not a site path`);
	return config.origin + sitePath;
}

/**
 * Splits a site path into its locale and the locale-neutral path.
 * @param {Readonly<object>} config The validated configuration.
 * @param {string} sitePath A path starting with "/".
 * @returns {{locale: object, neutral: string}} The locale entry and the path
 *   without its locale prefix ("/" for a locale's home).
 */
export function localeOf(config, sitePath) {
	const prefixed = config.locales
		.filter((locale) => locale.prefix !== '')
		.find((locale) => sitePath === locale.prefix || sitePath.startsWith(`${locale.prefix}/`));
	if (prefixed) return { locale: prefixed, neutral: sitePath.slice(prefixed.prefix.length) || '/' };
	return { locale: config.locales.find((locale) => locale.prefix === ''), neutral: sitePath };
}

/**
 * The path of a locale-neutral page in a given locale.
 * @param {object} locale A locale entry.
 * @param {string} neutral A locale-neutral path.
 * @returns {string} The localised path.
 */
export function localisedPath(locale, neutral) {
	if (locale.prefix === '') return neutral;
	return neutral === '/' ? locale.prefix : locale.prefix + neutral;
}
