// tools/test/svelte-site/components/component-chrome.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Frame Component Tests
 * DESCRIPTION:
 * What surrounds every page: the header and its menu, the language choice, the
 * reading settings, the theme, the footer and the download for the visitor.
 * ==============================================================================
 */

import { run } from '../../../mutation/modules/svelte-site/index.mjs';
import {
	APP_ROUTE,
	assert,
	byAttribute,
	classes,
	elements,
	given,
	hrefs,
	languagePage,
	MARKED_PATHS,
	only,
	stubsOf,
	texts
} from '../support/component-page.mjs';
import repoPaths from '../../../lib/repo-paths.cjs';

const SITE = 'lib/components/site';

/** One component on a page of a language. */
async function on(language, name, props = {}, route = '/', options = undefined) {
	const page = await languagePage(language, route, options);
	const rendered = await page.site.render(`${SITE}/${name}.svelte`, props);
	return { ...page, out: rendered.html, head: rendered.head };
}

/** Each language by its flag and name, the current one marked. */
async function languageChoice() {
	const { out, t } = await on('fr', 'LanguageChoice', {}, '/(site)/[[lang=language]]/download');
	const links = elements(out, 'a');
	assert.deepEqual(
		links.map((link) => [link.attributes.href, link.attributes.hreflang, link.text]),
		[['/download', 'en', t('languages.en')]]
	);
	const shown = only(out, 'strong');
	assert.deepEqual([shown.attributes['aria-current'], shown.text], ['true', t('languages.fr')]);
	const images = elements(out, 'img');
	assert.deepEqual(
		images.map((image) => [image.attributes.src, image.attributes.alt]),
		[
			['/img/flags/fr.png', t('site.language')],
			['/img/flags/en.png', ''],
			['/img/flags/fr.png', '']
		]
	);
	assert.deepEqual(
		elements(out, 'bdi').map((name) => name.attributes.lang),
		['fr', 'en', 'fr']
	);
	assert.equal(only(out, 'summary').text, t('languages.fr'));
}

/** The header: home, language, reading settings, and the menu with its pages. */
async function header() {
	const stubs = stubsOf(['CommunityIcons', 'CommunityLinks', 'LanguageChoice']);
	const { out, t, navigation } = await on(
		'en',
		'SiteHeader',
		{},
		'/(site)/[[lang=language]]/lab/comparer',
		{ stubs }
	);
	for (const name of ['CommunityIcons', 'CommunityLinks', 'LanguageChoice'])
		assert.equal(given(out, name).length, 1, name);
	const brand = byAttribute(out, 'a', 'class', 'brand');
	assert.equal(brand.attributes.href, '/');
	assert.equal(brand.attributes['aria-label'], t('site.home'));
	assert.equal(brand.text, t('site.name'));
	const search = byAttribute(out, 'a', 'class', 'search-button');
	assert.equal(search.attributes.href, '/search');
	assert.equal(only(search.inner, 'svg').attributes['aria-label'], t('nav.search'));
	assert.equal(search.attributes['aria-current'], undefined);
	assert.deepEqual(
		elements(search.inner, 'kbd').map((keys) => [keys.attributes['data-for'], keys.text]),
		[
			['windows', 'Ctrl K'],
			['linux', 'Ctrl K'],
			['macos', '⌘ K']
		]
	);
	assert.equal(only(out, 'img').attributes.src, '/img/logo/logo_simple.svg');
	assert.equal(only(out, 'img').attributes.alt, '');
	headerButtons(out, t);
	const entries = elements(only(out, 'nav').inner, 'ul');
	assert.equal(only(out, 'nav').attributes['aria-label'], t('nav.label'));
	assert.deepEqual(
		elements(entries[0].inner, 'a').map((link) => [
			link.attributes.href,
			link.attributes['aria-current'],
			link.text
		]),
		navigation.HEADER.map((name) => [
			navigation.ROUTES[name],
			name === 'lab' ? 'page' : undefined,
			t(`nav.${name}`)
		])
	);
	const download = byAttribute(out, 'a', 'class', 'button');
	assert.deepEqual([download.attributes.href, download.text], ['/download', t('nav.download')]);
}

