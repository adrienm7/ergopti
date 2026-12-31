// tools/test/svelte-site/components/component-page-downloads.test.mjs

/**
 * ==============================================================================
 * MODULE: Download, Search And Playground Page Tests
 * DESCRIPTION:
 * The pages a visitor acts on: which file each system gets, the search form
 * and the live playground, with the words and addresses their scripts read.
 * ==============================================================================
 */

import { run } from '../../../mutation/modules/svelte-site/index.mjs';
import products from '../../../lib/product/products.cjs';
import {
	assert,
	byAttribute,
	classes,
	elements,
	given,
	MARKED_PATHS,
	hrefs,
	only,
	renderPage,
	stubsOf,
	texts
} from '../support/component-page.mjs';

/** The data of the download page. */
const DOWNLOAD = {
	head: '<meta data-download content="x">',
	version: '1.2.3',
	day: '2026-05-04',
	address: 'https://site.test/download',
	main: { windows: '/w.exe', stage: ' (beta)' },
	printables: [['letters', 'files/letters.pdf']],
	systems: [
		{ id: 'linux', app: '/l', files: ['l'], layout: '/d/layout.tar.gz', command: 'curl it | sh' },
		{ id: 'windows', app: '/w.exe', files: ['w.exe'], layout: '/d/w/kbd.zip', command: null },
		{ id: 'macos', app: '/m', files: ['m'], layout: '/m.bundle', command: null },
		{ id: 'android', app: '/all', files: ['a.apk'], layout: null, command: null }
	]
};
const PAGE_STUBS = ['Community', 'Downloads', 'MainDownload', 'PageTitle', 'Section', 'Ideas'];

/** The head of the page, the release read and the file for the visitor's system. */
async function downloadTop() {
	const page = await renderPage('download', { data: DOWNLOAD, stubbed: PAGE_STUBS });
	const { out, head, t, date } = page;
	assert.equal(elements(head, 'meta')[0].attributes['data-download'], '');
	assert.deepEqual(given(out, 'PageTitle'), [
		{
			kicker: t('download.release', { version: '1.2.3', date: date('2026-05-04') }),
			title: t('download.heading'),
			lead: t('download.lead')
		}
	]);
	assert.deepEqual(given(out, 'MainDownload'), [
		{ ...DOWNLOAD.main, address: 'https://site.test/download' }
	]);
	assert.equal(byAttribute(out, 'small', 'data-for', 'phone').text, t('download.phone'));
	assert.deepEqual(given(out, 'Downloads'), [{ systems: DOWNLOAD.systems }]);
	assert.equal(given(out, 'Community').length, 1);
	downloadSections(out, t);
}

/** Each section's words, and the two limits the page ends with. */
function downloadSections(out, t) {
	assert.deepEqual(given(out, 'Section'), [
		{ id: 'app', tone: 'alt', kicker: t('download.app.kicker'), title: t('products.app') },
		{
			id: 'layout',
			kicker: t('download.layout.kicker'),
			title: t('products.layout'),
			lead: t('download.layout.lead')
		},
		{
			id: 'problems',
			tone: 'alt',
			kicker: t('download.problems.kicker'),
			title: t('download.problems.hub'),
			lead: t('download.problems.lead')
		},
		{ tone: 'night', kicker: t('home.limits.kicker'), title: t('home.limits.title') }
	]);
	assert.deepEqual(given(out, 'Ideas'), [
		{ path: 'home.limits.items', ids: ['signature', 'phone'], pairs: true }
	]);
}

