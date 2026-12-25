// tools/test/svelte-site/components/component-islands.test.mjs

/**
 * ==============================================================================
 * MODULE: Script Islands Component Tests
 * DESCRIPTION:
 * The components that a script of the public folder brings to life: the words
 * and addresses they hand to it, and what a visitor without it can still do.
 * ==============================================================================
 */

import { run, snippet } from '../../../mutation/modules/svelte-site/index.mjs';
import {
	assert,
	byAttribute,
	classes,
	elements,
	hrefs,
	languagePage,
	only,
	texts
} from '../support/component-page.mjs';
import paths from '../../../../manifest/paths.json' with { type: 'json' };
import products from '../../../../manifest/products.json' with { type: 'json' };

const SITE = 'lib/components/site';

/** The script a component asks the page to load. */
function scripts(head) {
	return elements(head, 'script').map(({ attributes }) => {
		assert.equal(attributes.type, 'module');
		return attributes.src;
	});
}

/** The component's markup and the scripts it loads, in a language. */
async function rendered(language, name, props) {
	const page = await languagePage(language);
	const { html, head } = await page.site.render(`${SITE}/${name}.svelte`, props);
	return { ...page, html, head };
}

const METHODS = [
	{
		id: 'deb',
		names: ['app.deb', 'app-arm.deb'],
		href: '/files/app.deb',
		command: null,
		answers: ['debian', 'ubuntu'],
		distributions: [
			{ id: 'debian', name: 'Debian' },
			{ id: 'ubuntu', name: 'Ubuntu' }
		]
	},
	{
		id: 'arch',
		names: [],
		href: null,
		command: 'nix run it',
		answers: ['nixos'],
		distributions: [{ id: 'nixos', name: 'NixOS' }]
	},
	{
		id: 'appimage',
		names: ['app.AppImage'],
		href: '/files/app.AppImage',
		command: 'chmod +x app',
		answers: ['other'],
		distributions: []
	}
];

/** One question, one answer per distribution, every way of installing below. */
async function linuxChooser() {
	const page = await rendered('fr', 'LinuxChooser', {
		methods: METHODS,
		style: '<style data-chooser>.x{}</style>',
		find: 'cat /etc/os-release'
	});
	const { html, head, t } = page;
	assert.deepEqual(scripts(head), ['/js/downloads.js', '/js/distribution.js']);
	assert.equal(elements(head, 'style')[0].attributes['data-chooser'], '');

	const arm = byAttribute(html, 'p', 'data-for', 'arm');
	assert.equal(arm.text, t('download.linux.arm'));
	const options = elements(html, 'option');
	assert.deepEqual(
		options.map(({ attributes, text }) => [attributes.value, text]),
		[
			['', t('download.linux.every')],
			['debian', 'Debian'],
			['ubuntu', 'Ubuntu'],
			['nixos', 'NixOS'],
			['other', t('download.linux.other')]
		]
	);
	assert.equal(only(html, 'select').attributes.autocomplete, 'off');
	assert.equal(only(html, 'strong').text, t('download.linux.question'));
	const status = byAttribute(html, 'p', 'role', 'status');
	assert.equal(status.attributes['data-shown'], t('download.linux.shown', { name: '%' }));
	assert.equal(only(html, 'summary').text, t('download.linux.unsure'));
	assert.ok(texts(html, 'p').includes(t('download.linux.find')));
	assert.equal(texts(html, 'code')[0], 'cat /etc/os-release');

	const list = byAttribute(html, 'section', 'data-release', page.navigation.RELEASE_API);
	assert.equal(list.attributes['data-locale'], page.locale);
	const cards = elements(html, 'article');
	assert.deepEqual(
		cards.map(({ attributes }) => attributes['data-distributions']),
		['debian ubuntu', 'nixos', 'other']
	);
	assert.deepEqual(texts(html, 'h2'), ['Debian, Ubuntu', 'NixOS', t('download.linux.other_name')]);
	linuxCards(cards, t);
}

