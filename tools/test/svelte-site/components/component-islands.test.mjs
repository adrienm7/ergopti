// tools/test/svelte-site/components/component-islands.test.mjs

/**
 * ==============================================================================
 * MODULE: Script Islands Component Tests
 * DESCRIPTION:
 * The components that a script of the public folder brings to life: the words
 * and addresses they hand to it, and what a visitor without it can still do.
 * ==============================================================================
 */

import { run } from '../../../mutation/modules/svelte-site/index.mjs';
import {
	assert,
	byAttribute,
	classes,
	languagePage,
	elements,
	hrefs,
	only,
	rendered,
	scripts,
	SITE_COMPONENTS as SITE,
	texts
} from '../support/component-page.mjs';
import repoPaths from '../../../lib/repo-paths.cjs';
import products from '../../../lib/product/products.cjs';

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
	assert.deepEqual(texts(html, 'th'), [t('expansion.family.typed'), t('expansion.family.written')]);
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
		`${navigation.LATEST_RELEASE}/download/${releaseAsset(repoPaths.manifest, products.manifest, 'promo_film')}`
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
	{ id: 'linux', app: '/l.deb', files: ['l.deb'], status: null, gaps: [] },
	{ id: 'android', app: '/all', files: ['a.apk'], optional: true, status: 'alpha', gaps: [] }
];

/** A file per system, except Linux whose page asks which distribution. */
async function downloads() {
	const page = await rendered('en', 'Downloads', { systems: SYSTEMS });
	const { html, head, t, navigation } = page;
	assert.deepEqual(scripts(head), ['/js/downloads.js']);
	const list = byAttribute(html, 'ul', 'class', 'platforms pairs');
	assert.equal(list.attributes['data-release'], navigation.RELEASE_API);
	assert.equal(list.attributes['data-locale'], page.locale);
	const [windows, macos, linux, android] = elements(html, 'li').filter((li) =>
		classes(li).includes('card')
	);
	const file = byAttribute(windows.inner, 'a', 'class', 'button');
	assert.equal(file.attributes.href, '/w.exe');
	assert.equal(file.attributes['data-files'], 'w.exe w.zip');
	assert.equal(file.text, t('app.download.windows.action', { stage: '' }));
	for (const name of ['data-releases', 'data-found', 'data-missing'])
		assert.equal(file.attributes[name], undefined, name);
	optionalFile(byAttribute(android.inner, 'a', 'class', 'button'), page, '/all', 'a.apk');
	assert.deepEqual(hrefs(android.inner), ['/all', '/all', '/download/android']);
	const second = byAttribute(android.inner, 'a', 'data-pending', '');
	assert.equal(second.attributes['data-files'], 'a-offline.apk');
	assert.equal(second.attributes['data-missing'], undefined);
	assert.equal(second.text, t('app.download.offline'));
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

/**
 * A file not every release has: the button says where to look until the script has found it,
 * and carries what it then says, with the release stage.
 */
function optionalFile(link, { t }, href, names, releases) {
	const stage = ' (alpha)';
	const found = t('app.download.android.action', { stage });
	assert.ok(found.endsWith(stage));
	assert.deepEqual(
		['href', 'data-files', 'data-releases', 'data-found', 'data-missing'].map(
			(name) => link.attributes[name]
		),
		[href, names, releases, found, t('app.download.android.missing')]
	);
	assert.equal(link.text, t('app.download.android.unknown'));
}

/** Where a file may be, by the kind of site; the last link lists every file of the release. */
async function downloadsAll() {
	// A copy of the site, such as the development one, also looks in the prereleases.
	const copy = await rendered(
		'en',
		'Downloads',
		{ systems: SYSTEMS },
		{ page: { params: {}, route: { id: '/' }, data: { original: 'https://site.test' } } }
	);
	const button = elements(copy.html, 'a').find((link) => link.attributes.href === '/all');
	optionalFile(button, copy, '/all', 'a.apk', copy.navigation.NEWEST_RELEASES_API);

	const page = await rendered('en', 'Downloads', { systems: [SYSTEMS[0]] });
	const all = elements(page.html, 'a').at(-1);
	assert.equal(all.attributes.href, page.navigation.LATEST_RELEASE);
	assert.equal(all.text, page.t('app.download.all'));
}

/** One system's file, then the steps in order. */
async function fileSteps() {
	const page = await rendered('fr', 'FileSteps', {
		file: { id: 'windows', href: '/f.zip', files: ['a.zip', 'b.zip'] },
		steps: ['Open it', 'Run it']
	});
	assert.deepEqual(scripts(page.head), ['/js/downloads.js']);
	const actions = byAttribute(page.html, 'p', 'class', 'actions stacked');
	assert.equal(actions.attributes['data-release'], page.navigation.RELEASE_API);
	assert.equal(actions.attributes['data-locale'], page.locale);
	const link = only(page.html, 'a');
	assert.equal(link.attributes.href, '/f.zip');
	assert.equal(link.attributes['data-files'], 'a.zip b.zip');
	assert.equal(link.text, page.t('app.download.windows.action', { stage: '' }));
	assert.equal(link.attributes['data-releases'], undefined);
	assert.deepEqual(texts(page.html, 'li'), ['Open it', 'Run it']);
	const optional = await rendered('en', 'FileSteps', {
		file: { id: 'android', href: '/r', files: ['a.apk'], optional: true, stage: 'alpha' },
		steps: []
	});
	optionalFile(elements(optional.html, 'a')[0], optional, '/r', 'a.apk');
	const stable = await rendered('en', 'FileSteps', {
		file: { id: 'android', href: '/r', files: ['a.apk', 'b.apk'], optional: true },
		steps: []
	});
	const kept = elements(stable.html, 'a')[0];
	assert.equal(kept.attributes['data-files'], 'a.apk b.apk');
	assert.equal(
		kept.attributes['data-found'],
		stable.t('app.download.android.action', { stage: '' })
	);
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
	assert.equal(
		byAttribute(figure.inner, 'div', 'role', 'img').attributes['aria-label'],
		t('developers.keyviz.drawing')
	);
	only(figure.inner, 'svg');
	assert.deepEqual(texts(html, 'p'), [t('developers.keyviz.lead'), t('developers.keyviz.other')]);
	const own = await rendered('en', 'LiveBoard', { svg: '', words: null });
	assert.equal(only(own.html, 'figure').attributes['data-words'], undefined);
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
	await rootAddresses();
});
