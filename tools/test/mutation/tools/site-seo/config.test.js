// tools/test/mutation/tools/site-seo/config.test.js

/**
 * ==============================================================================
 * MODULE: SEO Configuration Mutation Suite
 * DESCRIPTION:
 * Pins every refusal of validateConfig with its exact message, both sides of
 * each boundary, the filling of product names and published folders, freezing,
 * and the URL and locale helpers.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import {
	CONFIG_PATH,
	absoluteUrl,
	loadConfig,
	localeOf,
	localisedPath,
	validateConfig
} from '../../../../site-seo/lib/config.js';
import { config, folder, rawConfig } from './lib/fixtures.js';

/**
 * Asserts each edit is refused with exactly its message.
 * @param {Array<[(c: object) => void, string]>} cases
 */
function refuses(cases) {
	for (const [change, message] of cases)
		assert.throws(
			() => validateConfig(config(change)),
			{ message: `site-seo config: ${message}` },
			String(change)
		);
}

/**
 * Asserts each edit is accepted.
 * @param {Array<(c: object) => void>} changes
 */
function accepts(changes) {
	for (const change of changes)
		assert.doesNotThrow(() => validateConfig(config(change)), String(change));
}

test('a valid configuration comes back equal, copied and deeply frozen', () => {
	const source = rawConfig();
	const made = validateConfig(source);
	assert.deepEqual(made, rawConfig());
	assert.notEqual(made, source);
	assert.equal(Object.isFrozen(source), false);
	for (const value of [made, made.locales, made.locales[0], made.gate.browser.profile, made.csp])
		assert.equal(Object.isFrozen(value), true);
});

test('what is not an object is refused', () => {
	for (const value of [null, undefined, 0, '', 'x', 5])
		assert.throws(() => validateConfig(value), {
			message: 'site-seo config: must be an object'
		});
});

test('schema, origin and the plain strings', () => {
	refuses([
		[(c) => (c.schema_version = 2), 'schema_version must be 1'],
		[(c) => (c.origin = ''), 'origin must be a non-empty string'],
		[(c) => (c.origin = '   '), 'origin must be a non-empty string'],
		[(c) => (c.origin = 5), 'origin must be a non-empty string'],
		...[
			'http://seo.test',
			'https://seo.test/',
			'xhttps://seo.test',
			'https://SEO.test',
			'https://'
		].map((origin) => [
			(c) => (c.origin = origin),
			'origin must be https://host with no path or slash'
		]),
		...[
			'site_name',
			'tagline',
			'summary',
			'default_locale',
			'x_default_locale',
			'repository',
			'license_url'
		].map((key) => [(c) => (c[key] = ''), `${key} must be a non-empty string`])
	]);
});

test('locales', () => {
	const bad = 'locales must be a non-empty list';
	const prefix = 'locales[fr].prefix must be "" or "/xx"';
	refuses([
		[(c) => (c.locales = []), bad],
		[(c) => (c.locales = 'en'), bad],
		[(c) => (c.locales[1].code = ''), 'locales[].code must be a non-empty string'],
		[(c) => (c.locales[1].hreflang = ''), 'locales[].hreflang must be a non-empty string'],
		[(c) => (c.locales[1].og_locale = ''), 'locales[].og_locale must be a non-empty string'],
		...['fr', '/f', '/fra', '/FR', '/fr/', 'x/fr', '/fr-ca-x', 5].map((value) => [
			(c) => (c.locales[1].prefix = value),
			prefix
		]),
		// A list whose text passes the pattern is still not a string
		[(c) => (c.locales[1].prefix = ['/de']), prefix],
		[(c) => (c.locales[1].code = 'en'), 'duplicate locale en'],
		[(c) => (c.locales[1].prefix = ''), 'duplicate locale fr'],
		[(c) => (c.default_locale = 'de'), 'default_locale must be one of locales'],
		[(c) => (c.x_default_locale = 'de'), 'x_default_locale must be one of locales'],
		[(c) => (c.default_locale = 'fr'), 'the default locale must have the empty prefix']
	]);
	accepts([(c) => (c.locales[1].prefix = '/fr-ca'), (c) => (c.x_default_locale = 'fr')]);
});

