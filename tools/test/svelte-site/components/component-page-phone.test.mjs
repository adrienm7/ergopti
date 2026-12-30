// tools/test/svelte-site/components/component-page-phone.test.mjs

/**
 * ==============================================================================
 * MODULE: Phone Keyboard Page Tests
 * DESCRIPTION:
 * The page of the keyboard for phones and that of its questions: the pictures
 * each part shows, the features it lists, what is kept and where to go next.
 *
 * ROOT CAUSE ENCODED:
 * A picture the page asks for under a name nobody drew, or a sentence its
 * catalogue does not have, would leave a hole in the page.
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
	only,
	renderPage,
	sectionHeading as section,
	texts
} from '../support/component-page.mjs';

const STUBS = [
	'AppPages',
	'Community',
	'FeatureIdeas',
	'FileSteps',
	'PageTitle',
	'PhonePictures',
	'Pledge',
	'Questions',
	'Section'
];
/** The scenes of each group of pictures, in the order of the page. */
const GROUPS = [
	['star'],
	['azerty', 'bepo', 'altgr'],
	['sum'],
	['hands'],
	['side', 'floating'],
	['accents', 'glued'],
	['themes', 'list'],
	['thumbs', 'drawn', 'computer', 'physical'],
	['start']
];
/** The parts that show some features of the keyboard, as the page's data gives them. */
const FEATURED = ['hotstrings', 'hands', 'words', 'adjust'];
const DATA = {
	head: '<meta data-phone content="x">',
	count: 800,
	code: 'https://code.test/phone',
	file: { id: 'android', href: '/app.apk' },
	status: 'Beta',
	features: Object.fromEntries(FEATURED.map((part) => [part, [{ id: part }]])),
	pictures: Object.fromEntries(GROUPS.flat().map((scene) => [scene, { scene, width: 1 }]))
};

const phone = (language, data = DATA) =>
	renderPage(`${APP_ROUTE}/phone`, { data, stubbed: STUBS, language });

/** The opening: the product, its stage, and the promise with its proofs. */
async function opening() {
	const { out, head, t, navigation } = await phone('fr');
	const { ROUTES } = navigation;
	assert.equal(elements(head, 'meta')[0].attributes['data-phone'], '');
	assert.deepEqual(given(out, 'PageTitle'), [
		{ kicker: t('products.app'), title: t('phone.heading'), lead: t('phone.lead') }
	]);
	const notes = elements(out, 'p').filter((p) => classes(p).includes('note'));
	assert.deepEqual(
		notes.map(({ text }) => text),
		[t('download.status', { status: 'Beta' }), t('phone.layouts.own')]
	);
	assert.deepEqual(given(out, 'Pledge'), [
		{
			text: t('pledge.phone'),
			code: DATA.code,
			proofs: [
				{ route: `${ROUTES.phoneHelp}#permissions`, label: t('pledge.permissions') },
				{ route: `${ROUTES.phone}#privacy`, label: t('pledge.data') }
			]
		}
	]);
	const { out: stable } = await phone('fr', { ...DATA, status: null });
	assert.ok(!texts(stable, 'p').some((text) => text === notes[0].text));
}

/** Every part, with the pictures and the ideas it shows. */
async function parts() {
	const { out, t, list } = await phone('en');
	const named = (id, tone, values) =>
		section(t, `phone.${id}`, { id, ...(tone && { tone }) }, 'lead', values);
	assert.deepEqual(given(out, 'Section'), [
		named('layouts', 'alt', { count: 800 }),
		named('hotstrings'),
		named('hands', 'alt'),
		named('words'),
		named('adjust', 'alt'),
		named('privacy', 'night', { internet: t('phone.privacy.internet') }),
		named('install'),
		section(t, 'phone.guide', { id: 'settings', tone: 'alt' }, 'lead')
	]);
	assert.deepEqual(
		given(out, 'PhonePictures').map(({ pictures }) => pictures.map(({ scene }) => scene)),
		GROUPS
	);
	assert.deepEqual(
		given(out, 'PhonePictures').map(({ wide }) => wide),
		GROUPS.map(([first]) => (first === 'hands' ? true : undefined))
	);
	assert.deepEqual(
		given(out, 'FeatureIdeas'),
		FEATURED.map((part) => ({ features: DATA.features[part], full: true }))
	);
	assert.deepEqual(given(out, 'FileSteps'), [
		{ file: DATA.file, steps: list('download.systems.android.steps') }
	]);
	assert.equal(given(out, 'Community').length, 1);
}

