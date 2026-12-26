// tools/test/svelte-site/server/site-routes-catalogues.test.mjs

/**
 * ==============================================================================
 * MODULE: Route Data of the Lists
 * DESCRIPTION:
 * What the loads of the abbreviation, documentation, developer, learning, AI and
 * drawing addresses make of their readers, and which addresses they refuse.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { APP_ROUTE, headOf, loadRoute, PAGES } from '../support/site-route-doubles.mjs';

const EXPANSION = `${PAGES}/${APP_ROUTE}/text-expansion`;
const families = () => [
	{
		id: 'a',
		lang: 'fr',
		count: 2,
		sections: [
			{ id: 's', label: 'Lieux : x = y', labelEn: 'Places: x = y', entries: [['t', 'w'], ['u']] }
		]
	},
	{ id: 'b', lang: null, count: 3, sections: [{ entries: [['v', 'z']] }] }
];
const hotstrings = { '#lib/server/hotstring-catalogue.server.js': { hotstringFamilies: families } };

test('the abbreviations page sums its families, each with its first entry', async () => {
	const { load } = await loadRoute(`${EXPANSION}/+page.server.js`, {
		...hotstrings,
		'#lib/server/template-variables.server.js': { templateList: () => ({ count: 9 }) }
	});
	assert.deepEqual(load({ params: { lang: 'fr' } }), {
		head: {
			...headOf('fr', `/${APP_ROUTE}/text-expansion`, 'expansion'),
			description: 'fr:expansion.description{"count":"#5"}'
		},
		count: 5,
		families: [
			{ id: 'a', lang: 'fr', count: 2, example: ['t', 'w'] },
			{ id: 'b', lang: null, count: 3, example: ['v', 'z'] }
		],
		variables: 9
	});
});

test('a family has its page in every language, its labels without their examples', async () => {
	const { load, entries } = await loadRoute(`${EXPANSION}/[family]/+page.server.js`, hotstrings);
	assert.deepEqual(entries(), [
		{ family: 'a', lang: undefined },
		{ family: 'b', lang: undefined },
		{ family: 'a', lang: 'fr' },
		{ family: 'b', lang: 'fr' }
	]);
	const page = load({ params: { family: 'a', lang: 'fr' } });
	const name = 'fr:expansion.families.a.name';
	assert.deepEqual(page, {
		head: {
			language: 'fr',
			path: `/${APP_ROUTE}/text-expansion/a`,
			title: `fr:expansion.family.title${JSON.stringify({ name })}`,
			description: `fr:expansion.family.description${JSON.stringify({ name, count: '#2' })}`
		},
		id: 'a',
		name,
		lang: 'fr',
		count: 2,
		sections: [{ id: 's', label: 'Lieux ', entries: [['t', 'w'], ['u']] }]
	});
	assert.equal(load({ params: { family: 'a' } }).sections[0].label, 'Places');
	assert.throws(() => load({ params: { family: 'z' } }), { status: 404 });
});

test('every abbreviation is served as one list', async () => {
	const { GET, prerender } = await loadRoute(
		`routes/(site)/${APP_ROUTE}/text-expansion/entries.json/+server.js`,
		hotstrings
	);
	assert.equal(prerender, true);
	assert.deepEqual(await GET().json(), [['t', 'w'], ['u'], ['v', 'z']]);
});

test('every drawing of a layer is served as an image', async () => {
	const { GET, entries, prerender } = await loadRoute(
		'routes/(site)/ergopti/layers/[layer].svg/+server.js',
		{
			'#lib/server/board-layers.server.js': {
				drawingIds: () => ['base', 'shift'],
				drawing: (id) => (id === 'base' ? '<svg/>' : undefined)
			}
		}
	);
	assert.equal(prerender, true);
	assert.deepEqual(entries(), [{ layer: 'base' }, { layer: 'shift' }]);
	const response = GET({ params: { layer: 'base' } });
	assert.equal(response.headers.get('content-type'), 'image/svg+xml');
	assert.equal(await response.text(), '<svg/>');
	assert.throws(() => GET({ params: { layer: 'none' } }), { status: 404 });
});

const docs = {
	docsIndex: () => ({ recipes: ['r'], apps: ['a'] }),
	docNames: () => ['one', 'two'],
	docPage: (name) =>
		['app', 'recipe'].includes(name) ? { kind: name, title: 'T', description: 'D', x: 1 } : null
};

test('the documentation lists its groups and titles each page by its kind', async () => {
	const index = await loadRoute('routes/(site)/docs/+page.server.js', {
		'#lib/server/docs.server.js': docs
	});
	assert.deepEqual(index.load(), {
		head: {
			path: '/docs',
			title: 'undefined:docs.title',
			description: 'undefined:docs.description'
		},
		groups: [
			{ id: 'recipes', entries: ['r'] },
			{ id: 'apps', entries: ['a'] }
		]
	});
	const { load, entries } = await loadRoute('routes/(site)/docs/[page]/+page.server.js', {
		'#lib/server/docs.server.js': docs
	});
	assert.deepEqual(entries(), [{ page: 'one' }, { page: 'two' }]);
	const app = load({ params: { page: 'app' } });
	assert.equal(app.x, 1);
	assert.deepEqual(app.head, {
		path: '/docs/app',
		title: 'undefined:docs.app_title{"name":"T"}',
		description: 'D'
	});
	assert.equal(load({ params: { page: 'recipe' } }).head.title, 'T — undefined:nav.docs');
	assert.throws(() => load({ params: { page: 'none' } }), { status: 404 });
});

test('the AI page names its makers, providers and profiles in the page’s language', async () => {
	const { load } = await loadRoute(`${PAGES}/${APP_ROUTE}/ai/+page.server.js`, {
		'#lib/server/ai-catalogue.server.js': {
			aiData: () => ({
				aiProviders: [{ name: 'M', families: 'f', modelCount: 2, range: 'r', hidden: 1 }],
				aiTotalModels: 2,
				aiParamRange: 'range',
				apiProviders: [{ label: 'P', id: 'p' }],
				aiProfiles: [
					{ label: '●○ Court ✎', labelEn: '✎ Short' },
					{ label: '1 demande avec {n}', labelEn: '1 request with {n}' },
					// Only a mark before the first letter goes, and any slot of letters is a count.
					{ label: 'Ré-écrire ✎', labelEn: 'Re-write ✎' },
					{ label: 'Mots {nn}', labelEn: 'Words {nn}' }
				],
				llmDefaults: 'defaults'
			})
		}
	});
	assert.deepEqual(load({ params: { lang: 'fr' } }), {
		head: headOf('fr', `/${APP_ROUTE}/ai`, 'ai'),
		makers: [{ name: 'M', families: 'f', models: 2, range: 'r' }],
		models: 2,
		range: 'range',
		providers: ['P'],
		profiles: ['Court ✎', 'Ré-écrire ✎'],
		defaults: 'defaults'
	});
	assert.deepEqual(load({ params: {} }).profiles, ['Short', 'Re-write ✎']);
});