test('people, social and indexnow', () => {
	const cases = [];
	for (const key of ['author', 'organization']) {
		cases.push([(c) => delete c[key], `${key}.name must be a non-empty string`]);
		cases.push([(c) => (c[key].name = ''), `${key}.name must be a non-empty string`]);
		cases.push([(c) => (c[key].url = ''), `${key}.url must be a non-empty string`]);
		for (const same of ['x', [''], [1], ['a', '']])
			cases.push([
				(c) => (c[key].same_as = same),
				`${key}.same_as must be a list of non-empty strings`
			]);
	}
	const key = 'indexnow.key must be 8-128 letters, digits or dashes';
	refuses([
		...cases,
		[(c) => (c.organization.logo = ''), 'organization.logo must be a non-empty string'],
		[(c) => (c.twitter_site = ''), 'twitter_site must be a non-empty string'],
		[(c) => delete c.twitter_site, 'twitter_site must be a non-empty string'],
		[(c) => delete c.verification, 'verification.google must be a non-empty string'],
		...['google', 'bing', 'yandex'].map((engine) => [
			(c) => (c.verification[engine] = ''),
			`verification.${engine} must be a non-empty string`
		]),
		[(c) => delete c.indexnow, key],
		[(c) => (c.indexnow.key = 'a'.repeat(7)), key],
		[(c) => (c.indexnow.key = 'a'.repeat(129)), key],
		[(c) => (c.indexnow.key = 'abcdefgh_'), key],
		[(c) => (c.indexnow.key = '_abcdefgh'), key],
		[(c) => delete c.indexnow.key, key],
		[(c) => (c.indexnow.endpoint = ''), 'indexnow.endpoint must be a non-empty string'],
		...[0, -1, 1.5, '3'].map((value) => [
			(c) => (c.indexnow.max_urls = value),
			'indexnow.max_urls must be a positive integer'
		])
	]);
	accepts([
		(c) => (c.twitter_site = '@acme'),
		(c) => (c.verification.bing = 'token'),
		(c) => (c.indexnow.key = 'Ab-4efgh'),
		(c) => (c.indexnow.key = 'a'.repeat(128)),
		(c) => (c.indexnow.max_urls = 1)
	]);
});

test('statistics and share image', () => {
	const code = 'statistics.goatcounter_code must be a GoatCounter code, or empty';
	const image = 'share_image.directory must be a non-empty string';
	refuses([
		[(c) => delete c.statistics, code],
		[(c) => delete c.statistics.goatcounter_code, code],
		...['A', 'a_b', 'a.b', 'a'.repeat(64)].map((value) => [
			(c) => (c.statistics.goatcounter_code = value),
			code
		]),
		[(c) => delete c.share_image, image],
		[(c) => (c.share_image.directory = ''), image],
		[(c) => (c.share_image.width = 0), 'share_image.width must be a positive integer'],
		[(c) => (c.share_image.height = 0), 'share_image.height must be a positive integer'],
		...['background', 'accent', 'foreground'].flatMap((colour) =>
			[undefined, '000000', '#00000', '#0000000', '#gggggg', 'x#000000'].map((value) => [
				(c) => (c.share_image[colour] = value),
				`share_image.${colour} must be #rrggbb`
			])
		)
	]);
	accepts([
		(c) => (c.statistics.goatcounter_code = 'a'.repeat(63)),
		(c) => (c.statistics.goatcounter_code = 'my-site1'),
		(c) => (c.share_image.accent = '#ABCDEF')
	]);
});

test('crawlers, robots and llms', () => {
	const list = 'crawlers must be a non-empty list';
	const robots = 'robots_disallow must be a list of non-empty strings';
	refuses([
		[(c) => (c.crawlers = []), list],
		[(c) => (c.crawlers = {}), list],
		[(c) => (c.crawlers[0].agent = ''), 'crawlers[].agent must be a non-empty string'],
		[(c) => (c.crawlers[0].purpose = ''), 'crawlers[].purpose must be a non-empty string'],
		[(c) => (c.crawlers[1].agent = 'ONEBOT'), 'duplicate crawler ONEBOT'],
		[(c) => (c.robots_disallow = ''), robots],
		[(c) => (c.robots_disallow = ['']), robots],
		[(c) => delete c.llms, 'llms.sections must be a list'],
		[(c) => (c.llms.sections = 'x'), 'llms.sections must be a list'],
		[(c) => (c.llms.sections[0].title = ''), 'llms.sections[].title must be a non-empty string'],
		[
			(c) => (c.llms.sections[1].prefixes = 'x'),
			'llms.sections[App].prefixes must be a list of non-empty strings'
		],
		[(c) => (c.llms.other_section = ''), 'llms.other_section must be a non-empty string'],
		[(c) => (c.llms.full_max_bytes = 0), 'llms.full_max_bytes must be a positive integer'],
		[
			(c) => (c.llms.full_leaves_out = ['']),
			'llms.full_leaves_out must be a list of non-empty strings'
		],
		[(c) => (c.indexnow.key = 123456789), 'indexnow.key must be 8-128 letters, digits or dashes']
	]);
	accepts([(c) => (c.robots_disallow = []), (c) => (c.llms.sections = [])]);
});

