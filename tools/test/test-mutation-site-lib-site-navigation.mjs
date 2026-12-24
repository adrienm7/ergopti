// tools/test/test-mutation-site-lib-site-navigation.mjs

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

import { load, run, test } from './support/site-lib-loader.mjs';

const { withMutant } = createRequire(import.meta.url)('./support/mutant-sandbox.cjs');
const site = await load('js/siteNavigation.js');

/** The map as the header, the home page and the redirects must read it. */
const EXPECTED = {
	PRODUCTS: [
		{
			id: 'disposition',
			route: '/ergopti',
			menuLabel: 'Ergopti',
			name: 'Disposition Ergopti',
			icon: 'img/logo/logo.svg',
			summary: 'La disposition clavier ergonomique qui rend la frappe plus fluide, plus rapide et plus confortable.'
		},
		{
			id: 'ergoptia',
			route: '/ergoptia',
			menuLabel: 'Ergoptia',
			name: 'Ergoptia',
			icon: 'img/logo/logo_simple.svg',
			summary: 'Le logiciel qui accélère la frappe : expansions de texte, touches tap-hold, raccourcis, statistiques de frappe et IA locale.'
		},
		{
			id: 'lab',
			route: '/lab',
			menuLabel: 'Lab',
			name: 'Ergopti Lab',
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
			summary: 'La disposition et ses principes : distances, SFBs, alternance, roulements, symboles.'
		},
		{
			route: '/lab/essayer',
			query: 'layout=ergopti',
			label: 'Essayer',
			summary: 'Taper avec la disposition dans le navigateur, dans Ergopti Lab.'
		},
		{
			route: '/ergopti/installation',
			label: 'Installation',
			summary: 'Télécharger et installer la disposition sur Windows, macOS et Linux.'
		},
		{
			route: '/ergopti/benchmarks',
			label: 'Benchmarks',
			summary: 'Comparer la disposition aux autres sur des corpus français, anglais et code.'
		},
		{
			route: '/ergopti/informations',
			label: 'Informations',
			summary: 'Genèse, autocritiques, historique des versions, licence et contact.'
		}
	],
	ERGOPTIA_PAGES: [
		{
			route: '/ergoptia',
			label: 'Aperçu',
			summary: ''
		},
		{
			route: '/ergoptia/presentation',
			label: 'Présentation',
			summary: 'Pour qui, ce qu’il ajoute à la disposition Ergopti et comment il se compare.'
		},
		{
			route: '/ergoptia/fonctionnalites',
			label: 'Fonctionnalités',
			summary: 'Tap-holds, raccourcis, gestes trackpad et métriques de frappe.'
		},
		{
			route: '/ergoptia/installation',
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
		'/benchmarks': {
			target: '/ergopti/benchmarks',
			anchors: {}
		},
		'/editeur': {
			target: '/lab',
			anchors: {}
		},
		'/ergopti-plus-old': {
			target: '/ergoptia',
			anchors: {}
		},
		'/informations': {
			target: '/ergopti/informations',
			anchors: {}
		},
		'/utilisation': {
			target: '/ergopti/installation',
			anchors: {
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
		'/ergopti-plus': {
			target: '/ergoptia',
			anchors: {
				'ep-pourqui': '/ergoptia/presentation',
				'ep-ergopti': '/ergoptia/presentation',
				'ep-comparatif': '/ergoptia/presentation',
				'ep-hotstrings': '/ergoptia/text-expansion',
				'ep-perso-hotstrings': '/ergoptia/text-expansion',
				'ep-ia': '/ergoptia/ai',
				'ep-tapholds': '/ergoptia/fonctionnalites',
				'ep-raccourcis': '/ergoptia/fonctionnalites',
				'ep-trackpad': '/ergoptia/fonctionnalites',
				'ep-metriques': '/ergoptia/fonctionnalites',
				'ep-personnalisation': '/ergoptia/settings',
				'ep-confidentialite': '/ergoptia/settings',
				'ep-demarrer': '/ergoptia/installation',
				'ep-telecharger': '/ergoptia/installation',
				'ep-faq': '/ergoptia/help'
			}
		},
		'/ergoptia/hotstrings': {
			target: '/ergoptia/text-expansion',
			anchors: {}
		},
		'/ergopti-plus/hotstrings': {
			target: '/ergoptia/text-expansion',
			anchors: {}
		},
		'/ergoptia/ia': {
			target: '/ergoptia/ai',
			anchors: {}
		},
		'/ergopti-plus/ia': {
			target: '/ergoptia/ai',
			anchors: {}
		},
		'/ergoptia/configuration': {
			target: '/ergoptia/settings',
			anchors: {}
		},
		'/ergopti-plus/configuration': {
			target: '/ergoptia/settings',
			anchors: {}
		},
		'/ergoptia/faq': {
			target: '/ergoptia/help',
			anchors: {}
		},
		'/ergopti-plus/faq': {
			target: '/ergoptia/help',
			anchors: {}
		},
		'/ergopti-plus/presentation': {
			target: '/ergoptia/presentation',
			anchors: {}
		},
		'/ergopti-plus/fonctionnalites': {
			target: '/ergoptia/fonctionnalites',
			anchors: {}
		},
		'/ergopti-plus/installation': {
			target: '/ergoptia/installation',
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
	assert.equal(at('/ergopti-plus', { hash: '#ep-ia' }), '/ergoptia/ai#ep-ia');
	assert.equal(at('/ergopti-plus', { hash: '#ep-%69a' }), '/ergoptia/ai#ep-%69a');
	assert.equal(at('/ergopti-plus', { hash: '#%' }), '/ergoptia#%');
	assert.equal(
		at('/utilisation', { hash: '#input-text', search: '?a=1' }),
		'/lab/essayer?layout=ergopti&a=1#input-text'
	);
	assert.equal(
		at('/utilisation', { search: '?a=1' }),
		'/ergopti/installation?a=1'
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

await run('test-mutation-site-lib-site-navigation');
