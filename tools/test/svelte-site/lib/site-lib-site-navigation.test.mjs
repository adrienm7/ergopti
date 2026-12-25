// tools/test/svelte-site/lib/site-lib-site-navigation.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Library — Site Map And Former Addresses
 * DESCRIPTION:
 * The map of the three products and their pages, and what becomes of a former
 * address: the inline script is run against a fake location.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import vm from 'node:vm';

import { load, run, test } from '../support/site-lib-loader.mjs';
import products from '../../../lib/products.cjs';

const { withMutant } = createRequire(import.meta.url)('../../support/mutant-sandbox.cjs');
const site = await load('js/siteNavigation.js');

const APP = products.name('app', 'route');
const APP_NAME = products.name('app', 'display');
const LAB_NAME = products.name('lab', 'display');
/** The application's address before its rename. */
const FORMER = products.manifest.products.app.former.find((entry) => entry.route).route;

/** The map as the header, the home page and the redirects must read it. */
/** The settings a shared comparison link carries. */
const SHARED_SETTINGS = [
	...['corpus', 'keyboard', 'format', 'layouts', 'details', 'versus', 'tab', 'px', 'py'],
	...['text', 'blend']
];

/** The former pages about the layout, each now said by a French page of the new site. */
const FORMER_BENCHMARKS = {
	target: '/fr/compare',
	anchors: {},
	shared: {
		target: '/lab/comparer',
		settings: SHARED_SETTINGS,
		defaults: 'corpus=fr_nemolivier&keyboard=iso'
	}
};
const FORMER_INFORMATIONS = {
	target: '/fr/learn/layouts/ergopti',
	anchors: {
		changelog: '/fr/learn/blog/what-changed-in-each-ergopti-version',
		licence: '/fr/learn/blog/ergopti-license-and-contact'
	}
};
const FORMER_INSTALLATION = {
	target: '/fr/download#layout',
	anchors: {
		'windows-solutions': '/fr/download/windows#problems',
		'macos-solutions': '/fr/download/macos#problems',
		'linux-solutions': '/fr/download/linux#problems'
	}
};