test('gate thresholds', () => {
	const cases = [[(c) => delete c.gate, 'gate.title_min must be a positive integer']];
	for (const key of ['title_min', 'title_max', 'description_min', 'description_max'])
		cases.push([(c) => (c.gate[key] = 0), `gate.${key} must be a positive integer`]);
	const order = 'gate minimums must be below maximums';
	cases.push([(c) => (c.gate.title_min = 20), order]);
	cases.push([(c) => (c.gate.title_min = 21), order]);
	cases.push([(c) => (c.gate.description_min = 40), order]);
	cases.push([(c) => (c.gate.description_min = 41), order]);
	cases.push([
		(c) => (c.gate.excluded_paths = 'x'),
		'gate.excluded_paths must be a list of non-empty strings'
	]);
	for (const key of [
		'max_requests',
		'max_third_party_requests',
		'max_weight_bytes',
		'max_html_gzip_bytes'
	])
		for (const value of [-1, 1.5, '1', undefined])
			cases.push([
				(c) => (c.gate.budget[key] = value),
				`gate.budget.${key} must be an integer ≥ 0`
			]);
	cases.push([(c) => delete c.gate.budget, 'gate.budget.max_requests must be an integer ≥ 0']);
	for (const key of ['latency_ms', 'download_kbps', 'upload_kbps', 'cpu_slowdown', 'settle_ms'])
		cases.push([
			(c) => (c.gate.browser.profile[key] = 0),
			`gate.browser.profile.${key} must be a positive integer`
		]);
	cases.push([
		(c) => delete c.gate.browser,
		'gate.browser.profile.latency_ms must be a positive integer'
	]);
	cases.push([
		(c) => delete c.gate.browser.profile,
		'gate.browser.profile.latency_ms must be a positive integer'
	]);
	for (const key of [
		'fcp_target_ms',
		'fcp_max_ms',
		'lcp_target_ms',
		'lcp_max_ms',
		'cls_max',
		'tbt_max_ms'
	])
		for (const value of [-1, NaN, '1', null])
			cases.push([
				(c) => (c.gate.browser[key] = value),
				`gate.browser.${key} must be a number ≥ 0`
			]);
	const targets = 'gate.browser targets must not exceed their limits';
	cases.push([(c) => (c.gate.browser.fcp_target_ms = 201), targets]);
	cases.push([(c) => (c.gate.browser.lcp_target_ms = 401), targets]);
	refuses(cases);
	accepts([
		(c) => (c.gate.title_min = 19),
		(c) => (c.gate.description_min = 39),
		(c) => (c.gate.budget.max_requests = 0),
		(c) => (c.gate.browser.fcp_target_ms = 200),
		(c) => (c.gate.browser.lcp_target_ms = 400),
		(c) => (c.gate.browser.cls_max = 0.5)
	]);
});

test('the content security policy', () => {
	refuses([
		[(c) => delete c.csp, 'csp must be an object'],
		[(c) => (c.csp = 'x'), 'csp must be an object'],
		[(c) => (c.csp = null), 'csp must be an object'],
		...['Script-src', 'a_b', 'a1', ''].map((name) => [
			(c) => (c.csp = { [name]: [] }),
			`csp directive "${name}" is invalid`
		]),
		[(c) => (c.csp['img-src'] = "'self'"), 'csp.img-src must be a list'],
		...['frame-ancestors', 'report-uri', 'report-to', 'sandbox'].map((name) => [
			(c) => (c.csp[name] = []),
			`csp.${name} has no effect in a meta policy`
		]),
		[
			(c) => (c.csp['script-src'] = ["'unsafe-eval'"]),
			"csp.script-src must not allow 'unsafe-eval'"
		]
	]);
});

/**
 * The manifests filling a configuration that names products and folders.
 * @returns {{products: object, paths: object}}
 */
const manifests = () => ({
	products: {
		products: { app: { current: { display: 'Applet', route: 'applet', empty: '', num: 5 } } }
	},
	paths: {
		public: [
			{ from: 'other', url: 'o' },
			{ from: 'views', url: 'served/views' }
		]
	}
});

/**
 * A configuration as written, with names to fill.
 * @param {(c: object) => void} [change]
 * @returns {object}
 */
const written = (change = () => {}) =>
	config((c) => {
		c.summary = '{app.display} and {app.display} at /{app.route}';
		c.llms.sections[1].prefixes = ['/{app.route}'];
		c.gate.excluded_paths = ['/404'];
		c.gate.excluded_public = ['{views}'];
		change(c);
	});

