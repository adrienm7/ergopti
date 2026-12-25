// tools/test/svelte-site/lib/site-lib-navigation.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Navigation Behaviour
 * DESCRIPTION:
 * The routes of the site, the pages of its header and footer, and how a page's
 * route id becomes an address.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { openSite, run } from '../../../mutation/modules/svelte-site/index.mjs';

await run('site navigation', async () => {
	const navigation = await openSite().import('lib/navigation.js');
	const { ROUTES } = navigation;

	assert.equal(navigation.addressOf('/(site)/[[lang=language]]/ergopti'), '/ergopti');
	assert.equal(navigation.addressOf('/(site)/[[lang=language]]'), '/');
	assert.equal(navigation.addressOf(undefined), '/');
	assert.equal(navigation.addressOf(null), '/');
	assert.equal(navigation.addressOf('/a/[slug]/b', { slug: 'x' }), '/a/x/b');
	assert.equal(navigation.addressOf('/a/[slug]'), '/a/[slug]');
	assert.equal(navigation.isAt('/(site)/[[lang=language]]/ergopti', '/ergopti'), true);
	assert.equal(navigation.isAt('/(site)/[[lang=language]]/ergopti/plus', '/ergopti'), false);
	assert.equal(navigation.isUnder('/(site)/[[lang=language]]/ergopti/plus', '/ergopti'), true);
	assert.equal(navigation.isUnder('/(site)/[[lang=language]]/ergopti', '/ergopti'), false);
	assert.equal(navigation.isUnder('/ergoptia', '/ergopti'), false);

	// The address of every page another page links to: a change here breaks a link.
	assert.deepEqual(
		{ ...ROUTES },
		{
			home: '/',
			layout: '/ergopti',
			layoutPlus: '/ergopti/plus',
			app: '/ergoptia',
			expansion: '/ergoptia/text-expansion',
			variables: '/ergoptia/text-expansion/variables',
			keys: '/ergoptia/keys',
			actions: '/ergoptia/actions',
			ai: '/ergoptia/ai',
			statistics: '/ergoptia/statistics',
			settings: '/ergoptia/settings',
			help: '/ergoptia/help',
			playground: '/playground',
			lab: '/lab',
			labCompare: '/lab/comparer',
			labOptimize: '/lab/optimiser',
			labTry: '/lab/essayer',
			trainer: '/lab/ergotype',
			learn: '/learn',
			glossary: '/learn/glossary',
			blog: '/learn/blog',
			layouts: '/learn/layouts',
			compare: '/compare',
			compareApps: '/compare/apps',
			compareTrainers: '/compare/trainers',
			compareAnalyzers: '/compare/analyzers',
			compareOptimizers: '/compare/optimizers',
			compareEditors: '/compare/editors',
			compareExpanders: '/compare/text-expanders',
			compareRemappers: '/compare/remappers',
			download: '/download',
			downloadWindows: '/download/windows',
			downloadMacos: '/download/macos',
			downloadLinux: '/download/linux',
			developers: '/developers',
			docs: '/docs',
			accessibility: '/accessibility',
			notice: '/legal/notice',
			privacy: '/legal/privacy',
			licences: '/legal/licences',
			search: '/search',
			changelog: '/changelog',
			compromises: '/learn/blog/ergopti-known-compromises-in-key-placement',
			notFor: '/learn/blog/what-ergopti-is-not-built-for',
			scoring: '/learn/blog/how-ergopti-scores-a-layout'
		}
	);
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
		['trainers', '/compare/trainers']
	]);
	assert.deepEqual(
		{ ...navigation.DOWNLOAD_PAGES },
		{
			windows: '/download/windows',
			macos: '/download/macos',
			linux: '/download/linux'
		}
	);
	assert.ok(Object.isFrozen(navigation.COMPARISONS) && Object.isFrozen(navigation.DOWNLOAD_PAGES));

	assert.deepEqual([...navigation.HEADER], ['layout', 'app', 'lab', 'learn', 'compare', 'search']);
	assert.deepEqual(
		[...navigation.FOOTER],
		[
			'layout',
			'app',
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
	assert.equal(navigation.DISCORD, 'https://discord.gg/ptxRzBqcQP');
	assert.deepEqual(
		{ ...navigation.COMMUNITY },
		{
			github: repository,
			discord: navigation.DISCORD
		}
	);
	assert.ok(Object.isFrozen(navigation.COMMUNITY));
});
