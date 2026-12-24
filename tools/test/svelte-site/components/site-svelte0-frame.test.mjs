// tools/test/svelte-site/components/site-svelte0-frame.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Footer, Board and Title Components Mutation Tests
 * DESCRIPTION:
 * Renders the footers, the board figure, the community cards, the download
 * steps, the page title and the keyboard controls, and reads their markup.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import {
	SITE,
	componentStub,
	elements,
	openSite,
	run
} from '../../../mutation/modules/svelte-site/index.mjs';

const en = JSON.parse(fs.readFileSync(path.join(SITE, 'lib/i18n/locales/en.json'), 'utf8'));
const LIB = 'lib/components';

/** The attributes and words of every link. */
const links = (html) => elements(html, 'a').map(({ attributes, text }) => [attributes.href, text]);
/** The props a stub component was given. */
const stubs = (html, name) =>
	elements(html, 'site-stub')
		.filter(({ attributes }) => attributes['data-stub'] === name)
		.map(({ attributes }) => JSON.parse(attributes['data-props']));

async function footer() {
	const legal = [
		['/b/fr/legal/notice', 'Mentions légales'],
		['/b/fr/legal/privacy', 'Confidentialité'],
		['/b/fr/legal/licences', 'Licences']
	];
	for (const published of [true, false]) {
		const site = openSite({
			base: '/b',
			stubs: {
				'lib/navigation.js': { LEGAL_PUBLISHED: published },
				'lib/stores_infos.js': { discordLink: 'https://discord.test/x' }
			}
		});
		const { html } = await site.render(`${LIB}/Footer.svelte`);
		assert.deepEqual(links(html), [
			['https://github.com/adrienm7/ergopti', 'GitHub'],
			['https://discord.test/x', 'Discord'],
			['/b/accessibilite', 'Accessibilité'],
			...(published ? legal : [])
		]);
		assert.equal(
			elements(html, 'span').filter(({ text }) => text === '|').length,
			published ? 5 : 2
		);
	}
}

async function siteFooter() {
	const site = openSite({
		page: { url: '/fr/x', params: { lang: 'fr' } },
		stubs: { [`${LIB}/site/CommunityLinks.svelte`]: componentStub('community') }
	});
	const { FOOTER, LEGAL, ROUTES } = await site.import('lib/navigation.js');
	const { pageTranslator } = await site.import('lib/i18n/page.js');
	const { THEME_STORAGE_KEY } = await site.import('lib/js/frameTheme.js');
	const { t, link } = pageTranslator();
	const expected = [...FOOTER, ...LEGAL].map((name) => [link(ROUTES[name]).href, t(`nav.${name}`)]);
	assert.ok(t('site.footer.counted').length > 10);

	for (const counted of [true, false]) {
		const { html } = await site.render(`${LIB}/site/SiteFooter.svelte`, { counted });
		assert.deepEqual(links(html), expected);
		assert.equal(elements(html, 'nav')[0].attributes['aria-label'], t('site.footer.title'));
		assert.equal(elements(html, 'fieldset')[0].attributes['data-theme'], THEME_STORAGE_KEY);
		assert.equal(elements(html, 'legend')[0].text, t('site.footer.theme'));
		assert.deepEqual(
			elements(html, 'input').map(({ attributes }) => [attributes.value, 'checked' in attributes]),
			[
				['system', true],
				['light', false],
				['dark', false]
			]
		);
		assert.deepEqual(
			elements(html, 'label').map(({ text }) => text),
			['system', 'light', 'dark'].map((theme) => t(`site.footer.theme_${theme}`))
		);
		const words = [t('site.footer.licence'), t('site.footer.privacy')];
		if (counted) words.push(t('site.footer.counted'));
		assert.equal(elements(html, 'p')[0].text, words.join(' '));
	}
}

async function board() {
	const site = openSite({
		stubs: {
			[`${LIB}/site/Drawing.svelte`]: componentStub('drawing'),
			[`${LIB}/site/Scroller.svelte`]: componentStub('scroller')
		}
	});
	const given = { svg: '<svg></svg>', label: 'Board', caption: 'Under' };
	const table = [
		[{}, ['board'], false],
		[{ tappable: false, stage: false }, ['board'], false],
		[{ tappable: true }, ['board', 'tappable'], true],
		[{ stage: true }, ['board', 'stage'], false]
	];
	for (const [props, classes, scrolls] of table) {
		const { html } = await site.render(`${LIB}/site/Board.svelte`, { ...given, ...props });
		assert.deepEqual(elements(html, 'figure')[0].attributes.class.split(/\s+/), classes);
		assert.equal(elements(html, 'figcaption')[0].text, 'Under');
		assert.deepEqual(stubs(html, 'drawing'), [{ svg: '<svg></svg>', label: 'Board' }]);
		assert.deepEqual(stubs(html, 'scroller'), scrolls ? [{ label: 'Board' }] : []);
	}
}