/** The reading settings and menu buttons, by name, and what closes the menu. */
function headerButtons(out, t) {
	const [settings, menu, close] = elements(out, 'button');
	assert.equal(settings.attributes.type, 'button');
	assert.equal(settings.attributes['aria-haspopup'], 'dialog');
	assert.equal(settings.attributes['aria-label'], t('reading.title'));
	assert.equal(settings.attributes.title, t('reading.title'));
	assert.equal(menu.attributes.popovertarget, 'site-menu');
	assert.equal(menu.text, t('site.menu'));
	assert.equal(close.attributes.popovertargetaction, 'hide');
	assert.equal(close.attributes.popovertarget, 'site-menu');
	assert.equal(close.text, t('site.close_menu'));
	const nav = only(out, 'nav');
	assert.equal(nav.attributes.id, 'site-menu');
	assert.equal(nav.attributes.popover, '');
}

/** A page under a header entry marks that entry too, and the home page marks none. */
async function headerCurrent() {
	const current = async (route) => {
		const { out } = await on('en', 'SiteHeader', {}, route);
		return elements(out, 'a')
			.filter((link) => link.attributes['aria-current'] === 'page')
			.map((link) => link.attributes.href);
	};
	assert.deepEqual(await current('/(site)/[[lang=language]]'), []);
	assert.deepEqual(await current('/(site)/[[lang=language]]/lab'), ['/lab']);
	assert.deepEqual(await current('/(site)/[[lang=language]]/learn/glossary'), ['/learn']);
	assert.deepEqual(await current('/(site)/[[lang=language]]/search'), ['/search']);
}

/** The settings the script applies: each list and box under the name its owner keeps. */
async function readingSettings() {
	const { out, t } = await on('en', 'ReadingSettings', {}, '/(site)/[[lang=language]]/learn', {
		stubs: MARKED_PATHS
	});
	const { publicRoot } = await (await languagePage()).site.import('lib/publicRoot.js');
	const early = await (await languagePage()).site.import('lib/js/earlyPreferences.js');
	const dialog = only(out, 'dialog');
	assert.equal(dialog.attributes['aria-labelledby'], 'settings-title');
	assert.equal(dialog.attributes.closedby, 'any');
	assert.equal(
		dialog.attributes['data-owner'],
		`/asset[${publicRoot(repoPaths.manifest, 'lab.ui')}/a11y_prefs.js]`
	);
	assert.equal(dialog.attributes['data-prefix'], early.READING_ATTRIBUTE);
	assert.equal(dialog.attributes['data-storage'], early.READING_STORAGE_KEY);
	assert.equal(dialog.attributes['data-refused'], t('reading.refused'));
	assert.equal(dialog.attributes['data-missing'], t('reading.missing'));
	assert.equal(dialog.attributes['data-former'], undefined);
	readingFields(out, t);
}

/** The fields of the dialog and its ways out. */
function readingFields(out, t) {
	assert.equal(only(out, 'form').attributes.method, 'dialog');
	assert.equal(byAttribute(out, 'h2', 'id', 'settings-title').text, t('reading.title'));
	assert.ok(texts(out, 'p').includes(t('reading.lead')));
	const lists = elements(out, 'select');
	assert.deepEqual(
		lists.map((list) => [
			list.attributes.name,
			elements(list.inner, 'option').map((option) => [option.attributes.value, option.text])
		]),
		[
			['font', ['default', 'hyperlegible', 'dyslexic'].map((v) => [v, t(`reading.font.${v}`)])],
			['text', ['100', '125', '150', '200'].map((v) => [v, t(`reading.text.${v}`)])]
		]
	);
	assert.deepEqual(
		elements(out, 'input').map((box) => [
			box.attributes.type,
			box.attributes.name,
			box.attributes.value
		]),
		[
			['spacing', 'wide'],
			['measure', 'short'],
			['align', 'start'],
			['contrast', 'high'],
			['colors', 'cvd'],
			['motion', 'reduce']
		].map(([name, value]) => ['checkbox', name, value])
	);
	const labels = texts(out, 'label');
	assert.ok(labels[0].startsWith(t('reading.font.label')));
	assert.ok(labels[1].startsWith(t('reading.text.label')));
	assert.deepEqual(
		labels.slice(2),
		['spacing', 'measure', 'align', 'contrast', 'colors', 'motion'].map((n) => t(`reading.${n}`))
	);
	byAttribute(out, 'p', 'role', 'status');
	const [close, reset] = elements(out, 'button');
	assert.deepEqual([close.attributes.type, close.text], ['submit', t('reading.close')]);
	assert.deepEqual([reset.attributes.type, reset.text], ['reset', t('reading.reset')]);
	assert.deepEqual(
		[only(out, 'a').attributes.href, only(out, 'a').text],
		['/at[/accessibility]', t('nav.accessibility')]
	);
}