/** The layout's file for each system, with its steps and its command where it has one. */
async function downloadLayout() {
	const { out, t, list } = await renderPage('download', {
		language: 'fr',
		data: DOWNLOAD,
		stubbed: PAGE_STUBS
	});
	const cards = elements(out, 'li').filter((li) => classes(li).includes('card'));
	assert.deepEqual(
		cards.map((card) => card.attributes.id),
		['linux', 'windows', 'macos']
	);
	const [linux, windows] = cards;
	assert.equal(only(linux.inner, 'h3').text, t('platforms.linux'));
	assert.deepEqual(texts(linux.inner, 'li'), list('download.steps.linux'));
	assert.equal(only(linux.inner, 'code').text, 'curl it | sh');
	const files = only(linux.inner, 'a');
	assert.equal(files.attributes.href, '/d/layout.tar.gz');
	assert.equal(files.attributes['data-files'], 'layout.tar.gz');
	assert.equal(files.text, t('download.files'));
	assert.deepEqual(classes(files), ['more']);
	const button = only(windows.inner, 'a');
	assert.deepEqual(classes(button), ['button']);
	assert.equal(button.attributes['data-files'], 'kbd.zip');
	assert.equal(button.attributes.href, '/d/w/kbd.zip');
	assert.equal(button.text, t('download.file', { system: t('platforms.windows') }));
	assert.equal(elements(windows.inner, 'code').length, 0);
	downloadPrintables(out, t);
}

/** The printable sheet downloads, and each system's problems are one link away. */
function downloadPrintables(out, t) {
	assert.ok(texts(out, 'h3').includes(t('download.print.title')));
	const links = elements(out, 'a').filter((link) => link.attributes.download !== undefined);
	assert.deepEqual(
		links.map((link) => [link.attributes.href, link.text]),
		[['/files/letters.pdf', t('download.print.letters')]]
	);
	const problems = elements(out, 'a').filter((link) => link.attributes.href.includes('#problems'));
	assert.deepEqual(
		problems.map((link) => [link.attributes.href, link.text]),
		['windows', 'macos', 'linux', 'android', 'ios'].map((id) => [
			`/fr/download/${id}#problems`,
			t(`platforms.${id}`)
		])
	);
}

/** The data of one system's page. */
const system = (id, extra = {}) => ({
	head: '',
	version: '2.0.0',
	day: '2026-01-02',
	system: id,
	status: null,
	kicker: null,
	file: { id, href: '/f', files: ['f'] },
	hasLayout: true,
	features: null,
	commands: { blocked: 'x' },
	methods: null,
	style: null,
	find: 'cat /etc/os-release',
	...extra
});
const SYSTEM_STUBS = [
	'Community',
	'FileSteps',
	'Ideas',
	'LinuxChooser',
	'PageTitle',
	'Problems',
	'Section'
];
const PROBLEMS = {
	windows: ['blocked', 'missing_windows', 'excel'],
	macos: ['unverified', 'permissions', 'missing_macos', 'variant', 'ansi', 'homebrew'],
	linux: ['appimage', 'keyboard', 'missing_linux', 'command', 'diagnose', 'deadkeys', 'uninstall'],
	android: ['source_android', 'missing_android', 'warning_android'],
	ios: ['week_ios', 'missing_ios', 'limit_ios']
};

/** What only the Android page is given: a file not every release has, no layout and a tour. */
const ANDROID = {
	status: 'alpha',
	kicker: 'Download',
	hasLayout: false,
	features: [{ id: 'one', name: 'One', summary: 'What it does.' }]
};

/** Its release, its file and steps, what comes after and the problems it meets. */
async function systemPage(id) {
	const methods = id === 'linux' ? [{ id: 'deb' }] : null;
	const data = system(id, {
		head: '<meta data-system content="x">',
		methods,
		style: methods && 'S',
		...(id === 'android' && ANDROID)
	});
	const page = await renderPage('download/[system]', { data, stubbed: SYSTEM_STUBS });
	const { out, head, t, date, list, navigation } = page;
	assert.equal(elements(head, 'meta')[0].attributes['data-system'], '');
	assert.deepEqual(given(out, 'PageTitle'), [
		{
			kicker: data.kicker ?? t('download.release', { version: '2.0.0', date: date('2026-01-02') }),
			title: t(`download.systems.${id}.heading`),
			lead: t(`download.systems.${id}.lead`)
		}
	]);
	const values = { internet: t('phone.privacy.internet') };
	assert.deepEqual(given(out, 'Problems'), [
		{ ids: PROBLEMS[id], commands: { blocked: 'x' }, values }
	]);
	const after = { path: `download.systems.${id}.after`, ids: ['first', 'update', 'remove'] };
	assert.deepEqual(given(out, 'Ideas'), [after]);
	const lists = elements(out, 'ul').filter((ul) => classes(ul).includes('features'));
	assert.deepEqual(
		lists.map((ul) => [texts(ul.inner, 'h3'), texts(ul.inner, 'p')]),
		data.features ? [[['One'], ['What it does.']]] : []
	);
	const stages = elements(out, 'p').filter((p) => classes(p).includes('status'));
	assert.deepEqual(
		stages.map((note) => note.text),
		data.status ? [t('download.status', { status: data.status })] : []
	);
	installWay(out, data, { t, list });
	assert.equal(given(out, 'Community').length, 1);
	systemFrame(out, t, data, navigation.ROUTES);
}

