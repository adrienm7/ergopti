// tools/test/svelte-site/lib/site-lib-former-addresses.test.mjs

/**
 * ==============================================================================
 * MODULE: Former Addresses Behavior
 * DESCRIPTION:
 * Where every address the site no longer has leads, by page and by anchor, and
 * what the forwarding script of such a page does with a visit's query and anchor.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import vm from 'node:vm';
import products from '../../../lib/product/products.cjs';
import { openSite, run } from '../../../mutation/modules/svelte-site/index.mjs';

const APP = `/${products.name('app', 'route')}`;
/** The app's address before it was renamed: it still forwards. */
const FORMER = `/${products.manifest.products.app.former[0].route}`;
const TRY = '/fr/lab/essayer?layout=ergopti';

/** « name address » lines as an object, `~` standing for the app's address. */
const table = (text) =>
	Object.fromEntries(
		text
			.trim()
			.split('\n')
			.map((line) => line.trim().replaceAll('~', APP).split(' '))
	);
const page = (target, anchors = {}) => ({ target: target.replace('~', APP), anchors });

/** Where each anchor of the app's former pages is now. */
const APP_ANCHORS = table(`
	ep-pourqui ~
	ep-ergopti /ergopti/plus
	ep-comparatif /compare/text-expanders
	ep-hotstrings ~/text-expansion
	ep-perso-hotstrings ~/text-expansion
	ep-ia ~/ai
	ep-tapholds ~/keys#tap-holds
	ep-raccourcis ~/actions
	ep-trackpad ~/keys#gestures
	ep-metriques ~/statistics
	ep-personnalisation ~/settings
	ep-confidentialite ~/settings
	ep-demarrer /download
	ep-telecharger /download
	ep-faq ~/help
`);

/** The app's former French sub-pages, under the app's route and its former one. */
const APP_PAGES = Object.fromEntries(
	Object.entries(
		table(`
			presentation ~
			hotstrings ~/text-expansion
			ia ~/ai
			fonctionnalites ~/keys
			configuration ~/settings
			installation /download
			faq ~/help
		`)
	).flatMap(([name, target]) =>
		[APP, FORMER].map((section) => [`${section}/${name}`, page(target, APP_ANCHORS)])
	)
);

const INFORMATIONS = page(
	'/fr/learn/layouts/ergopti',
	table(`
		changelog /fr/learn/blog/what-changed-in-each-ergopti-version
		licence /fr/learn/blog/ergopti-license-and-contact
	`)
);
const SYSTEMS = table(`
	windows-solutions /fr/download/windows#problems
	macos-solutions /fr/download/macos#problems
	linux-solutions /fr/download/linux#problems
`);

/** Every former address that is not one of the app's sub-pages. */
function formerPages(shared) {
	const benchmarks = { ...page('/fr/compare'), shared };
	const addresses = {
		'/benchmarks': benchmarks,
		'/ergopti/benchmarks': benchmarks,
		'/editeur': page('/fr/lab'),
		'/informations': INFORMATIONS,
		'/ergopti/informations': INFORMATIONS,
		'/ergopti/installation': page('/fr/download#layout', SYSTEMS),
		'/utilisation': page('/fr/download#layout', {
			...SYSTEMS,
			keyboard_emulation: TRY,
			'input-text': TRY
		}),
		'/ergopti/utilisation': page(TRY),
		'/ergopti/presentation': page('/fr/ergopti'),
		'/accessibilite': page('/fr/accessibility'),
		[`${FORMER}-old`]: page('~'),
		[FORMER]: page('~', APP_ANCHORS)
	};
	for (const tab of ['', '/comparer', '/optimiser', '/essayer'])
		addresses[`/studio${tab}`] = page(`/fr/lab${tab}`);
	return addresses;
}

/** Where the inline script of a former page sends a visit. */
function forwarder({ legacyForwardScript }) {
	return (from, { search = '', hash = '', base = '' } = {}) => {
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
}

/** Every former address leads where this says, and none can be changed. */
function checkTable({ LEGACY_PAGES }, settings) {
	const shared = {
		target: '/fr/lab/comparer',
		settings,
		defaults: 'corpus=fr_nemolivier&keyboard=iso'
	};
	assert.deepEqual(JSON.parse(JSON.stringify(LEGACY_PAGES)), {
		...formerPages(shared),
		...APP_PAGES
	});
	for (const [from, legacy] of Object.entries(LEGACY_PAGES)) {
		assert.ok(Object.isFrozen(legacy) && Object.isFrozen(legacy.anchors), from);
		if (legacy.shared) assert.ok(Object.isFrozen(legacy.shared), from);
	}
	assert.ok(Object.isFrozen(LEGACY_PAGES));
}

await run('former addresses', async () => {
	const navigation = await openSite().import('lib/js/siteNavigation.js');
	const { legacyForwardScript, resolveWithQuery } = navigation;
	const { COMPARER_LINK_PARAMS } = await openSite().import('lib/js/comparerLink.js');
	checkTable(navigation, [...COMPARER_LINK_PARAMS]);
	const forwarded = forwarder(navigation);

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