/** Only the English home page forwards the old anchors to the page about the layout. */
async function formerAnchors() {
	const former = async (language, route) => {
		const { out } = await on(language, 'ReadingSettings', {}, route, { stubs: MARKED_PATHS });
		return only(out, 'dialog').attributes['data-former'];
	};
	assert.equal(await former('en', '/(site)/[[lang=language]]'), '/at[/fr/ergopti]');
	assert.equal(await former('fr', '/(site)/[[lang=language]]'), undefined);
	assert.equal(await former('en', '/(site)/[[lang=language]]/learn'), undefined);
}

/** The first choice is checked, and each is kept under the tools' key. */
async function themeChoice() {
	const { out, t, site } = await on('fr', 'ThemeChoice');
	const { THEME_CHOICES, THEME_STORAGE_KEY } = await site.import('lib/js/frameTheme.js');
	assert.equal(only(out, 'fieldset').attributes['data-theme'], THEME_STORAGE_KEY);
	assert.equal(only(out, 'legend').text, t('site.footer.theme'));
	const radios = elements(out, 'input');
	assert.ok(radios.length > 1);
	assert.deepEqual(
		radios.map((radio) => [
			radio.attributes.type,
			radio.attributes.name,
			radio.attributes.value,
			radio.attributes.checked
		]),
		THEME_CHOICES.map((theme, i) => ['radio', 'theme', theme, i === 0 ? '' : undefined])
	);
	assert.deepEqual(
		texts(out, 'span'),
		THEME_CHOICES.map((theme) => t(`site.footer.theme_${theme}`))
	);
}

/** Every section, the legal pages, and whether visits are counted. */
async function footer() {
	const stubs = stubsOf(['CommunityLinks', 'ThemeChoice']);
	const { out, t, navigation } = await on('en', 'SiteFooter', { counted: false }, '/', { stubs });
	assert.equal(given(out, 'CommunityLinks').length, 1);
	assert.equal(given(out, 'ThemeChoice').length, 1);
	assert.equal(only(out, 'nav').attributes['aria-label'], t('site.footer.title'));
	const lists = elements(out, 'ul');
	const expected = (names) => names.map((name) => [navigation.ROUTES[name], t(`nav.${name}`)]);
	const links = (list) => elements(list.inner, 'a').map((a) => [a.attributes.href, a.text]);
	assert.deepEqual(links(lists[0]), expected(navigation.FOOTER));
	assert.deepEqual(links(lists[1]), expected(navigation.LEGAL));
	const note = only(out, 'p').text;
	assert.equal(note, `${t('site.footer.licence')} ${t('site.footer.privacy')}`);
	const counted = await on('en', 'SiteFooter', { counted: true }, '/', { stubs });
	assert.equal(only(counted.out, 'p').text, `${note} ${t('site.footer.counted')}`);
}

/** The two places outside the site, by mark and name. */
async function community() {
	const links = await on('en', 'CommunityLinks');
	const { COMMUNITY } = links.navigation;
	const found = elements(links.out, 'a');
	assert.deepEqual(
		found.map((a) => [a.attributes.href, a.attributes.rel, a.text]),
		Object.entries(COMMUNITY).map(([id, href]) => [
			href,
			'external',
			links.t(`community.${id}.name`)
		])
	);
	assert.deepEqual(
		elements(links.out, 'use').map((use) => use.attributes.href),
		['#icon-github', '#icon-discord']
	);
	await communitySection();
	const icons = await on('en', 'CommunityIcons');
	assert.deepEqual(
		elements(icons.out, 'symbol').map((symbol) => symbol.attributes.id),
		['icon-github', 'icon-discord']
	);
}