/** What each way of installing offers: a file, a command, or both. */
function linuxCards(cards, t) {
	const [deb, arch, appimage] = cards;
	const link = only(deb.inner, 'a');
	assert.equal(link.attributes.href, '/files/app.deb');
	assert.equal(link.attributes['data-files'], 'app.deb app-arm.deb');
	assert.equal(link.text, t('download.linux.methods.deb.action'));
	assert.equal(elements(deb.inner, 'code').length, 0);
	assert.deepEqual(texts(deb.inner, 'p'), [
		t('download.linux.methods.deb.text'),
		t('download.linux.methods.deb.update'),
		t('download.linux.methods.deb.tested')
	]);
	assert.equal(elements(arch.inner, 'a').length, 0);
	assert.equal(only(arch.inner, 'code').text, 'nix run it');
	assert.ok(texts(arch.inner, 'p').includes(t('download.linux.methods.arch.command')));
	assert.equal(only(appimage.inner, 'a').text, t('download.linux.methods.appimage.action'));
	assert.equal(only(appimage.inner, 'code').text, 'chmod +x app');
}

/** The finder gives its script every word, and lists what to try. */
async function entryFinder() {
	const page = await rendered('en', 'EntryFinder', {});
	const { html, head, t, list } = page;
	assert.deepEqual(scripts(head), ['/js/find.js']);
	const search = only(html, 'search');
	for (const word of ['none', 'one', 'other', 'first', 'failed'])
		assert.equal(search.attributes[`data-${word}`], t(`expansion.find.${word}`), word);
	assert.equal(search.attributes['data-source'], undefined);
	assert.equal(search.attributes['data-plain'], undefined);
	const label = byAttribute(html, 'label', 'for', 'find');
	assert.equal(label.text, t('expansion.find.label'));
	const field = byAttribute(html, 'input', 'id', 'find');
	assert.equal(field.attributes.type, 'search');
	assert.equal(field.attributes.autocomplete, 'off');
	assert.equal(field.attributes.spellcheck, 'false');
	assert.ok(list('expansion.find.tries').length > 0);
	assert.deepEqual(texts(html, 'button'), list('expansion.find.tries'));
	for (const button of elements(html, 'button')) assert.equal(button.attributes.type, 'button');
	assert.equal(only(html, 'table').attributes.hidden, '');
	assert.equal(only(html, 'caption').text, t('expansion.find.results'));
	assert.deepEqual(texts(html, 'th'), [
		t('expansion.family.typed'),
		t('expansion.family.written')
	]);
	for (const column of elements(html, 'th')) assert.equal(column.attributes.scope, 'col');
	assert.equal(only(html, 'tbody').attributes.lang, undefined);
}

/** Another list: its own words, columns, language and file, and plain words. */
async function entryFinderElsewhere() {
	const page = await rendered('en', 'EntryFinder', {
		lang: 'fr',
		source: '/data/a.json',
		words: 'expansion.find',
		columns: ['expansion.family.written'],
		plain: true
	});
	const search = only(page.html, 'search');
	assert.equal(search.attributes['data-source'], '/data/a.json');
	assert.equal(search.attributes['data-plain'], 'true');
	assert.equal(only(page.html, 'tbody').attributes.lang, 'fr');
	assert.deepEqual(texts(page.html, 'th'), [page.t('expansion.family.written')]);
}

/** The film is the release's own, with captions in each language. */
async function film() {
	const page = await rendered('fr', 'Film', {});
	const { html, head, t, navigation } = page;
	assert.deepEqual(scripts(head), ['/js/film.js']);
	const link = only(html, 'a');
	const { releaseAsset } = await page.site.import('lib/releaseMedia.js');
	assert.equal(
		link.attributes.href,
		`${navigation.LATEST_RELEASE}/download/${releaseAsset(paths, products, 'promo_film')}`
	);
	assert.deepEqual(JSON.parse(link.attributes['data-captions']), [
		{ lang: 'en', label: 'English', src: '/media/film/captions.en.vtt' },
		{ lang: 'fr', label: 'français', src: '/media/film/captions.fr.vtt' }
	]);
	assert.equal(link.attributes['data-name'], t('app.film.name'));
	assert.equal(link.attributes['data-failed'], t('app.film.failed'));
	assert.equal(only(html, 'img').attributes.src, '/media/film/poster.jpg');
	assert.equal(only(html, 'img').attributes.alt, '');
	assert.equal(only(html, 'strong').text, t('app.film.play'));
	assert.equal(only(html, 'summary').text, t('app.film.transcript'));
	byAttribute(html, 'p', 'role', 'status');
	const captions = (await page.site.import('content/data/_generated/film-captions.json')).default;
	assert.notDeepEqual(captions.fr, captions.en);
	assert.deepEqual(
		texts(html, 'li'),
		captions.fr.map((line) => line.replace(/[ \t\r\n]+/g, ' ').trim())
	);
}

