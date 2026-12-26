// tools/test/svelte-site/lib/site-lib-former-addresses.test.mjs

/**
 * ==============================================================================
 * MODULE: Former Addresses Behaviour
 * DESCRIPTION:
 * Where every address the site no longer has leads, by page and by anchor, and
 * what the forwarding script of such a page does with a visit's query and anchor.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import vm from 'node:vm';
import products from '../../../lib/products.cjs';
import { openSite, run } from '../../../mutation/modules/svelte-site/index.mjs';

const APP = `/${products.name('app', 'route')}`;
const page = (target, anchors = {}) => ({ target, anchors });

const APP_ANCHORS = {
	'ep-pourqui': APP,
	'ep-ergopti': '/ergopti/plus',
	'ep-comparatif': '/compare/text-expanders',
	'ep-hotstrings': `${APP}/text-expansion`,
	'ep-perso-hotstrings': `${APP}/text-expansion`,
	'ep-ia': `${APP}/ai`,
	'ep-tapholds': `${APP}/keys#tap-holds`,
	'ep-raccourcis': `${APP}/actions`,
	'ep-trackpad': `${APP}/keys#gestures`,
	'ep-metriques': `${APP}/statistics`,
	'ep-personnalisation': `${APP}/settings`,
	'ep-confidentialite': `${APP}/settings`,
	'ep-demarrer': '/download',
	'ep-telecharger': '/download',
	'ep-faq': `${APP}/help`
};

/** The app's former French sub-pages, under the app's route and its former one. */
const APP_PAGES = Object.fromEntries(
	Object.entries({
		presentation: APP,
		hotstrings: `${APP}/text-expansion`,
		ia: `${APP}/ai`,
		fonctionnalites: `${APP}/keys`,
		configuration: `${APP}/settings`,
		installation: '/download',
		faq: `${APP}/help`
	}).flatMap(([former, target]) =>
		[APP, '/ergopti-plus'].map((section) => [`${section}/${former}`, page(target, APP_ANCHORS)])
	)
);

const INFORMATIONS = page('/fr/learn/layouts/ergopti', {
	changelog: '/fr/learn/blog/what-changed-in-each-ergopti-version',
	licence: '/fr/learn/blog/ergopti-license-and-contact'
});
const SYSTEMS = {
	'windows-solutions': '/fr/download/windows#problems',
	'macos-solutions': '/fr/download/macos#problems',
	'linux-solutions': '/fr/download/linux#problems'
};
const TRY = '/fr/lab/essayer?layout=ergopti';

await run('former addresses', async () => {
	const navigation = await openSite().import('lib/js/siteNavigation.js');
	const { LEGACY_PAGES, legacyForwardScript, resolveWithQuery } = navigation;
	const { COMPARER_LINK_PARAMS } = await openSite().import('lib/js/comparerLink.js');

	const benchmarks = {
		...page('/fr/compare'),
		shared: {
			target: '/fr/lab/comparer',
			settings: [...COMPARER_LINK_PARAMS],
			defaults: 'corpus=fr_nemolivier&keyboard=iso'
		}
	};
	assert.deepEqual(JSON.parse(JSON.stringify(LEGACY_PAGES)), {
		'/benchmarks': benchmarks,
		'/ergopti/benchmarks': benchmarks,
		'/editeur': page('/fr/lab'),
		'/ergopti-plus-old': page(APP),
		'/informations': INFORMATIONS,
		'/ergopti/informations': INFORMATIONS,
		'/ergopti/installation': page('/fr/download#layout', SYSTEMS),
		'/utilisation': page('/fr/download#layout', {
			...SYSTEMS,
			keyboard_emulation: TRY,
			'input-text': TRY
		}),
		'/ergopti/utilisation': page(TRY),
		'/studio': page('/fr/lab'),
		'/studio/comparer': page('/fr/lab/comparer'),
		'/studio/optimiser': page('/fr/lab/optimiser'),
		'/studio/essayer': page('/fr/lab/essayer'),
		'/ergopti-plus': page(APP, APP_ANCHORS),
		...APP_PAGES,
		'/ergopti/presentation': page('/fr/ergopti'),
		'/accessibilite': page('/fr/accessibility')
	});
	for (const [from, legacy] of Object.entries(LEGACY_PAGES)) {
		assert.ok(Object.isFrozen(legacy) && Object.isFrozen(legacy.anchors), from);
		if (legacy.shared) assert.ok(Object.isFrozen(legacy.shared), from);
	}
	assert.ok(Object.isFrozen(LEGACY_PAGES));

	/** Where the script of a former page sends a visit. */
	const forwarded = (from, { search = '', hash = '', base = '' } = {}) => {
		const element = legacyForwardScript(from);
		assert.ok(element.startsWith('<script>') && element.endsWith('</script>'), element);
		let replaced;
		vm.runInNewContext(element.slice('<script>'.length, -'</script>'.length), {
			location: {
				pathname: `${base}${from}/`,
				search,
				hash,
				replace: (to) => (replaced = to)
			},
			decodeURIComponent
		});
		return replaced;
	};
	assert.equal(forwarded('/editeur', { base: '/dev' }), '/dev/fr/lab');
	assert.equal(forwarded('/benchmarks'), '/fr/compare');
	assert.equal(
		forwarded('/benchmarks', { search: '?other=1', hash: '#x' }),
		'/fr/compare?other=1#x'
	);
	for (const setting of ['corpus=a', 'blend=2'])
		assert.equal(
			forwarded('/benchmarks', { search: `?${setting}`, hash: '#h' }),
			`/fr/lab/comparer?${setting}&corpus=fr_nemolivier&keyboard=iso#h`
		);
	assert.equal(
		forwarded('/benchmarks', { search: '?a=1&tab=x' }),
		'/fr/lab/comparer?a=1&tab=x&corpus=fr_nemolivier&keyboard=iso'
	);
	assert.equal(forwarded('/studio/essayer', { search: '?layout=x' }), '/fr/lab/essayer?layout=x');
	assert.equal(forwarded('/ergopti/utilisation', { search: '?v=1' }), `${TRY}&v=1`);
	// The anchor names the tab's text area: the script keeps it.
	assert.equal(forwarded('/utilisation', { hash: '#input-text' }), `${TRY}#input-text`);
	assert.equal(
		forwarded('/ergopti/installation', { hash: '#macos-solutions', search: '?q=1' }),
		'/fr/download/macos?q=1#problems'
	);
	assert.equal(forwarded('/ergopti/installation'), '/fr/download#layout');
	assert.equal(forwarded('/ergopti/installation', { hash: '#else' }), '/fr/download#else');

	assert.throws(() => legacyForwardScript('/nowhere'), {
		message: 'legacyForwardScript: unknown former page /nowhere'
	});

	const resolved = (route) => `[${route}]`;
	assert.equal(resolveWithQuery('/a', resolved), '[/a]');
	assert.equal(resolveWithQuery('/a?b=1&c=?', resolved), '[/a]?b=1&c=?');
	assert.equal(resolveWithQuery('?b=1', resolved), '[]?b=1');
});