/** What each place is for and where each link lands. */
async function communitySection() {
	const { out, t, navigation } = await on('fr', 'Community', {}, '/', {
		stubs: stubsOf(['Section'])
	});
	assert.deepEqual(given(out, 'Section'), [
		{
			id: 'community',
			kicker: t('community.kicker'),
			title: t('community.title'),
			lead: t('community.lead')
		}
	]);
	assert.deepEqual(texts(out, 'h3'), [t('community.github.name'), t('community.discord.name')]);
	assert.deepEqual(
		elements(out, 'use').map((use) => use.attributes.href),
		['#icon-github', '#icon-discord']
	);
	const paragraphs = texts(out, 'p');
	for (const id of ['github', 'discord'])
		for (const part of ['text', 'note'])
			assert.ok(paragraphs.includes(t(`community.${id}.${part}`)), `${id}.${part}`);
	assert.deepEqual(
		elements(out, 'a').map((a) => [a.attributes.href, a.attributes.rel, a.text]),
		[
			[navigation.REPOSITORY, 'external', t('community.github.source')],
			[`${navigation.ISSUES}/new/choose`, 'external', t('community.github.report')],
			[navigation.DISCORD, 'external', t('community.discord.join')]
		]
	);
}

/** The app's pages, the current one marked. */
async function appPages() {
	const { out, t, navigation } = await on(
		'en',
		'AppPages',
		{},
		`/(site)/[[lang=language]]/${APP_ROUTE}/keys`
	);
	assert.equal(only(out, 'nav').attributes['aria-label'], t('app.subnav.label'));
	// Pages of the app section, in menu order; written as text because they are routes, no source trees.
	const pageIds = 'app features expansion keys actions ai statistics phone settings help'.split(
		' '
	);
	assert.deepEqual(
		elements(out, 'a').map((a) => [a.attributes.href, a.attributes['aria-current'], a.text]),
		pageIds.map((id) => [
			navigation.ROUTES[id],
			id === 'keys' ? 'page' : undefined,
			t(id === 'app' ? 'products.app' : `${id}.name`)
		])
	);
}

/** One answer per system; on the download page none leads back to it. */
async function mainDownload() {
	const stage = ' (stage)';
	const { out, t } = await on('en', 'MainDownload', { windows: '/w.exe', stage });
	const answers = (markup) =>
		elements(markup, 'a').map((a) => [a.attributes['data-for'], a.attributes.href, a.text]);
	const systems = [
		['windows', '/w.exe'],
		['macos', '/download/macos'],
		['linux', '/download/linux'],
		['arm', '/download/linux'],
		['android', '/download/android'],
		['ios', '/download/ios']
	];
	const line = ([id, href]) => [id, href, t(`download.main.${id}`, { stage })];
	assert.ok(t('download.main.android', { stage }).endsWith(stage));
	assert.deepEqual(
		answers(out),
		[['any', '/download'], ...systems, ['phone', '/download']].map(line)
	);
	for (const a of elements(out, 'a')) assert.deepEqual(classes(a), ['button']);
	const own = await on('en', 'MainDownload', {
		windows: '/w.exe',
		stage,
		address: 'https://site.test/download?a=b c'
	});
	const mail = `mailto:?subject=${encodeURIComponent(t('products.app'))}&body=https%3A%2F%2Fsite.test%2Fdownload%3Fa%3Db%20c`;
	assert.deepEqual(answers(own.out), [
		...systems.map(line),
		['phone', mail, t('download.main.send')]
	]);
}

await run('site frame components', async () => {
	await languageChoice();
	await header();
	await headerCurrent();
	await readingSettings();
	await formerAnchors();
	await themeChoice();
	await footer();
	await community();
	await appPages();
	await mainDownload();
});