/** The links to the other files, and the titles of the two sections. */
function systemFrame(out, t, data, routes) {
	const links = elements(out, 'a');
	assert.deepEqual(
		links.map((link) => [link.attributes.href, link.text]),
		[
			['/download', t('download.systems.others')],
			...(data.hasLayout ? [['/download#layout', t('download.systems.layout')]] : []),
			...(data.features
				? [
						[routes.phone, t('phone.link')],
						[routes.phoneHelp, t('phone.help.name')]
					]
				: [])
		]
	);
	const tour = {
		kicker: t('download.systems.android.features.kicker'),
		title: t('download.systems.android.features.title')
	};
	assert.deepEqual(given(out, 'Section'), [
		...(data.features ? [tour] : []),
		{
			tone: 'alt',
			kicker: t('download.systems.after.kicker'),
			title: t('download.systems.after.title')
		},
		{
			id: 'problems',
			kicker: t('download.problems.kicker'),
			title: t('download.problems.title'),
			lead: t('download.problems.lead')
		}
	]);
}

/** Linux asks for the distribution; the others give their file and steps. */
function installWay(out, data, { t, list }) {
	const id = data.system;
	const chooser = given(out, 'LinuxChooser');
	const steps = given(out, 'FileSteps');
	if (data.methods) {
		assert.deepEqual(chooser, [{ methods: data.methods, style: 'S', find: 'cat /etc/os-release' }]);
		assert.equal(steps.length, 0);
		return;
	}
	assert.equal(chooser.length, 0);
	assert.deepEqual(steps, [
		{
			file: data.file,
			steps: list(`download.systems.${id}.steps`)
		}
	]);
}

/** A form that works by address, filled by the script from the index. */
async function searchPage() {
	const page = await renderPage('search', {
		language: 'fr',
		data: { head: '<meta data-search content="x">' },
		stubbed: ['PageTitle']
	});
	const { out, head, t } = page;
	assert.equal(elements(head, 'meta')[0].attributes['data-search'], '');
	assert.equal(elements(head, 'script')[0].attributes.src, '/js/search.js');
	assert.deepEqual(given(out, 'PageTitle'), [{ title: t('search.heading') }]);
	const search = only(out, 'search');
	assert.equal(search.attributes['data-index'], '/pagefind/pagefind.js');
	assert.equal(search.attributes['data-pagefind-ignore'], 'all');
	for (const word of ['none', 'one', 'other', 'failed'])
		assert.equal(search.attributes[`data-${word}`], t(`search.${word}`), word);
	searchForm(out, t);
	assert.equal(only(out, 'noscript').text, t('search.noscript'));
	const links = elements(out, 'a');
	assert.deepEqual(
		links.map((link) => [link.attributes.href, link.text]),
		[
			['/fr/learn', t('nav.learn')],
			['/fr/learn/glossary', t('learn.glossary')],
			['/fr/developers', t('nav.developers')],
			['/docs', t('nav.docs')]
		]
	);
}

