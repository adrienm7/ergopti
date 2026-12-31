// tools/test/svelte-site/lib/site-lib-navigation.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Navigation Behavior
 * DESCRIPTION:
 * The routes of the site, the pages of its header and footer, and how a page's
 * route id becomes an address.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import products from '#manifest/products.json' with { type: 'json' };
import routes from '../fixtures/site-routes.json' with { type: 'json' };
import { openSite, run } from '../../../mutation/modules/svelte-site/index.mjs';

const APP = products.products.app.current.route;
/** The address of every page, by its name in ROUTES; {app} stands for the app's section. */
const EXPECTED = Object.fromEntries(
	Object.entries(routes).map(([name, route]) => [name, route.replace('{app}', APP)])
);

/** A route id becomes an address. */
function addresses(navigation) {
	assert.equal(navigation.addressOf('/(site)/[[lang=language]]/ergopti'), '/ergopti');
	assert.equal(navigation.addressOf('/(site)/[[lang=language]]'), '/');
	assert.equal(navigation.addressOf(undefined), '/');
	// Only the frame at the start of an id is left out of its address.
	assert.equal(navigation.addressOf('/a/(site)'), '/a/(site)');
	assert.equal(navigation.addressOf(null), '/');
	assert.equal(navigation.addressOf('/a/[slug]/b', { slug: 'x' }), '/a/x/b');
	assert.equal(navigation.addressOf('/a/[slug]'), '/a/[slug]');
	assert.equal(navigation.addressOf('/a/[slug=matcher]', { slug: 'x' }), '/a/x');
	assert.equal(navigation.isAt('/(site)/[[lang=language]]/ergopti', '/ergopti'), true);
	assert.equal(navigation.isAt('/(site)/[[lang=language]]/ergopti/plus', '/ergopti'), false);
	assert.equal(navigation.isUnder('/(site)/[[lang=language]]/ergopti/plus', '/ergopti'), true);
	assert.equal(navigation.isUnder('/(site)/[[lang=language]]/ergopti', '/ergopti'), false);
	assert.equal(navigation.isUnder(`/${APP}`, '/ergopti'), false);
}

/** The routes and the lists made from them. A change of an address breaks a link. */
function tables(navigation) {
	const { ROUTES } = navigation;
	// The address of every page another page links to: a change here breaks a link.
	assert.deepEqual({ ...ROUTES }, EXPECTED);
	assert.ok(Object.isFrozen(ROUTES));
	assert.deepEqual(
		navigation.LAB_TOOLS.map((tool) => ({ ...tool })),
		[
			{ name: 'lab' },
			{ name: 'labCompare', parts: ['labOptimize'] },
			{ name: 'labTry' },
			{ name: 'trainer' }
		]
	);
	assert.ok(Object.isFrozen(navigation.LAB_TOOLS));
	assert.deepEqual(Object.entries(navigation.COMPARISONS), [
		['layouts', '/compare'],
		['analyzers', '/compare/analyzers'],
		['optimizers', '/compare/optimizers'],
		['editors', '/compare/editors'],
		['apps', '/compare/apps'],
		['expanders', '/compare/text-expanders'],
		['remappers', '/compare/remappers'],
		['phones', '/compare/phone-keyboards'],
		['trainers', '/compare/trainers']
	]);
	assert.deepEqual(
		{ ...navigation.DOWNLOAD_PAGES },
		{
			windows: '/download/windows',
			macos: '/download/macos',
			linux: '/download/linux',
			android: '/download/android',
			ios: '/download/ios'
		}
	);
	assert.deepEqual(
		{ ...navigation.FEATURE_PAGES },
		Object.fromEntries(
			['windows', 'macos', 'linux', 'android', 'ios'].map((system) => [
				system,
				`${ROUTES.features}/${system}`
			])
		)
	);
	assert.ok(Object.isFrozen(navigation.FEATURE_PAGES));
	assert.ok(Object.isFrozen(navigation.COMPARISONS) && Object.isFrozen(navigation.DOWNLOAD_PAGES));
}

/** The header, the footer and the addresses outside the site. */
function menus(navigation) {
	const { ROUTES } = navigation;
	assert.deepEqual([...navigation.HEADER], ['app', 'layout', 'lab', 'learn', 'compare']);
	assert.deepEqual(
		[...navigation.FOOTER],
		[
			'app',
			'phone',
			'layout',
			'lab',
			'trainer',
			'playground',
			'download',
			'learn',
			'compare',
			'search',
			'developers',
			'docs',
			'changelog'
		]
	);
	const legal = ['notice', 'privacy', 'licences', 'accessibility'];
	assert.deepEqual([...navigation.LEGAL], navigation.LEGAL_PUBLISHED ? legal : ['accessibility']);
	for (const list of [navigation.HEADER, navigation.FOOTER, navigation.LEGAL])
		assert.ok(Object.isFrozen(list));
	const repository = 'https://github.com/adrienm7/ergopti';
	assert.equal(navigation.TRY_LAYOUT, `${ROUTES.labTry}?layout=ergopti`);
	assert.equal(navigation.REPOSITORY, repository);
	assert.equal(navigation.ISSUES, `${repository}/issues`);
	assert.equal(navigation.LATEST_RELEASE, `${repository}/releases/latest`);
	assert.equal(
		navigation.RELEASE_API,
		'https://api.github.com/repos/adrienm7/ergopti/releases/latest'
	);
	assert.equal(
		navigation.NEWEST_RELEASES_API,
		'https://api.github.com/repos/adrienm7/ergopti/releases?per_page=5'
	);
	assert.equal(navigation.RELEASES, `${repository}/releases`);
	assert.equal(navigation.DISCORD, 'https://discord.gg/ptxRzBqcQP');
	assert.deepEqual(
		{ ...navigation.COMMUNITY },
		{
			github: repository,
			discord: navigation.DISCORD
		}
	);
	assert.ok(Object.isFrozen(navigation.COMMUNITY));
}

/** Until the legal pages are approved, the footer keeps the accessibility page alone. */
async function unreviewedFooter() {
	const unreviewed = openSite({
		stubs: { '../content/legal/facts.json': { default: { reviewed: false } } }
	});
	const { LEGAL } = await unreviewed.import('lib/navigation.js');
	assert.deepEqual([...LEGAL], ['accessibility']);
}

await run('site navigation', async () => {
	await unreviewedFooter();
	const navigation = await openSite().import('lib/navigation.js');

	addresses(navigation);
	tables(navigation);
	menus(navigation);
});