test('manifests fill product fields everywhere and published folders become excluded paths', () => {
	const source = written();
	const made = validateConfig(source, manifests());
	assert.equal(made.summary, 'Applet and Applet at /applet');
	assert.deepEqual(made.llms.sections[1].prefixes, ['/applet']);
	assert.deepEqual(made.gate.excluded_paths, ['/404', '/served/views/']);
	assert.equal('excluded_public' in made.gate, false);
	assert.equal(made.gate.title_max, 20);
	assert.equal(made.twitter_site, null);
	assert.equal(made.share_image.width, 1200);
	assert.equal(source.gate.excluded_public.length, 1);
});

test('unfilled, unknown or unpublished names are refused', () => {
	const fail = (source, given, message) =>
		assert.throws(() => validateConfig(source, given), {
			message: `site-seo config: ${message}`
		});
	fail(written(), undefined, 'unfilled {app.display}; pass the manifests');
	fail(
		config((c) => (c.gate.excluded_public = [])),
		undefined,
		'gate.excluded_public needs the manifests'
	);
	const bare = () => {
		const given = manifests();
		given.products.products.bare = {};
		return given;
	};
	fail(
		written((c) => (c.tagline = '{bare.display}')),
		bare(),
		'{bare.display} names no product field'
	);
	for (const bad of ['{app.none}', '{app.empty}', '{app.num}', '{lab.display}'])
		fail(
			written((c) => (c.tagline = bad)),
			manifests(),
			`${bad} names no product field`
		);
	fail(
		written((c) => (c.tagline = '{app.display}')),
		{ ...manifests(), products: {} },
		'{app.display} names no product field'
	);
	fail(
		written((c) => (c.gate.excluded_public = ['{gone}'])),
		manifests(),
		'the public map publishes no {gone}'
	);
	fail(
		written((c) => (c.gate.excluded_public = ['views'])),
		manifests(),
		'the public map publishes no views'
	);
	fail(
		written((c) => delete c.gate.excluded_public),
		manifests(),
		'gate.excluded_public must be a list of non-empty strings'
	);
	fail(
		written((c) => delete c.gate),
		manifests(),
		'gate.excluded_public must be a list of non-empty strings'
	);
	fail(
		written((c) => delete c.gate.excluded_paths),
		manifests(),
		'gate.excluded_paths must be a list of non-empty strings'
	);
});

test('loadConfig reads the canonical file, or the one named', (t) => {
	assert.equal(path.basename(CONFIG_PATH), 'seo.config.json');
	assert.equal(path.basename(path.dirname(CONFIG_PATH)), 'site-seo');
	const made = loadConfig();
	const source = JSON.parse(fs.readFileSync(CONFIG_PATH, 'utf8'));
	assert.equal(made.origin, source.origin);
	assert.equal(made.summary.includes('{'), false);
	assert.equal(made.gate.excluded_paths.length, source.gate.excluded_paths.length + 1);
	const root = folder(t, {
		'c.json': JSON.stringify(
			config((c) => {
				c.gate.excluded_public = [];
				c.site_name = 'Named';
			})
		)
	});
	assert.equal(loadConfig(path.join(root, 'c.json')).site_name, 'Named');
});

test('absoluteUrl keeps a full URL and prefixes a site path', () => {
	const made = rawConfig();
	assert.equal(absoluteUrl(made, '/a'), 'https://seo.test/a');
	assert.equal(absoluteUrl(made, 'http://x.test/a'), 'http://x.test/a');
	assert.equal(absoluteUrl(made, 'https://x.test/a'), 'https://x.test/a');
	assert.throws(() => absoluteUrl(made, 'a'), { message: 'site-seo: "a" is not a site path' });
	assert.throws(() => absoluteUrl(made, 'ahttps://x'), {
		message: 'site-seo: "ahttps://x" is not a site path'
	});
});

test('localeOf splits the prefix off, localisedPath puts it back', () => {
	const made = rawConfig();
	const [en, fr] = made.locales;
	assert.deepEqual(localeOf(made, '/fr'), { locale: fr, neutral: '/' });
	assert.deepEqual(localeOf(made, '/fr/'), { locale: fr, neutral: '/' });
	assert.deepEqual(localeOf(made, '/fr/a'), { locale: fr, neutral: '/a' });
	assert.deepEqual(localeOf(made, '/french'), { locale: en, neutral: '/french' });
	assert.deepEqual(localeOf(made, '/'), { locale: en, neutral: '/' });
	// The unprefixed locale is found by its prefix, wherever it is listed.
	assert.deepEqual(localeOf({ locales: [fr, en] }, '/a'), { locale: en, neutral: '/a' });
	assert.equal(localisedPath(en, '/'), '/');
	assert.equal(localisedPath(en, '/a'), '/a');
	assert.equal(localisedPath(fr, '/'), '/fr');
	assert.equal(localisedPath(fr, '/a'), '/fr/a');
});
