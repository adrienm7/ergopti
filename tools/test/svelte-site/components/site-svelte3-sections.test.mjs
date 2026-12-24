// tools/test/svelte-site/components/site-svelte3-sections.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Page Sections Mutation Tests
 * DESCRIPTION:
 * Renders the catalogue, downloads, home rows, Linux chooser and tap-hold
 * components with a translator that writes each key and its values, so the
 * markup shows exactly what each component asks of its data and its words.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import {
	componentStub,
	elements,
	openSite,
	run
} from '../../../mutation/modules/svelte-site/index.mjs';
import siteNames from '../support/site-names.cjs';

const { APP_PACKAGE } = siteNames;

/** A word of the fake catalogue: its key, then its values when it has some. */
const t = (key, values) => (values === undefined ? key : `${key}${JSON.stringify(values)}`);
const words = {
	pageTranslator: () => ({ t, locale: 'en-GB', link: (route) => ({ href: `/link${route}` }) })
};
const stubs = {
	'#lib/i18n/page.js': words,
	'$app/paths': { asset: (file) => `/asset(${file})`, resolve: (route) => route }
};

const texts = (html, name) => elements(html, name).map((element) => element.text);
const attributes = (html, name, key) =>
	elements(html, name).map((element) => element.attributes[key]);
const scripts = (head) => attributes(head, 'script', 'src');

/** Catalogue: the entries with a note first, their facts and their sources. */
async function catalogue(site) {
	const entry = (id, more = {}) => ({
		id,
		name: `Name ${id}`,
		sources: [`https://${id}.test/1`],
		version: '1.0',
		released: null,
		price: null,
		read: '2026-05-06',
		note: null,
		...more
	});
	const note = (more = {}) => ({ summary: '', better: ['b1'], differ: ['d1'], ...more });
	const { html } = await site.render('lib/components/site/Catalogue.svelte', {
		entries: [
			entry('a'),
			entry('b', {
				note: note({ summary: 'Sum', better: ['b1', 'b2'], differ: ['d1', 'd2'] }),
				released: '2026-03-04',
				price: 'Free',
				sources: ['https://b.test/1', 'https://b.test/2']
			}),
			entry('c', { version: null, released: '2026-03-04', price: '9 €' }),
			entry('d', { note: note() })
		]
	});
	const read = `compare.read_on{"date":"6 May 2026"}`;
	assert.deepEqual(
		elements(html, 'li')
			.filter((item) => item.attributes.class === 'card')
			.map((item) => item.attributes.id),
		['b', 'd', 'a', 'c']
	);
	assert.deepEqual(
		elements(html, 'p')
			.filter((paragraph) => paragraph.attributes.class === 'facts')
			.map((paragraph) => paragraph.text),
		[
			`compare.released{"version":"1.0","date":"4 Mar 2026"} · Free · ${read}`,
			`1.0 · ${read}`,
			`1.0 · ${read}`,
			`compare.undated · 9 € · ${read}`
		]
	);
	assert.deepEqual(texts(html, 'summary'), [
		'compare.details',
		'compare.details',
		'compare.source',
		'compare.source'
	]);
	const sides = ['compare.better', 'compare.differ', 'compare.source'];
	assert.deepEqual(texts(html, 'h4'), [...sides, ...sides]);
	assert.deepEqual(
		texts(html, 'p').filter((text) => !text.includes('compare.')),
		['Sum']
	);
	assert.deepEqual(texts(html, 'h3'), ['Name b', 'Name d', 'Name a', 'Name c']);
	assert.deepEqual(attributes(html, 'a', 'href'), [
		'https://b.test/1',
		'https://b.test/2',
		'https://d.test/1',
		'https://a.test/1',
		'https://c.test/1'
	]);
	for (const line of ['b1', 'b2', 'd1', 'd2']) assert.ok(texts(html, 'li').includes(line), line);
}

/** Downloads: a file link everywhere but on Linux, whose page asks the distribution. */
async function downloads(site) {
	const { html, head } = await site.render('lib/components/site/Downloads.svelte', {
		systems: [
			{
				id: 'windows',
				app: 'https://files.test/a.exe',
				files: ['a.exe', 'b.exe'],
				status: 'beta',
				gaps: ['one', 'two', 'one']
			},
			{ id: 'linux', app: 'https://files.test/x', files: ['x'], status: null, gaps: [] }
		]
	});
	assert.deepEqual(scripts(head), ['/asset(js/downloads.js)']);
	const [list] = elements(html, 'ul');
	assert.equal(
		list.attributes['data-release'],
		'https://api.github.com/repos/adrienm7/ergopti/releases/latest'
	);
	assert.equal(list.attributes['data-locale'], 'en-GB');
	assert.deepEqual(texts(html, 'h3'), ['platforms.windows beta', 'platforms.linux']);
	assert.deepEqual(texts(html, 'span'), ['beta']);
	assert.deepEqual(
		elements(html, 'a').map(({ attributes: a, text }) => [a.href, a['data-files'], text]),
		[
			['https://files.test/a.exe', 'a.exe b.exe', 'app.download.windows.action'],
			['/link/download/windows', undefined, 'app.download.windows.steps'],
			['/link/download/linux', undefined, 'app.download.linux.action'],
			['https://github.com/adrienm7/ergopti/releases/latest', undefined, 'app.download.all']
		]
	);
	assert.deepEqual(texts(html, 'p'), [
		'app.download.windows.detail',
		'app.download.windows.note',
		'app.download.windows.steps',
		'app.download.linux.detail',
		'app.download.linux.note',
		'app.download.all'
	]);
	assert.deepEqual(texts(html, 'summary'), ['app.download.gaps{"count":3}']);
	assert.deepEqual(
		elements(html, 'details').flatMap((details) => texts(details.inner, 'li')),
		['one', 'two']
	);
}

