// tools/test/svelte-site/server/site-routes-features.test.mjs

/**
 * ==============================================================================
 * MODULE: Route Data of the Feature and Phone Pages
 * DESCRIPTION:
 * What the loads of the feature pages and of the phone keyboard make of their
 * readers, which addresses they refuse and what they tell search engines.
 *
 * ROOT CAUSE ENCODED:
 * A search engine is offered an application only when a visitor can have it.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { test } from 'node:test';
import repoPaths from '../../../lib/repo-paths.cjs';
import { APP_ROUTE, headOf, importOf, loadRoute, PAGES } from '../support/site-route-doubles.mjs';

const FEATURES = `/${APP_ROUTE}/features`;
const PHONE = `/${APP_ROUTE}/phone`;
const IDS = ['windows', 'macos', 'linux', 'android', 'ios'];

const readers = {
	'#lib/server/features.server.js': {
		comparedFeatures: (lang) => ({ count: 7, facts: [lang], parts: ['p'] }),
		featureSystems: (lang) =>
			IDS.map((id) => ({ id, name: `${id} ${lang}`, published: id !== 'ios' })),
		systemFeatures: (id, lang) => ({
			count: 2,
			notice: `${id} ${lang}`,
			parts: [
				{ features: [{ name: 'One', picture: 'star' }] },
				{ features: [{ name: 'Two', picture: null }] }
			]
		})
	},
	'#lib/server/phone-pictures.server.js': { phonePictures: (scenes) => ({ scenes }) },
	'#site-seo/lib/jsonld.js': {
		softwareApplication: (seo, app) => ({ kind: 'app', origin: seo.origin, ...app }),
		breadcrumbList: (seo, crumbs) => ({ kind: 'crumbs', origin: seo.origin, crumbs }),
		faqPage: (items) => ({ items })
	}
};

test('the feature page counts what it compares', async () => {
	const { load } = await loadRoute(`${PAGES}${FEATURES}/+page.server.js`, readers);
	const page = load({ params: { lang: 'fr' } });
	assert.deepEqual(page.head, {
		...headOf('fr', FEATURES, 'features'),
		description: 'fr:features.description{"count":7}'
	});
	assert.deepEqual(
		page.systems.map(({ name }) => name),
		IDS.map((id) => `${id} fr`)
	);
	assert.deepEqual([page.count, page.facts, page.parts], [7, ['fr'], ['p']]);
});

test('each system has a page in each language, and nothing else has one', async () => {
	const { entries, load } = await loadRoute(
		`${PAGES}${FEATURES}/[system]/+page.server.js`,
		readers
	);
	assert.deepEqual(
		entries(),
		IDS.flatMap((system) => [
			{ system, lang: undefined },
			{ system, lang: 'fr' }
		])
	);
	for (const system of ['beos', 'toString'])
		assert.throws(() => load({ params: { system } }), { status: 404 });
});

test('a system’s page offers its application, its pictures and the way to it', async () => {
	const { load } = await loadRoute(`${PAGES}${FEATURES}/[system]/+page.server.js`, readers);
	const page = load({ params: { system: 'android', lang: 'fr' } });
	const description = 'fr:features.system.description{"system":"android fr","count":2}';
	const { jsonld, ...head } = page.head;
	assert.deepEqual(head, {
		language: 'fr',
		path: `${FEATURES}/android`,
		title: 'fr:features.system.title{"system":"android fr"}',
		description
	});
	assert.deepEqual(jsonld, [
		{
			kind: 'app',
			origin: 'https://example.test',
			name: 'fr:products.app',
			description,
			path: `/fr${FEATURES}/android`,
			category: 'UtilitiesApplication',
			operatingSystem: 'android fr',
			featureList: ['One', 'Two']
		},
		{
			kind: 'crumbs',
			origin: 'https://example.test',
			crumbs: [
				{ name: 'fr:products.app', path: `/fr/${APP_ROUTE}` },
				{ name: 'fr:features.name', path: `/fr${FEATURES}` },
				{ name: 'android fr', path: `/fr${FEATURES}/android` }
			]
		}
	]);
	assert.equal(page.system.id, 'android');
	assert.equal(page.download, '/download/android');
	assert.deepEqual(page.pictures, { scenes: ['star'] });
	assert.deepEqual([page.count, page.notice], [2, 'android fr']);
});

test('a system nobody can have yet has its page, but no offer for a search engine', async () => {
	const { load } = await loadRoute(`${PAGES}${FEATURES}/[system]/+page.server.js`, readers);
	const { head, download } = load({ params: { system: 'ios' } });
	assert.deepEqual(
		head.jsonld.map(({ kind }) => kind),
		['crumbs']
	);
	assert.equal(head.jsonld[0].crumbs[0].path, `/${APP_ROUTE}`);
	assert.equal(download, '/download/ios');
});

test('the phone page has its file, its code and one picture per scene', async () => {
	const page = `${PAGES}${PHONE}/+page.server.js`;
	const { load } = await loadRoute(page, {
		...readers,
		[importOf(page, 'content/data/catalog/shown_features.json')]: { phone: { words: ['a', 'b'] } },
		'#lib/server/features.server.js': { shownFeatures: (...asked) => asked },
		'#lib/server/android.server.js': {
			libraryHundreds: () => 800,
			androidDownload: (lang) => ({ file: { id: 'android' }, status: `stage ${lang}` })
		}
	});
	const { head, count, code, pictures, features, file, status } = load({ params: { lang: 'fr' } });
	assert.deepEqual(head, {
		...headOf('fr', PHONE, 'phone'),
		description: 'fr:phone.description{"count":800}'
	});
	assert.equal(count, 800);
	assert.ok(code.endsWith(`/tree/dev/${repoPaths.rel(`${repoPaths.APP_ID}.android`)}`), code);
	assert.deepEqual([file, status], [{ id: 'android' }, 'stage fr']);
	assert.deepEqual(features, { words: [['a', 'b'], 'android', 'fr'] });
	const { scenes } = pictures;
	assert.equal(new Set(scenes).size, scenes.length, 'no scene twice');
	for (const scene of ['star', 'azerty', 'hands', 'accents', 'thumbs', 'start'])
		assert.ok(scenes.includes(scene), scene);
});

test('each question on the phone keyboard has its answer, and a link when one says more', async () => {
	const { load } = await loadRoute(`${PAGES}${PHONE}/help/+page.server.js`, {
		...readers,
		'#lib/server/android.server.js': { libraryHundreds: () => 800 }
	});
	const { head, questions } = load({ params: { lang: 'fr' } });
	const values = JSON.stringify({
		count: 800,
		internet: 'fr:phone.privacy.internet',
		sends: 'fr:phone.privacy.gifs.words',
		memes: 'fr:phone.privacy.gifs.memes'
	});
	for (const { id, question, answer } of questions) {
		assert.equal(question, `fr:phone.help.items.${id}.question`);
		assert.equal(answer, `fr:phone.help.items.${id}.answer${values}`);
	}
	const more = Object.fromEntries(questions.map((one) => [one.id, one.more]));
	assert.equal(Object.keys(more).length, questions.length, 'no question twice');
	assert.deepEqual(more.internet, { route: `${PHONE}#privacy`, label: 'fr:phone.privacy.kicker' });
	assert.deepEqual(more.store, {
		route: '/download/android',
		label: 'fr:phone.install.kicker'
	});
	assert.equal(more.warning, null);
	assert.deepEqual(head, {
		...headOf('fr', `${PHONE}/help`, 'phone.help'),
		jsonld: [{ items: questions.map(({ question, answer }) => ({ question, answer })) }]
	});
});