/** Two keys, each with what a tap and a hold do. */
async function tapHold() {
	const page = await rendered('en', 'TapHold', { threshold: 180 });
	const { html, head, t } = page;
	assert.deepEqual(scripts(head), ['/js/taphold.js']);
	assert.equal(byAttribute(html, 'ul', 'class', 'tapholds').attributes['data-threshold'], '180');
	assert.deepEqual(texts(html, 'kbd'), [t('app.taphold.caps'), t('app.taphold.alt')]);
	assert.deepEqual(
		elements(html, 'div').map(({ attributes }) => attributes['data-role']),
		['tap', 'hold', 'tap', 'hold']
	);
	const roles = [t('app.taphold.tap'), t('app.taphold.hold')];
	assert.deepEqual(texts(html, 'dt'), [...roles, ...roles]);
	assert.deepEqual(texts(html, 'dd'), [
		t('app.taphold.caps_tap'),
		t('app.taphold.caps_hold'),
		t('app.taphold.alt_tap'),
		t('app.taphold.alt_hold')
	]);
	byAttribute(html, 'p', 'role', 'status');
}

/** The statistics windows are asked for by hidden buttons until the script runs. */
async function dashboards() {
	const page = await rendered('fr', 'Dashboards', {});
	const { html, head, t } = page;
	assert.deepEqual(scripts(head), ['/js/dashboards.js']);
	const figure = only(html, 'figure');
	assert.equal(figure.attributes['data-dashboards'], 'js/dashboards/index.js');
	assert.equal(figure.attributes['data-root'], '/');
	assert.deepEqual(JSON.parse(figure.attributes['data-words']), {
		loading: t('statistics.live.loading'),
		opened: t('statistics.live.opened'),
		failed: t('statistics.live.failed')
	});
	const buttons = elements(html, 'button');
	assert.deepEqual(
		buttons.map(({ attributes, text }) => [attributes.value, attributes['aria-pressed'], text]),
		[
			['typing', 'false', t('statistics.live.typing')],
			['apps', 'false', t('statistics.live.apps')]
		]
	);
	for (const button of buttons) {
		assert.equal(button.attributes.hidden, '');
		assert.equal(button.attributes.type, 'button');
	}
	assert.equal(only(html, 'noscript').text, t('statistics.live.noscript'));
	assert.equal(only(html, 'section').attributes['aria-label'], t('statistics.live.name'));
	assert.equal(only(html, 'figcaption').text, t('statistics.live.note'));
	byAttribute(html, 'p', 'role', 'status');
}

const SYSTEMS = [
	{ id: 'windows', app: '/w.exe', files: ['w.exe', 'w.zip'], status: null, gaps: [] },
	{ id: 'macos', app: '/m.zip', files: ['m.zip'], status: 'Beta', gaps: ['No x', 'No x', 'No y'] },
	{ id: 'linux', app: '/l.deb', files: ['l.deb'], status: null, gaps: [] }
];

/** A file per system, except Linux whose page asks which distribution. */
async function downloads() {
	const page = await rendered('en', 'Downloads', { systems: SYSTEMS });
	const { html, head, t, navigation } = page;
	assert.deepEqual(scripts(head), ['/js/downloads.js']);
	const list = byAttribute(html, 'ul', 'class', 'platforms');
	assert.equal(list.attributes['data-release'], navigation.RELEASE_API);
	assert.equal(list.attributes['data-locale'], page.locale);
	const [windows, macos, linux] = elements(html, 'li').filter((li) => classes(li).includes('card'));
	const file = byAttribute(windows.inner, 'a', 'class', 'button');
	assert.equal(file.attributes.href, '/w.exe');
	assert.equal(file.attributes['data-files'], 'w.exe w.zip');
	assert.equal(file.text, t('app.download.windows.action'));
	assert.deepEqual(hrefs(windows.inner), ['/w.exe', '/download/windows']);
	assert.equal(elements(windows.inner, 'span').length, 0);
	assert.equal(elements(windows.inner, 'details').length, 0);
	assert.equal(only(windows.inner, 'h3').text, t('platforms.windows'));
	assert.ok(texts(windows.inner, 'p').includes(t('app.download.windows.detail')));
	assert.ok(texts(windows.inner, 'p').includes(t('app.download.windows.note')));
	assert.equal(texts(windows.inner, 'a')[1], t('app.download.windows.steps'));
	assert.equal(only(macos.inner, 'span').text, 'Beta');
	assert.equal(only(macos.inner, 'summary').text, t('app.download.gaps', { count: 3 }));
	assert.deepEqual(texts(macos.inner, 'li'), ['No x', 'No y']);
	const ask = only(linux.inner, 'a');
	assert.equal(ask.attributes.href, '/download/linux');
	assert.deepEqual(classes(ask), ['button', 'sized']);
	assert.equal(ask.text, t('app.download.linux.action'));
}