/** The form's fields and buttons. */
function searchForm(out, t) {
	assert.equal(only(out, 'form').attributes.method, 'get');
	assert.equal(byAttribute(out, 'label', 'for', 'query').text, t('search.label'));
	const query = byAttribute(out, 'input', 'name', 'q');
	assert.equal(query.attributes.type, 'search');
	assert.equal(query.attributes.id, 'query');
	const scope = byAttribute(out, 'input', 'name', 'in');
	assert.equal(scope.attributes.value, 'docs');
	assert.equal(scope.attributes.type, 'checkbox');
	assert.ok(texts(out, 'label').includes(t('search.docs')));
	const [submit, more] = elements(out, 'button');
	assert.deepEqual([submit.attributes.type, submit.text], ['submit', t('search.submit')]);
	assert.deepEqual(
		[more.attributes.type, more.attributes.hidden, more.text],
		['button', '', t('search.more')]
	);
	byAttribute(out, 'p', 'role', 'status');
}

const PLAY_STUBS = ['Board', 'Ideas', 'PageTitle', 'Section'];

/** The layout drawn, then the live part the script starts. */
async function playgroundPage() {
	const data = { head: '<meta data-play content="x">', board: '<svg/>', words: '{"a":"b"}' };
	const page = await renderPage('playground', { data, stubbed: PLAY_STUBS });
	const { out, head, t } = page;
	assert.equal(elements(head, 'meta')[0].attributes['data-play'], '');
	assert.equal(elements(head, 'script')[0].attributes.src, '/js/playground.js');
	assert.deepEqual(given(out, 'PageTitle'), [
		{ kicker: t('products.app'), title: t('playground.heading'), lead: t('playground.lead') }
	]);
	assert.deepEqual(given(out, 'Board'), [
		{
			svg: '<svg/>',
			label: t('playground.board'),
			caption: t('playground.caption'),
			tappable: true
		}
	]);
	assert.equal(byAttribute(out, 'h2', 'id', 'playground-board').text, t('playground.board'));
	playgroundLive(out, t);
	playgroundSections(out, t);
}

/** What the script reads from the live part. */
function playgroundLive(out, t) {
	const live = byAttribute(out, 'section', 'aria-label', t('playground.name'));
	const { layout } = products.manifest.products;
	assert.equal(live.attributes['data-playground'], '/js/playground/index.js');
	assert.equal(live.attributes['data-layout'], `${layout.current.slug}_plus`);
	assert.equal(live.attributes['data-words'], '{"a":"b"}');
	const start = only(live.inner, 'button');
	assert.deepEqual([start.text, start.attributes.hidden], [t('playground.start'), '']);
	assert.equal(only(live.inner, 'noscript').text, t('playground.noscript'));
	byAttribute(out, 'section', 'aria-labelledby', 'playground-board');
}

/** What to try, and the limits of a browser. */
function playgroundSections(out, t) {
	assert.deepEqual(given(out, 'Section'), [
		{ tone: 'alt', kicker: t('playground.try.kicker'), title: t('playground.try.title') },
		{ kicker: t('playground.limits.kicker'), title: t('playground.limits.title') }
	]);
	assert.deepEqual(given(out, 'Ideas'), [
		{
			path: 'playground.try',
			ids: ['expand', 'double', 'capslock', 'undo'],
			cards: true,
			pairs: true
		},
		{ path: 'playground.limits.items', ids: ['system', 'browser', 'mac', 'own'], pairs: true }
	]);
	assert.deepEqual(hrefs(out), [`/${products.manifest.products.app.current.route}`]);
	assert.equal(only(out, 'a').text, t('playground.limits.link'));
}

/** The live part's script is asked for from the root page, wherever the site is served. */
async function playgroundAddress() {
	const { out } = await renderPage('playground', {
		data: { head: '', board: '', words: '{}' },
		stubbed: PLAY_STUBS,
		options: { stubs: { ...stubsOf(PLAY_STUBS), ...MARKED_PATHS } }
	});
	const live = elements(out, 'section').find((section) => section.attributes['data-playground']);
	assert.equal(live.attributes['data-playground'], '/at[/]js/playground/index.js');
}

await run('download page', async () => {
	await downloadTop();
	await downloadLayout();
	for (const id of Object.keys(PROBLEMS)) await systemPage(id);
	await searchPage();
	await playgroundPage();
	await playgroundAddress();
});