async function community() {
	for (const language of ['en', 'fr']) {
		const site = openSite({
			page: { params: { lang: language } },
			stubs: { [`${LIB}/site/Section.svelte`]: componentStub('section') }
		});
		const { translator } = await site.import('lib/i18n/index.js');
		const { DISCORD, ISSUES, REPOSITORY } = await site.import('lib/navigation.js');
		const { t } = translator(language);
		const { html } = await site.render(`${LIB}/site/Community.svelte`);
		assert.deepEqual(stubs(html, 'section'), [
			{
				id: 'community',
				kicker: t('community.kicker'),
				title: t('community.title'),
				lead: t('community.lead')
			}
		]);
		assert.deepEqual(
			elements(html, 'use').map(({ attributes }) => attributes.href),
			['#icon-github', '#icon-discord']
		);
		assert.deepEqual(
			elements(html, 'h3').map(({ text }) => text),
			[t('community.github.name'), t('community.discord.name')]
		);
		assert.deepEqual(
			elements(html, 'p').map(({ text }) => text),
			['github', 'discord'].flatMap((id) => [t(`community.${id}.text`), t(`community.${id}.note`)])
		);
		assert.deepEqual(links(html), [
			[REPOSITORY, t('community.github.source')],
			[`${ISSUES}/new/choose`, t('community.github.report')],
			[DISCORD, t('community.discord.join')]
		]);
	}
	assert.ok(en.community.github.source);
}

async function fileSteps() {
	for (const [language, locale] of [
		['en', 'en-GB'],
		['fr', 'fr-FR']
	]) {
		const site = openSite({ page: { params: { lang: language } } });
		const { RELEASE_API } = await site.import('lib/navigation.js');
		const { html, head } = await site.render(`${LIB}/site/FileSteps.svelte`, {
			file: { href: '/f.exe', names: ['a.exe', 'b.exe'] },
			action: 'Get it',
			steps: ['One', 'Two']
		});
		const [p] = elements(html, 'p');
		assert.equal(p.attributes['data-release'], RELEASE_API);
		assert.equal(p.attributes['data-locale'], locale);
		assert.deepEqual(links(html), [['/f.exe', 'Get it']]);
		assert.equal(elements(html, 'a')[0].attributes['data-files'], 'a.exe b.exe');
		assert.deepEqual(
			elements(html, 'li').map(({ text }) => text),
			['One', 'Two']
		);
		assert.match(elements(head, 'script')[0].attributes.src, /^\/?(\.\/)?js\/downloads\.js$/);
	}
}

async function pageTitle() {
	const site = openSite();
	const table = [
		[{ title: 'T' }, '<h1>T</h1>'],
		[{ title: 'T', lead: 'L' }, '<h1>T</h1> <p class="lead">L</p>'],
		[{ title: 'T', kicker: 'K' }, '<p class="kicker">K</p> <h1>T</h1>'],
		[{ title: 'T', lead: '', kicker: '' }, '<h1>T</h1>']
	];
	for (const [props, inside] of table) {
		const { html } = await site.render(`${LIB}/site/PageTitle.svelte`, props);
		const [header] = elements(html, 'header');
		assert.equal(
			header.inner
				.replace(/<!--[\s\S]*?-->/g, '')
				.replace(/>\s*</g, '> <')
				.trim(),
			inside
		);
	}
}

async function keyboardControls() {
	const buttons = ['Plus', 'Type', 'Color', 'Layer'];
	const site = openSite({
		stubs: {
			...Object.fromEntries(
				buttons.map((name) => [
					`lib/keyboard/controls/KeyboardControlButton${name}.svelte`,
					componentStub(name)
				])
			),
			'lib/keyboard/controls/KeyboardControls.css': ''
		}
	});
	const { html } = await site.render('lib/keyboard/controls/KeyboardControls.svelte', {
		id: 'ref'
	});
	assert.equal(elements(html, 'div')[0].attributes.id, 'controls_ref');
	assert.deepEqual(
		elements(html, 'site-stub').map(({ attributes }) => [
			attributes['data-stub'],
			JSON.parse(attributes['data-props'])
		]),
		buttons.map((name) => [name, { id: 'ref' }])
	);
}

await run('site footers, board, community, download steps, titles and controls', async () => {
	await footer();
	await siteFooter();
	await board();
	await community();
	await fileSteps();
	await pageTitle();
	await keyboardControls();
});