/** The last link lists every file of the release. */
async function downloadsAll() {
	const page = await rendered('en', 'Downloads', { systems: [SYSTEMS[0]] });
	const all = elements(page.html, 'a').at(-1);
	assert.equal(all.attributes.href, page.navigation.LATEST_RELEASE);
	assert.equal(all.text, page.t('app.download.all'));
}

/** One system's file, then the steps in order. */
async function fileSteps() {
	const page = await rendered('fr', 'FileSteps', {
		file: { href: '/f.zip', names: ['a.zip', 'b.zip'] },
		action: 'Take it',
		steps: ['Open it', 'Run it']
	});
	assert.deepEqual(scripts(page.head), ['/js/downloads.js']);
	const actions = byAttribute(page.html, 'p', 'class', 'actions');
	assert.equal(actions.attributes['data-release'], page.navigation.RELEASE_API);
	assert.equal(actions.attributes['data-locale'], page.locale);
	const link = only(page.html, 'a');
	assert.equal(link.attributes.href, '/f.zip');
	assert.equal(link.attributes['data-files'], 'a.zip b.zip');
	assert.equal(link.text, 'Take it');
	assert.deepEqual(texts(page.html, 'li'), ['Open it', 'Run it']);
}

/** The package's drawing stands until its live board is there, in the page's words. */
async function liveBoard() {
	const words = { search: 'Chercher' };
	const page = await rendered('en', 'LiveBoard', { svg: '<svg data-board></svg>', words });
	const { html, head, t } = page;
	assert.deepEqual(scripts(head), ['/js/keyviz.js']);
	assert.equal(only(html, 'section').attributes['aria-labelledby'], 'live-board');
	assert.equal(byAttribute(html, 'h2', 'id', 'live-board').text, t('developers.keyviz.title'));
	const figure = only(html, 'figure');
	assert.equal(figure.attributes['data-live-board'], '/js/keyviz/index.js');
	assert.equal(figure.attributes['data-layout'], t('developers.keyviz.layout'));
	assert.deepEqual(JSON.parse(figure.attributes['data-words']), words);
	assert.equal(byAttribute(figure.inner, 'div', 'role', 'img').attributes['aria-label'],
		t('developers.keyviz.drawing'));
	only(figure.inner, 'svg');
	assert.deepEqual(texts(html, 'p'), [t('developers.keyviz.lead'), t('developers.keyviz.other')]);
	const own = await rendered('en', 'LiveBoard', { svg: '', words: null });
	assert.equal(only(own.html, 'figure').attributes['data-words'], undefined);
}

const BOARD = {
	shown: [
		{ width: 'wide', id: 'all', name: 'All layers', svg: '<svg data-a></svg>', caption: 'Cap A' },
		{ width: 'narrow', id: 'base', name: 'Base', svg: '<svg data-b></svg>', caption: 'Cap B' }
	],
	groups: [
		{
			id: 'keys',
			layers: [
				{ id: 'base', name: 'Base', caption: 'First' },
				{ id: 'shift', name: 'Shift', caption: 'Second' }
			]
		},
		{ id: 'whole', layers: [{ id: 'all', name: 'All', caption: 'Third' }] }
	]
};