/** Home rows: four keys for the left hand, the rest for the right one. */
async function homeRows(site) {
	const { html } = await site.render('lib/components/site/HomeRows.svelte', {
		rows: [{ name: 'One', keys: ['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h', 'i'], value: '42' }]
	});
	assert.deepEqual(
		elements(html, 'site-stub').map((stub) => JSON.parse(stub.attributes['data-props'])),
		[{ keys: ['a', 'b', 'c', 'd'] }, { keys: ['e', 'f', 'g', 'h', 'i'] }]
	);
	assert.deepEqual(texts(html, 'h3'), ['layout.rest.title']);
	assert.deepEqual(texts(html, 'h4'), ['One']);
	assert.deepEqual(texts(html, 'p').slice(1), [
		'layout.rest.share{"value":"42"}',
		'layout.rest.note'
	]);
}

/** One way to install for two distributions, one by command and one for the others. */
function linuxMethods() {
	const method = (id, more) => ({
		id,
		names: [],
		href: null,
		command: null,
		answers: [],
		distributions: [],
		...more
	});
	return [
		method('deb', {
			names: ['a.deb', 'b.deb'],
			href: 'https://files.test/a.deb',
			answers: ['debian', 'ubuntu'],
			distributions: [
				{ id: 'debian', name: 'Debian' },
				{ id: 'ubuntu', name: 'Ubuntu' }
			]
		}),
		method('aur', {
			command: `yay -S ${APP_PACKAGE}`,
			answers: ['arch'],
			distributions: [{ id: 'arch', name: 'Arch' }]
		}),
		method('image', { answers: ['other', 'spare'] })
	];
}

/** Linux chooser: every distribution once, and one card for each way to install. */
async function linuxChooser(site) {
	const { html, head } = await site.render('lib/components/site/LinuxChooser.svelte', {
		style: '<style id="chosen">a{}</style>',
		find: 'cat /etc/os-release',
		methods: linuxMethods()
	});
	assert.deepEqual(scripts(head), ['/asset(js/downloads.js)', '/asset(js/distribution.js)']);
	assert.deepEqual(attributes(head, 'style', 'id'), ['chosen']);
	assert.deepEqual(
		elements(html, 'option').map((option) => [option.attributes.value, option.text]),
		[
			['', 'download.linux.every'],
			['debian', 'Debian'],
			['ubuntu', 'Ubuntu'],
			['arch', 'Arch'],
			['other', 'download.linux.other']
		]
	);
	const [section] = elements(html, 'section');
	assert.equal(
		section.attributes['data-release'],
		'https://api.github.com/repos/adrienm7/ergopti/releases/latest'
	);
	assert.equal(section.attributes['data-locale'], 'en-GB');
	assert.deepEqual(attributes(html, 'article', 'data-distributions'), [
		'debian ubuntu',
		'arch',
		'other spare'
	]);
	assert.deepEqual(texts(html, 'h2'), ['Debian, Ubuntu', 'Arch', 'download.linux.other_name']);
	assert.deepEqual(
		elements(html, 'a').map(({ attributes: a, text }) => [a.href, a['data-files'], text]),
		[['https://files.test/a.deb', 'a.deb b.deb', 'download.linux.methods.deb.action']]
	);
	const card = (id) => [
		`download.linux.methods.${id}.update`,
		`download.linux.methods.${id}.tested`
	];
	// The second paragraph is the select and the third the empty live region.
	assert.deepEqual(
		texts(html, 'p').filter((_, index) => index !== 1),
		[
			'download.linux.arm',
			'',
			'download.linux.find',
			'download.linux.methods.deb.text',
			...card('deb'),
			'download.linux.methods.aur.text',
			'download.linux.methods.aur.command',
			...card('aur'),
			'download.linux.methods.image.text',
			...card('image')
		]
	);
	assert.deepEqual(texts(html, 'strong'), ['download.linux.question']);
	assert.deepEqual(texts(html, 'summary'), ['download.linux.unsure']);
	assert.deepEqual(texts(html, 'code'), ['cat /etc/os-release', `yay -S ${APP_PACKAGE}`]);
	assert.deepEqual(attributes(html, 'p', 'data-shown').filter(Boolean), [
		'download.linux.shown{"name":"%"}'
	]);
}

/** Tap-hold: two keys, each with what a tap and a hold do. */
async function tapHold(site) {
	const { html, head } = await site.render('lib/components/site/TapHold.svelte', {
		threshold: 175
	});
	assert.deepEqual(scripts(head), ['/asset(js/taphold.js)']);
	assert.deepEqual(attributes(html, 'ul', 'data-threshold'), ['175']);
	assert.deepEqual(texts(html, 'kbd'), ['app.taphold.caps', 'app.taphold.alt']);
	assert.deepEqual(attributes(html, 'div', 'data-role'), ['tap', 'hold', 'tap', 'hold']);
	const roles = ['app.taphold.tap', 'app.taphold.hold'];
	assert.deepEqual(texts(html, 'dt'), [...roles, ...roles]);
	assert.deepEqual(texts(html, 'dd'), [
		'app.taphold.caps_tap',
		'app.taphold.caps_hold',
		'app.taphold.alt_tap',
		'app.taphold.alt_hold'
	]);
}

await run('site page sections', async () => {
	const site = openSite({
		stubs: { ...stubs, 'lib/components/site/Keys.svelte': componentStub('keys') }
	});
	for (const check of [catalogue, downloads, homeRows, linuxChooser, tapHold]) await check(site);
});
