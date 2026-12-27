// apps/site/src/web/routes/(site)/[[lang=language]]/ergoptia/phone/help/+page.server.js

import { translator } from '#lib/i18n/index.js';
import { ROUTES } from '#lib/navigation.js';
import { libraryHundreds } from '#lib/server/android.server.js';
import { pageHead } from '#lib/server/head.server.js';
import { faqPage } from '#site-seo/lib/jsonld.js';

/** Each question, and the page and the catalogue key of the link that says more, when there is one. */
const QUESTIONS = [
	['internet', `${ROUTES.phone}#privacy`, 'phone.privacy.kicker'],
	['gifs', `${ROUTES.phone}#privacy`, 'phone.privacy.kicker'],
	['warning', null],
	['permissions', null],
	['checker', null],
	['passwords', null],
	['learned', null],
	['voice', null],
	['layout', ROUTES.layouts, 'phone.layouts.link'],
	['import', null],
	['wrong', null],
	['bluetooth', null],
	['wide', `${ROUTES.phone}#hands`, 'phone.hands.kicker'],
	['corrected', `${ROUTES.phone}#words`, 'phone.words.kicker'],
	['language', null],
	['store', ROUTES.downloadAndroid, 'phone.install.kicker'],
	['update', ROUTES.downloadAndroid, 'phone.install.kicker'],
	['return', null],
	['iphone', null],
	['price', null]
];

/** The questions on the phone keyboard, on the page and in its structured data. */
export function load({ params }) {
	const { t } = translator(params.lang);
	const values = {
		count: libraryHundreds(),
		// What the Internet serves, and what the search of GIFs sends, are written once, in the privacy part of the page.
		internet: t('phone.privacy.internet'),
		sends: t('phone.privacy.gifs.words'),
		memes: t('phone.privacy.gifs.memes')
	};
	const questions = QUESTIONS.map(([id, route, label]) => ({
		id,
		question: t(`phone.help.items.${id}.question`),
		answer: t(`phone.help.items.${id}.answer`, values),
		more: route && { route, label: t(label) }
	}));
	return {
		head: pageHead({
			language: params.lang,
			path: ROUTES.phoneHelp,
			title: t('phone.help.title'),
			description: t('phone.help.description'),
			jsonld: [faqPage(questions.map(({ question, answer }) => ({ question, answer })))]
		}),
		questions
	};
}
