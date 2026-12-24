// tools/test/svelte-site/components/site-svelte6-cards.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Card Components Mutation Tests
 * DESCRIPTION:
 * Renders the community links, the feature table, the live board, the main
 * download and the section frame with a translator that echoes its keys, and
 * reads every address, word and branch computed from their data.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import {
	componentStub,
	elements,
	openSite,
	run,
	snippet
} from '../../../mutation/modules/svelte-site/index.mjs';

const TRANSLATOR = {
	pageTranslator: () => ({
		t: (key, values) => (values ? `${key}${JSON.stringify(values)}` : `[${key}]`),
		link: (route) => ({ href: `L:${route}`, hreflang: 'en' })
	})
};

/** A site whose pages speak in keys. */
const open = (stubs = {}) => openSite({ stubs: { 'lib/i18n/page.js': TRANSLATOR, ...stubs } });

/** The attributes and words of every anchor. */
const anchors = (html) => elements(html, 'a').map((a) => ({ ...a.attributes, text: a.text }));

/** Community links: one per entry, with its mark and its translated name. */
async function community() {
	const site = open({
		'lib/navigation.js': { COMMUNITY: { hub: 'https://h', chat: 'https://c' } }
	});
	const { html } = await site.render('lib/components/site/CommunityLinks.svelte');
	assert.deepEqual(anchors(html), [
		{ href: 'https://h', rel: 'external', text: '[community.hub.name]' },
		{ href: 'https://c', rel: 'external', text: '[community.chat.name]' }
	]);
	assert.deepEqual(
		elements(html, 'use').map((use) => use.attributes.href),
		['#icon-hub', '#icon-chat']
	);
}

/** The feature table: headings, rows and the three kinds of cell. */
async function featureTable() {
	const site = open({ 'lib/components/site/Scroller.svelte': componentStub('scroller') });
	const { html } = await site.render('lib/components/site/FeatureTable.svelte', {
		label: 'Matrix',
		features: ['ai', 'sync', 'free'],
		entries: [
			{
				id: 'one',
				name: 'One',
				systems: ['Windows', 'Linux'],
				features: { ai: 'yes', sync: 'no', free: null }
			},
			{
				id: 'two',
				name: 'Two',
				systems: ['macOS'],
				features: { ai: null, sync: 'yes', free: 'partial' }
			}
		]
	});
	assert.equal(elements(html, 'site-stub')[0].attributes['data-props'], '{"label":"Matrix"}');
	assert.deepEqual(
		elements(html, 'th').map((th) => [th.attributes.scope, th.text]),
		[
			['col', '[compare.table.name]'],
			['col', '[compare.table.systems]'],
			['col', '[compare.features.ai]'],
			['col', '[compare.features.sync]'],
			['col', '[compare.features.free]'],
			['row', 'One'],
			['row', 'Two']
		]
	);
	assert.deepEqual(anchors(html), [
		{ class: 'title-link', href: '#one', text: 'One' },
		{ class: 'title-link', href: '#two', text: 'Two' }
	]);
	assert.deepEqual(
		elements(html, 'td').map((td) => [td.attributes.class ?? '', td.text]),
		[
			['', 'Windows, Linux'],
			['yes', '[compare.table.yes]'],
			['', '[compare.table.no]'],
			['', '–'],
			['', 'macOS'],
			['', '–'],
			['yes', '[compare.table.yes]'],
			['', '[compare.table.partial]']
		]
	);
	assert.deepEqual(
		elements(html, 'abbr').map((abbr) => abbr.attributes.title),
		['[compare.table.unknown]', '[compare.table.unknown]']
	);
}

/** The live board: the module in the head, the addresses under the base path. */
async function liveBoard() {
	const site = openSite({
		base: '/dev',
		stubs: {
			'lib/i18n/page.js': TRANSLATOR,
			'lib/components/site/Drawing.svelte': componentStub('drawing')
		}
	});
	const { html, head } = await site.render('lib/components/site/LiveBoard.svelte', { svg: '<s/>' });
	const scripts = elements(head, 'script').map((script) => script.attributes);
	assert.deepEqual(scripts, [{ type: 'module', src: '/dev/js/keyviz.js' }]);
	const figure = elements(html, 'figure')[0].attributes;
	assert.equal(figure['data-live-board'], '/dev/js/keyviz/index.js');
	assert.equal(figure['data-layout'], '[developers.keyviz.layout]');
	assert.equal(
		elements(html, 'site-stub')[0].attributes['data-props'],
		JSON.stringify({ svg: '<s/>', label: '[developers.keyviz.drawing]' })
	);
	assert.equal(elements(html, 'h2')[0].text, '[developers.keyviz.title]');
	assert.deepEqual(
		elements(html, 'p').map((p) => p.text),
		['[developers.keyviz.lead]', '[developers.keyviz.other]']
	);
}

/** The main download: every answer, away from and on the download page. */
async function mainDownload() {
	const site = open();
	const component = 'lib/components/site/MainDownload.svelte';
	const answer = (id, href, hreflang = 'en') => ({
		class: 'button',
		'data-for': id,
		href,
		...(hreflang && { hreflang }),
		text: `[download.main.${id}]`
	});
	const systems = [
		answer('windows', '/setup.exe', ''),
		answer('macos', 'L:/download/macos'),
		answer('linux', 'L:/download/linux'),
		answer('arm', 'L:/download/linux')
	];

	const elsewhere = await site.render(component, { windows: '/setup.exe' });
	assert.deepEqual(anchors(elsewhere.html), [
		answer('any', 'L:/download'),
		...systems,
		answer('phone', 'L:/download')
	]);

	const address = 'https://ergopti.fr/download?a=1&b=é';
	const here = await site.render(component, { windows: '/setup.exe', address });
	const mail = `mailto:?subject=${encodeURIComponent('[products.app]')}&body=${encodeURIComponent(address)}`;
	assert.deepEqual(anchors(here.html), [
		...systems,
		{ class: 'button', 'data-for': 'phone', href: mail, text: '[download.main.send]' }
	]);
}

/** The section frame: its tone, its id, its optional lead and children. */
async function section() {
	const site = open();
	const component = 'lib/components/site/Section.svelte';
	const bare = await site.render(component, { kicker: 'K', title: 'T' });
	const [frame] = elements(bare.html, 'section');
	assert.equal(frame.attributes.class.trim(), 'band');
	assert.equal(frame.attributes.id, undefined);
	assert.deepEqual(
		elements(bare.html, 'p').map((p) => [p.attributes.class, p.text]),
		[['kicker', 'K']]
	);
	assert.equal(elements(bare.html, 'h2')[0].text, 'T');
	assert.equal(elements(bare.html, 'b').length, 0);

	const full = await site.render(component, {
		kicker: 'K',
		title: 'T',
		lead: 'L',
		tone: 'alt',
		id: 'x',
		children: snippet('<b>body</b>')
	});
	const [filled] = elements(full.html, 'section');
	assert.equal(filled.attributes.class, 'band alt');
	assert.equal(filled.attributes.id, 'x');
	assert.deepEqual(
		elements(full.html, 'p').map((p) => [p.attributes.class, p.text]),
		[
			['kicker', 'K'],
			['lead', 'L']
		]
	);
	assert.equal(elements(full.html, 'b')[0].text, 'body');
}

await run('site card components', async () => {
	for (const check of [community, featureTable, liveBoard, mainDownload, section]) await check();
});
