// tools/test/svelte-site/lib/site-lib-addresses.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Addresses Behavior
 * DESCRIPTION:
 * The addresses the site hands to its frames, the sizes it reads from model
 * names, and the system and distribution it recognizes in a visitor.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { openSite, run } from '../../../mutation/modules/svelte-site/index.mjs';

/** The comparer's frame. */
async function comparerLinks(site) {
	const comparer = await site.import('lib/js/comparerLink.js');
	assert.ok(Object.isFrozen(comparer.COMPARER_LINK_PARAMS));
	const names = [
		'corpus',
		'keyboard',
		'format',
		'layouts',
		'details',
		'versus',
		'tab',
		'px',
		'py',
		'text',
		'blend'
	];
	assert.deepEqual([...comparer.COMPARER_LINK_PARAMS], names);
	assert.equal(comparer.comparerSrc('/c', { lang: 'fr', tab: 'a' }, ''), '/c?lang=fr&tab=a');
	// The visitor's values replace the defaults, unknown names are dropped, commas stay readable.
	assert.equal(
		comparer.comparerSrc('/c', { tab: 'a' }, '?tab=b&layouts=x,y&evil=1&text='),
		'/c?tab=b&layouts=x,y&text='
	);
	const every = names.map((name) => `${name}=${name}`).join('&');
	assert.equal(comparer.comparerSrc('/c', {}, `?${every}`), `/c?${every}`);
}

/** The page where a layout is tried. */
async function tryLinks(site) {
	const tries = await site.import('lib/js/tryLink.js');
	assert.equal(tries.TRY_LAYOUT_MESSAGE, 'ergopti-studio:try-layout');
	assert.equal(tries.TRY_DEFAULT_LAYOUT, 'ergopti');
	assert.deepEqual([...tries.TRY_ANCHORS], ['input-text', 'keyboard_emulation']);
	assert.ok(Object.isFrozen(tries.TRY_ANCHORS));
	assert.equal(tries.layoutSrc('/p', 'fr', '?layout=bepo&x=1'), '/p?lang=fr&layout=bepo');
	assert.equal(tries.layoutSrc('/p', 'en', '?layout='), '/p?lang=en');
	assert.equal(tries.layoutSrc('/p', 'en', ''), '/p?lang=en');
	assert.equal(tries.trySrc('/p', 'en', '', '#input-text'), '/p?lang=en#input-text');
	assert.equal(tries.trySrc('/p', 'en', '', 'keyboard_emulation'), '/p?lang=en#keyboard_emulation');
	for (const hash of ['', '#other', 'x#input-text', '#input-text-2'])
		assert.equal(tries.trySrc('/p', 'en', '', hash), '/p?lang=en', hash);
}

/** The size a model's name tells. */
async function modelSizes(site) {
	const { parseParams } = await site.import('lib/js/paramCount.js');
	for (const [raw, billions] of [
		['7B', 7],
		['7', 7],
		['1.5 b', 1.5],
		['500M', 0.5],
		['135 m', 0.135],
		['270K', 0.00027],
		['about 2B', 2],
		['12b-instruct', 12],
		['none', 0],
		['', 0]
	])
		assert.equal(parseParams(raw), billions, raw);
	for (const raw of [undefined, null, 7]) assert.equal(parseParams(raw), 0, String(raw));
}

/** The system and the distribution of a visitor. */
async function visitors(site) {
	const system = await site.import('lib/js/visitorSystem.js');
	assert.deepEqual(
		[...system.VISITOR_SYSTEMS],
		['windows', 'macos', 'linux', 'android', 'ios', 'arm', 'phone']
	);
	assert.ok(Object.isFrozen(system.VISITOR_SYSTEMS));
	assert.equal(system.DISTRIBUTION_STORAGE_KEY, 'ergopti-distribution');
	const of = (userAgent, extra = {}) =>
		system.visitorSystem({ userAgent, ...extra }, () => ({ matches: extra.finger === true }));
	assert.equal(of('x Android y'), 'android');
	// Chrome on Android asking for the desktop site names no Android in its agent.
	assert.equal(of('X11; Linux x86_64', { userAgentData: { platform: 'Android' } }), 'android');
	for (const agent of ['iPhone', 'iPad', 'iPod']) assert.equal(of(agent), 'ios', agent);
	assert.equal(of('Windows NT Mobile'), 'phone');
	assert.equal(of('Windows NT 10', { userAgentData: { mobile: true } }), 'phone');
	assert.equal(of('Windows NT 10', { userAgentData: { mobile: false } }), 'windows');
	assert.equal(of('(Macintosh; Intel)'), 'macos');
	assert.equal(of('(Macintosh; Intel)', { maxTouchPoints: 1 }), 'macos');
	assert.equal(of('(Macintosh; Intel)', { maxTouchPoints: 2 }), 'ios');
	assert.equal(of('X11; Linux', { maxTouchPoints: 2, finger: true }), 'android');
	assert.equal(of('X11; Linux', { maxTouchPoints: 2 }), 'linux');
	assert.equal(of('X11; Linux x86_64'), 'linux');
	assert.equal(of('X11; Linux x86_64', { platform: 'Linux x86_64' }), 'linux');
	assert.equal(of('X11; Linux aarch64'), 'arm');
	assert.equal(of('X11; Linux', { platform: 'Linux ARMv7' }), 'arm');
	for (const agent of [
		'CrOS Linux',
		'Tizen Linux',
		'Web0S Linux',
		'SMART-TV Linux',
		'FreeBSD',
		'x'
	])
		assert.equal(of(agent), '', agent);
	const distribution = (userAgent) => system.visitorDistribution({ userAgent });
	for (const name of ['Ubuntu', 'Fedora', 'Debian'])
		assert.equal(distribution(`X11; ${name}; Linux x86_64`), name.toLowerCase());
	assert.equal(distribution('X11; Linux x86_64'), '');
	assert.equal(distribution('Ubuntu'), '');
}

await run('site addresses', async () => {
	const site = openSite();

	await comparerLinks(site);
	await tryLinks(site);
	await modelSizes(site);
	await visitors(site);
});