/** What is kept, what is sent, and the guide of the settings with the name of each menu. */
async function privacyAndGuide() {
	const { out, t } = await phone('en');
	const column = byAttribute(out, 'article', 'class', 'column').inner;
	assert.deepEqual(
		texts(column, 'h3'),
		['kept', 'lists', 'gifs', 'outside'].map((id) => t(`phone.privacy.${id}.title`))
	);
	const [kept, lists, gifs, outside] = elements(column, 'ul').map(({ inner }) =>
		texts(inner, 'li')
	);
	assert.equal(kept[0], t('phone.privacy.kept.words'));
	assert.deepEqual(
		lists,
		['file', 'site', 'off'].map((id) => t(`phone.privacy.lists.${id}`))
	);
	assert.deepEqual(
		gifs,
		['words', 'memes', 'site'].map((id) => t(`phone.privacy.gifs.${id}`))
	);
	assert.deepEqual(
		outside,
		['voice', 'shared'].map((id) => t(`phone.privacy.outside.${id}`))
	);
	const guide = only(out, 'ol').inner;
	const ids = ['layout', 'shape', 'languages', 'hotstrings', 'theme', 'backup'];
	assert.deepEqual(
		texts(guide, 'h3'),
		ids.map((id) => t(`phone.guide.items.${id}.title`))
	);
	assert.deepEqual(
		elements(guide, 'strong').map(({ attributes, text }) => [attributes.lang, text]),
		ids.map((id) => ['fr', t(`phone.guide.items.${id}.menu`)])
	);
}

/** The links of the page, in order. */
async function whereNext() {
	const { out, t, navigation } = await phone('fr');
	const { ROUTES, DOWNLOAD_PAGES, LEGAL_PUBLISHED } = navigation;
	const help = [`/fr${ROUTES.phoneHelp}`, t('phone.help.name')];
	assert.deepEqual(
		elements(out, 'a').map((a) => [a.attributes.href, a.text]),
		[
			['#install', t('phone.install.kicker')],
			help,
			[`/fr${ROUTES.layouts}`, t('phone.layouts.link')],
			[`/fr${ROUTES.expansion}`, t('phone.hotstrings.link')],
			...(LEGAL_PUBLISHED ? [[`/fr${ROUTES.privacy}`, t('app.privacy.link')]] : []),
			[`/fr${DOWNLOAD_PAGES.android}#problems`, t('phone.install.link')],
			help
		]
	);
}

/** The questions, as the page's data gives them, and the way back. */
async function help() {
	const questions = [{ id: 'a', question: 'Q', answer: 'A', more: null }];
	const data = { head: '<meta data-help content="x">', questions };
	const page = await renderPage(`${APP_ROUTE}/phone/help`, { data, stubbed: STUBS });
	const { out, head, t, navigation } = page;
	assert.equal(elements(head, 'meta')[0].attributes['data-help'], '');
	assert.deepEqual(given(out, 'PageTitle'), [
		{ kicker: t('phone.link'), title: t('phone.help.heading'), lead: t('phone.help.lead') }
	]);
	assert.deepEqual(given(out, 'Questions'), [{ questions }]);
	const back = only(out, 'a');
	assert.deepEqual([back.attributes.href, back.text], [navigation.ROUTES.phone, t('phone.link')]);
	for (const name of ['AppPages', 'Community']) assert.equal(given(out, name).length, 1, name);
}

await run('phone keyboard pages', async () => {
	await opening();
	await parts();
	await privacyAndGuide();
	await whereNext();
	await help();
});