const EXPECTED = {
	PRODUCTS: [
		{
			id: 'disposition',
			route: '/ergopti',
			menuLabel: 'Ergopti',
			name: 'Disposition Ergopti',
			icon: 'img/logo/logo.svg',
			summary:
				'La disposition clavier ergonomique qui rend la frappe plus fluide, plus rapide et plus confortable.'
		},
		{
			id: APP,
			route: `/${APP}`,
			menuLabel: APP_NAME,
			name: APP_NAME,
			icon: 'img/logo/logo_simple.svg',
			summary:
				'Le logiciel qui accélère la frappe : expansions de texte, touches tap-hold, raccourcis, statistiques de frappe et IA locale.'
		},
		{
			id: 'lab',
			route: '/lab',
			menuLabel: 'Lab',
			name: LAB_NAME,
			icon: 'img/logo/studio.svg',
			summary: 'L’éditeur pour créer, modifier et exporter sa propre disposition de clavier.'
		}
	],
	LAYOUT_PAGES: [
		{
			route: '/ergopti',
			label: 'Aperçu',
			summary: ''
		},
		{
			route: '/ergopti/presentation',
			label: 'Présentation',
			summary:
				'La disposition et ses principes : distances, SFBs, alternance, roulements, symboles.'
		},
		{
			route: '/lab/essayer',
			query: 'layout=ergopti',
			label: 'Essayer',
			summary: `Taper avec la disposition dans le navigateur, dans ${LAB_NAME}.`
		}
	],
	[`${products.name('app', 'env_prefix')}_PAGES`]: [
		{
			route: `/${APP}`,
			label: 'Aperçu',
			summary: ''
		},
		{
			route: `/${APP}/presentation`,
			label: 'Présentation',
			summary: 'Pour qui, ce qu’il ajoute à la disposition Ergopti et comment il se compare.'
		},
		{
			route: `/${APP}/fonctionnalites`,
			label: 'Fonctionnalités',
			summary: 'Tap-holds, raccourcis, gestes trackpad et métriques de frappe.'
		},
		{
			route: `/${APP}/installation`,
			label: 'Installation',
			summary: 'Démarrer en quelques étapes et télécharger pour Windows, macOS ou Linux.'
		}
	],
	LAB_PAGES: [
		{
			route: '/lab',
			label: 'Éditer',
			icon: 'M4 20h4L19 9l-4-4L4 16zM13.5 6.5l4 4'
		},
		{
			route: '/lab/comparer',
			label: 'Analyser',
			icon: 'M4 20V11M10 20V4M16 20v-7M2 20h20'
		},
		{
			route: '/lab/optimiser',
			label: 'Optimiser',
			within: '/lab/comparer',
			icon: 'M11 3l1.8 4.7L17.5 9.5l-4.7 1.8L11 16l-1.8-4.7L4.5 9.5l4.7-1.8zM18 14l.9 2.1 2.1.9-2.1.9-.9 2.1-.9-2.1-2.1-.9 2.1-.9z'
		},
		{
			route: '/lab/essayer',
			label: 'Essayer',
			icon: 'M3 7h18v10H3zM6 10h1M9 10h1M12 10h1M15 10h1M18 10h1M8 14h8'
		},
		{
			route: '/lab/ergotype',
			product: 'trainer',
			icon: 'M12 21a8 8 0 1 0 0-16 8 8 0 0 0 0 16zM12 9v4l2.5 2.5M10 2h4'
		}
	],
	LEGACY_PAGES: {
		'/benchmarks': FORMER_BENCHMARKS,
		'/ergopti/benchmarks': FORMER_BENCHMARKS,
		'/editeur': {
			target: '/lab',
			anchors: {}
		},
		[`/${FORMER}-old`]: {
			target: `/${APP}`,
			anchors: {}
		},
		'/informations': FORMER_INFORMATIONS,
		'/ergopti/informations': FORMER_INFORMATIONS,
		'/ergopti/installation': FORMER_INSTALLATION,
		'/utilisation': {
			target: '/fr/download#layout',
			anchors: {
				...FORMER_INSTALLATION.anchors,
				keyboard_emulation: '/lab/essayer?layout=ergopti',
				'input-text': '/lab/essayer?layout=ergopti'
			}
		},
		'/ergopti/utilisation': {
			target: '/lab/essayer?layout=ergopti',
			anchors: {}
		},
		'/studio': {
			target: '/lab',
			anchors: {}
		},
		'/studio/comparer': {
			target: '/lab/comparer',
			anchors: {}
		},
		'/studio/optimiser': {
			target: '/lab/optimiser',
			anchors: {}
		},
		'/studio/essayer': {
			target: '/lab/essayer',
			anchors: {}
		},
		[`/${FORMER}`]: {
			target: `/${APP}`,
			anchors: {
				'ep-pourqui': `/${APP}/presentation`,
				'ep-ergopti': `/${APP}/presentation`,
				'ep-comparatif': `/${APP}/presentation`,
				'ep-hotstrings': `/${APP}/text-expansion`,
				'ep-perso-hotstrings': `/${APP}/text-expansion`,
				'ep-ia': `/${APP}/ai`,
				'ep-tapholds': `/${APP}/fonctionnalites`,
				'ep-raccourcis': `/${APP}/fonctionnalites`,
				'ep-trackpad': `/${APP}/fonctionnalites`,
				'ep-metriques': `/${APP}/fonctionnalites`,
				'ep-personnalisation': `/${APP}/settings`,
				'ep-confidentialite': `/${APP}/settings`,
				'ep-demarrer': `/${APP}/installation`,
				'ep-telecharger': `/${APP}/installation`,
				'ep-faq': `/${APP}/help`
			}
		},
		[`/${APP}/hotstrings`]: {
			target: `/${APP}/text-expansion`,
			anchors: {}
		},
		[`/${FORMER}/hotstrings`]: {
			target: `/${APP}/text-expansion`,
			anchors: {}
		},
		[`/${APP}/ia`]: {
			target: `/${APP}/ai`,
			anchors: {}
		},
		[`/${FORMER}/ia`]: {
			target: `/${APP}/ai`,
			anchors: {}
		},
		[`/${APP}/configuration`]: {
			target: `/${APP}/settings`,
			anchors: {}
		},
		[`/${FORMER}/configuration`]: {
			target: `/${APP}/settings`,
			anchors: {}
		},
		[`/${APP}/faq`]: {
			target: `/${APP}/help`,
			anchors: {}
		},
		[`/${FORMER}/faq`]: {
			target: `/${APP}/help`,
			anchors: {}
		},
		[`/${FORMER}/presentation`]: {
			target: `/${APP}/presentation`,
			anchors: {}
		},
		[`/${FORMER}/fonctionnalites`]: {
			target: `/${APP}/fonctionnalites`,
			anchors: {}
		},
		[`/${FORMER}/installation`]: {
			target: `/${APP}/installation`,
			anchors: {}
		}
	}
};

/** Every object of a tree. */
function objects(value) {
	if (!value || typeof value !== 'object') return [];
	return [value, ...Object.values(value).flatMap(objects)];
}

test('the map holds these pages', () => {
	for (const [name, expected] of Object.entries(EXPECTED))
		assert.deepEqual(site[name], expected, name);
});