/** Each drawing for its screen, and a list of the layers, grouped where there are several. */
async function layeredBoard() {
	const page = await rendered('en', 'LayeredBoard', {
		board: BOARD,
		label: 'Board',
		version: 'v2',
		route: '/ergopti'
	});
	const { html, head, t } = page;
	assert.deepEqual(scripts(head), ['/js/board.js']);
	const figure = only(html, 'figure');
	assert.equal(figure.attributes['data-source'], '/ergopti/layers');
	assert.equal(figure.attributes['data-label'], 'Board');
	assert.equal(figure.attributes['data-failed'], t('board.failed'));
	assert.deepEqual(classes(figure), ['board', 'layered']);
	const drawings = elements(html, 'div');
	assert.deepEqual(
		drawings.map((drawing) => [
			classes(drawing),
			drawing.attributes['aria-label'],
			drawing.attributes['data-layer'],
			drawing.attributes.hidden
		]),
		[
			[['keyviz-root', 'on-wide'], 'Board. All layers', 'all', undefined],
			[['keyviz-root', 'on-narrow'], 'Board. Base', 'base', undefined],
			[['chosen', 'keyviz-root'], 'Board', undefined, '']
		]
	);
	assert.equal(only(html, 'optgroup').attributes.label, t('board.groups.keys'));
	assert.deepEqual(
		elements(html, 'option').map(({ attributes, text }) => [
			attributes.value,
			attributes['data-caption'],
			text
		]),
		[
			['base', 'First', 'Base'],
			['shift', 'Second', 'Shift'],
			['all', 'Third', 'All']
		]
	);
	assert.equal(only(html, 'select').attributes.autocomplete, 'off');
	assert.ok(only(html, 'label').text.startsWith(t('board.layer')));
	assert.match(only(html, 'figcaption').text, /^v2/);
	const captions = elements(html, 'p');
	assert.deepEqual(
		captions.map((p) => [classes(p), p.text]),
		[
			[['on-wide'], 'Cap A'],
			[['on-narrow'], 'Cap B'],
			[['chosen'], '']
		]
	);
	assert.equal(captions[2].attributes.role, 'status');
	assert.equal(captions[2].attributes.hidden, '');
}

/** A stage board says so. */
async function stageBoard() {
	const page = await rendered('en', 'LayeredBoard', {
		board: { shown: [], groups: [] },
		label: 'Board',
		version: 'v',
		route: '/ergopti',
		stage: true
	});
	assert.deepEqual(classes(only(page.html, 'figure')), ['board', 'layered', 'stage']);
}

/** A tool of the Lab: a frame the script gives its address, and a word without it. */
async function labTool() {
	const page = await rendered('en', 'LabTool', { tool: 'lab', folder: 'analyzer' });
	const { html, t } = page;
	const heading = t('lab.pages.lab.heading');
	assert.equal(only(html, 'h1').text, heading);
	const frame = only(html, 'iframe');
	assert.equal(frame.attributes.title, heading);
	assert.equal(frame.attributes['data-tool'], 'lab');
	const { publicRoot } = await page.site.import('lib/publicRoot.js');
	assert.equal(
		frame.attributes['data-src'],
		`/${publicRoot(paths, 'lab.ui').replace(/^\//, '')}/analyzer/index.html`
	);
	assert.equal(frame.attributes.src, undefined);
	assert.equal(only(html, 'noscript').text, t('lab.noscript'));
}

/** A folded list shows its name and length, and its rows. */
async function foldedList() {
	const props = {
		id: 'part',
		label: 'Symbols',
		count: 1234,
		lang: 'fr',
		head: snippet('<th>Head</th>'),
		children: snippet('<tr><td>Row</td></tr>')
	};
	const page = await rendered('en', 'FoldedList', props);
	const { html } = page;
	assert.equal(only(html, 'details').attributes.open, undefined);
	assert.equal(byAttribute(html, 'h2', 'id', 'part').text, 'Symbols');
	assert.equal(only(html, 'small').text, page.number(1234));
	assert.equal(only(html, 'caption').text, 'Symbols');
	assert.equal(only(html, 'tbody').attributes.lang, 'fr');
	assert.equal(only(html, 'th').text, 'Head');
	assert.equal(only(html, 'td').text, 'Row');
	const open = await rendered('en', 'FoldedList', { ...props, open: true });
	assert.equal(only(open.html, 'details').attributes.open, '');
}

/**
 * Each island asks for its script's folder from the site's root page, so it follows the address
 * that page has, on a preview under a sub-folder too.
 */
async function rootAddresses() {
	const stubs = {
		'$app/paths': {
			resolve: (route) => `/at[${route}]/`,
			asset: (file) => `/${file}`,
			base: ''
		}
	};
	const page = await languagePage('en', '/', { stubs });
	const windows = await page.html(`${SITE}/Dashboards.svelte`, {});
	assert.equal(only(windows, 'figure').attributes['data-root'], '/at[/]/');
	const board = await page.html(`${SITE}/LiveBoard.svelte`, { svg: '', words: null });
	assert.equal(only(board, 'figure').attributes['data-live-board'], '/at[/]/js/keyviz/index.js');
}

await run('script islands', async () => {
	await linuxChooser();
	await entryFinder();
	await entryFinderElsewhere();
	await film();
	await tapHold();
	await dashboards();
	await downloads();
	await downloadsAll();
	await fileSteps();
	await liveBoard();
	await layeredBoard();
	await stageBoard();
	await labTool();
	await foldedList();
	await rootAddresses();
});
