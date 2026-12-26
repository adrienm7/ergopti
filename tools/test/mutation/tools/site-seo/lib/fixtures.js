// tools/test/mutation/tools/site-seo/lib/fixtures.js

/**
 * ==============================================================================
 * MODULE: Site SEO Mutation Fixtures
 * DESCRIPTION:
 * A small valid SEO configuration with values no source line spells, the two
 * manifests that fill its names, and throwaway output folders.
 * ==============================================================================
 */

import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

/** The origin every fixture page lives on. */
export const ORIGIN = 'https://seo.test';

/**
 * A fresh, mutable, valid configuration.
 * @returns {object}
 */
export function rawConfig() {
	return {
		schema_version: 1,
		origin: ORIGIN,
		site_name: 'Acme',
		tagline: 'Tag & line',
		summary: 'Summary of Acme.',
		default_locale: 'en',
		x_default_locale: 'en',
		repository: 'https://forge.test/acme',
		license_url: 'https://forge.test/acme/LICENSE',
		locales: [
			{ code: 'en', hreflang: 'en', og_locale: 'en_GB', prefix: '' },
			{ code: 'fr', hreflang: 'fr-FR', og_locale: 'fr_FR', prefix: '/fr' }
		],
		author: { name: 'Ann', url: 'https://ann.test', same_as: ['https://ann.test/a'] },
		organization: {
			name: 'Org',
			url: 'https://org.test',
			same_as: ['https://org.test/a'],
			logo: '/logo.svg'
		},
		twitter_site: null,
		verification: { google: null, bing: null, yandex: null },
		indexnow: { key: 'abcdefgh12345678', endpoint: 'https://index.test/now', max_urls: 3 },
		statistics: { goatcounter_code: '' },
		share_image: {
			directory: 'og',
			width: 1200,
			height: 630,
			background: '#000001',
			accent: '#000002',
			foreground: '#000003'
		},
		crawlers: [
			{ agent: 'OneBot', purpose: 'first purpose' },
			{ agent: 'TwoBot', purpose: 'second purpose' }
		],
		robots_disallow: ['/private', '/tmp'],
		llms: {
			sections: [
				{ title: 'Layout', prefixes: ['/layout'] },
				{ title: 'App', prefixes: ['/app', '/tool'] }
			],
			other_section: 'More',
			full_max_bytes: 100000
		},
		gate: {
			title_min: 10,
			title_max: 20,
			description_min: 30,
			description_max: 40,
			excluded_paths: ['/404', '/views/'],
			budget: {
				max_requests: 5,
				max_third_party_requests: 1,
				max_weight_bytes: 100000,
				max_html_gzip_bytes: 50000
			},
			browser: {
				profile: {
					latency_ms: 40,
					download_kbps: 800,
					upload_kbps: 400,
					cpu_slowdown: 2,
					settle_ms: 100
				},
				fcp_target_ms: 100,
				fcp_max_ms: 200,
				lcp_target_ms: 300,
				lcp_max_ms: 400,
				cls_max: 0,
				tbt_max_ms: 0
			}
		},
		csp: { 'default-src': ["'self'"], 'upgrade-insecure-requests': [] }
	};
}

/**
 * A configuration with some values replaced.
 * @param {(config: object) => void} [change] Edits the fresh configuration.
 * @returns {object}
 */
export function config(change = () => {}) {
	const made = rawConfig();
	change(made);
	return made;
}

/**
 * Writes files into a temporary folder removed after the test.
 * @param {import('node:test').TestContext} t The test.
 * @param {Record<string, string | Buffer>} files Relative path to content.
 * @returns {string} The folder.
 */
export function folder(t, files = {}) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'seo-mut-'));
	t.after(() => fs.rmSync(root, { recursive: true, force: true }));
	Object.entries(files).forEach(([name, content]) => {
		const file = path.join(root, name);
		fs.mkdirSync(path.dirname(file), { recursive: true });
		fs.writeFileSync(file, content);
	});
	return root;
}