test('the map cannot be changed by a reader', () => {
	for (const name of Object.keys(EXPECTED))
		for (const [index, object] of objects(site[name]).entries()) {
			// The legacy map itself is assembled from spreads and frozen as a whole.
			assert.ok(Object.isFrozen(object), `${name} object ${index}`);
		}
});

/** Runs a former page's script; the address it replaces the location with. */
function forward(from, { pathname = from, hash = '', search = '' } = {}) {
	const replaced = [];
	const window = {};
	const element = site.legacyForwardScript(from);
	assert.ok(element.startsWith('<script>'));
	assert.ok(element.endsWith('</script>'));
	const sandbox = withMutant({
		window,
		location: { pathname, hash, search, replace: (url) => replaced.push(url) }
	});
	vm.runInContext(element.slice('<script>'.length, -'</script>'.length), vm.createContext(sandbox));
	assert.equal(window.__ergoptiLegacyRedirect, true);
	assert.equal(replaced.length, 1);
	return replaced[0];
}

test('every former page forwards to its target, under any base and trailing slash', () => {
	for (const [from, { target }] of Object.entries(EXPECTED.LEGACY_PAGES))
		for (const pathname of [from, `${from}/`, `/dev${from}`, `/dev${from}//`]) {
			const base = pathname.startsWith('/dev') ? '/dev' : '';
			assert.equal(forward(from, { pathname }), base + target, pathname);
		}
});

test('the script carries the query and the anchor, and follows a moved anchor', () => {
	const at = (from, extra) => forward(from, extra);
	assert.equal(at('/studio', { search: '?layout=x' }), '/lab?layout=x');
	assert.equal(at('/studio', { hash: '#top' }), '/lab#top');
	assert.equal(at('/studio', { hash: '#' }), '/lab#');
	assert.equal(at(`/${FORMER}`, { hash: '#ep-ia' }), `/${APP}/ai#ep-ia`);
	assert.equal(at(`/${FORMER}`, { hash: '#ep-%69a' }), `/${APP}/ai#ep-%69a`);
	assert.equal(at(`/${FORMER}`, { hash: '#%' }), `/${APP}#%`);
	assert.equal(
		at('/utilisation', { hash: '#input-text', search: '?a=1' }),
		'/lab/essayer?layout=ergopti&a=1#input-text'
	);
	assert.equal(at('/utilisation', { search: '?a=1' }), '/fr/download?a=1#layout');
	// A link to a comparison still opens it, on the page's former text and keyboard.
	assert.equal(
		at('/benchmarks', { search: '?layouts=x' }),
		'/lab/comparer?layouts=x&corpus=fr_nemolivier&keyboard=iso'
	);
	assert.equal(at('/ergopti/utilisation', { search: '?a=1' }), '/lab/essayer?layout=ergopti&a=1');
	assert.equal(at('/ergopti/utilisation'), '/lab/essayer?layout=ergopti');
});

test('an unknown former page is refused', () => {
	assert.throws(() => site.legacyForwardScript('/nope'), {
		message: 'legacyForwardScript: unknown former page /nope'
	});
});

test('a route is resolved, its query kept as it is', () => {
	const resolve = (route) => `<${route}>`;
	assert.equal(site.resolveWithQuery('/lab', resolve), '</lab>');
	assert.equal(site.resolveWithQuery('/lab?a=1&b=2', resolve), '</lab>?a=1&b=2');
	assert.equal(site.resolveWithQuery('?a', resolve), '<>?a');
});

test('a section is its own page and the pages below it', () => {
	const within = site.isInSection;
	assert.equal(within('/lab', '/lab'), true);
	assert.equal(within('/lab/', '/lab'), true);
	assert.equal(within('/lab/comparer', '/lab'), true);
	assert.equal(within('/laboratory', '/lab'), false);
	assert.equal(within('/x/lab', '/lab'), false);
	assert.equal(within('/', '/'), true);
	assert.equal(within('', '/'), true);
	// Only the trailing slash is dropped.
	assert.equal(within('/a/b', '/a/b'), true);
});

test('an old anchor is found where it now lives', () => {
	const legacy = { target: '/t', anchors: { 'a b': '/moved' } };
	assert.equal(site.legacyTarget(legacy, ''), '/t');
	assert.equal(site.legacyTarget(legacy, '#'), '/t');
	assert.equal(site.legacyTarget(legacy, '#a%20b'), '/moved#a%20b');
	assert.equal(site.legacyTarget(legacy, 'a b'), '/moved#a%20b');
	assert.equal(site.legacyTarget(legacy, '#other'), '/t#other');
	assert.equal(site.legacyTarget(legacy, 'x#y'), '/t#x%23y');
});

await run('site-lib-site-navigation');
