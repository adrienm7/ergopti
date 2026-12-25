// tools/test/svelte-site/server/site-routes-endpoints.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Endpoints, Layouts and Page Options
 * DESCRIPTION:
 * The generated files the site serves, what its frames load, the options each
 * forwarding or static page declares and the languages its addresses accept.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { kitDouble, loadSite } from '../support/site-routes-loader.mjs';
import products from '../../../lib/products.cjs';

const APP = products.name('app', 'route');
/** The application's address before its rename. */
const FORMER = products.manifest.products.app.former.find((entry) => entry.route).route;

test('each layer drawing is served as SVG, and an unknown one is not found', async () => {
	const route = await loadSite('routes/(site)/ergopti/layers/[layer].svg/+server.js', {
		'@sveltejs/kit': kitDouble,
		'#lib/server/board-layers.server.js': {
			drawingIds: () => ['base', 'all'],
			drawing: (id) => ({ base: '<svg>b</svg>', empty: '' })[id]
		}
	});
	assert.equal(route.prerender, true);
	assert.deepEqual(route.entries(), [{ layer: 'base' }, { layer: 'all' }]);
	for (const [layer, svg] of [
		['base', '<svg>b</svg>'],
		['empty', '']
	]) {
		const response = route.GET({ params: { layer } });
		assert.equal(response.status, 200);
		assert.deepEqual([...response.headers], [['content-type', 'image/svg+xml']]);
		assert.equal(await response.text(), svg);
	}
	assert.throws(() => route.GET({ params: { layer: 'nope' } }), { status: 404 });
});

test('the abbreviations file holds every entry of every section of every family', async () => {
	const route = await loadSite(`routes/(site)/${APP}/text-expansion/entries.json/+server.js`, {
		'#lib/server/hotstring-catalogue.server.js': {
			hotstringFamilies: () => [
				{ sections: [{ entries: [['a', 'A']] }, { entries: [['b', 'B']] }] },
				{ sections: [{ entries: [['c', 'C']] }] }
			]
		}
	});
	assert.equal(route.prerender, true);
	assert.deepEqual(await route.GET().json(), [
		['a', 'A'],
		['b', 'B'],
		['c', 'C']
	]);
});

test('the frame of every page gets the early script, and a copy names the original', async () => {
	for (const [copy, original] of [
		[true, 'https://o.test'],
		[false, null]
	]) {
		const layout = await loadSite('routes/(site)/+layout.server.js', {
			'#lib/js/earlyPreferences.js': { earlyPreferencesScript: () => '<early>' },
			'#lib/server/build.server.js': { IS_COPY: copy },
			'#lib/server/head.server.js': { seo: { origin: 'https://o.test' } }
		});
		assert.deepEqual(layout.load(), { early: '<early>', original });
	}
});

test('every page counts its visits with the site configuration and base path', async () => {
	const seo = { id: 'seo' };
	const layout = await loadSite('routes/+layout.server.js', {
		'#lib/server/build.server.js': { BASE: '/dev' },
		'#lib/server/head.server.js': { seo },
		'#site-seo/lib/statistics.js': { pageCounter: (...args) => args }
	});
	assert.deepEqual(layout.load(), { counter: [seo, '/dev'] });
});

test('the former feature and installation pages load only their own summaries', async () => {
	for (const [page, reader] of [
		['fonctionnalites', 'featuresData'],
		['installation', 'installationData']
	]) {
		const route = await loadSite(`routes/${APP}/${page}/+page.server.js`, {
			'../site-data.server.js': { [reader]: () => ({ from: reader }) }
		});
		assert.deepEqual(route.load(), { from: reader });
	}
});

test('every page is prerendered and the documents ship no script', async () => {
	assert.equal((await loadSite('routes/+layout.js')).prerender, true);
	assert.equal((await loadSite('routes/(site)/+layout.js')).csr, false);
	for (const page of [
		'accessibilite',
		'lab',
		'ergopti/presentation'
	])
		assert.deepEqual({ ...(await loadSite(`routes/${page}/+page.js`)) }, { prerender: true }, page);
});

// A forwarding page boots no client app, and answers with and without its slash.
test('every forwarding page ships no client app and is written as a folder', async () => {
	for (const page of [
		'benchmarks',
		'editeur',
		`${FORMER}-old`,
		`${FORMER}`,
		`${FORMER}/configuration`,
		`${FORMER}/faq`,
		`${FORMER}/fonctionnalites`,
		`${FORMER}/hotstrings`,
		`${FORMER}/ia`,
		`${FORMER}/installation`,
		`${FORMER}/presentation`,
		'ergopti/benchmarks',
		'ergopti/informations',
		'ergopti/installation',
		'ergopti/utilisation',
		`${APP}/configuration`,
		`${APP}/faq`,
		`${APP}/hotstrings`,
		`${APP}/ia`,
		'informations',
		'studio',
		'studio/comparer',
		'studio/essayer',
		'studio/optimiser',
		'utilisation'
	])
		assert.deepEqual(
			{ ...(await loadSite(`routes/${page}/+page.js`)) },
			{ csr: false, trailingSlash: 'always' },
			page
		);
});

test('a language of an address is the code of a translation', async () => {
	const { params } = await loadSite('params.js', {
		'@sveltejs/kit/params': { defineParams: (matchers) => matchers }
	});
	assert.deepEqual(Object.keys(params), ['language']);
	assert.equal(params.language('fr'), 'fr');
	for (const value of ['en', 'de', '', 'f']) assert.equal(params.language(value), undefined, value);
});
