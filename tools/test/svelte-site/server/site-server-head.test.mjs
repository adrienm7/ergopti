// tools/test/svelte-site/server/site-server-head.test.mjs

/**
 * ==============================================================================
 * MODULE: Page Head Behaviour
 * DESCRIPTION:
 * Runs lib/server/head.server.js with a tag writer that answers what it was
 * given: the address, the languages and the structured data of a page.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { loadServerModule } from '../support/mutation-site-server-loader.mjs';

const load = (copy = false) =>
	loadServerModule('head.server.js', {
		'#manifest/paths.json': { default: 'paths' },
		'#manifest/products.json': { default: 'products' },
		'#site-seo/seo.config.json': { default: 'config' },
		'#site-seo/lib/config.js': {
			validateConfig: (config, data) => ({ config, ...data })
		},
		'#site-seo/lib/head.js': { headTags: (seo, page) => ({ seo, page }) },
		'#site-seo/lib/jsonld.js': {
			webPage: (seo, node) => ({ webPage: node }),
			website: (seo, node) => ({ website: node }),
			organization: (seo) => ({ organization: seo.config }),
			person: (seo) => ({ person: seo.config })
		},
		'./build.server.js': { IS_COPY: copy }
	});

test('the configuration is validated with the products and the paths', async () => {
	const { seo } = await load();
	assert.deepEqual(seo, { config: 'config', products: 'products', paths: 'paths' });
});

test('a page is a WebPage of its own address, in its language', async () => {
	const { pageHead, seo } = await load();
	const head = pageHead({
		language: 'fr',
		path: '/lab',
		title: 'T',
		description: 'D',
		modified: '2026-01-01',
		jsonld: ['own']
	});
	assert.equal(head.seo, seo);
	assert.deepEqual(head.page, {
		translations: ['en', 'fr'],
		title: 'T',
		description: 'D',
		modified: '2026-01-01',
		path: '/fr/lab',
		noindex: false,
		jsonld: [
			{
				webPage: {
					path: '/fr/lab',
					name: 'T',
					description: 'D',
					inLanguage: 'fr',
					dateModified: '2026-01-01'
				}
			},
			'own'
		]
	});
});

test('the home page also defines the site, the project and its author', async () => {
	const { pageHead } = await load();
	const { page } = pageHead({ path: '/', title: 'T', description: 'D' });
	assert.equal(page.path, '/');
	assert.deepEqual(page.jsonld.slice(1), [
		{ website: { inLanguage: 'en' } },
		{ organization: 'config' },
		{ person: 'config' }
	]);
	assert.equal(page.jsonld[0].webPage.inLanguage, 'en');
});

test('an English page has no translation, a copy of the site is never indexed', async () => {
	const { pageHead } = await load();
	const docs = pageHead({ language: 'fr', path: '/docs', title: 'T', description: 'D' }).page;
	assert.deepEqual(docs.translations, ['en']);
	assert.equal(docs.path, '/docs');
	assert.equal(docs.jsonld.length, 1);
	assert.equal(pageHead({ path: '/x', noindex: true }).page.noindex, true);
	const copy = await load(true);
	assert.equal(copy.pageHead({ path: '/x' }).page.noindex, true);
});
