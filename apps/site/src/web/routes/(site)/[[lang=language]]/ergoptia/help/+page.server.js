// apps/site/src/web/routes/(site)/[[lang=language]]/ergoptia/help/+page.server.js

import { translator } from '#lib/i18n/index.js';
import { ROUTES } from '#lib/navigation.js';
import { pageHead } from '#lib/server/head.server.js';
import { faqPage } from '#site-seo/lib/jsonld.js';

/** Each question and the page that has the long answer, null when there is none. */
const QUESTIONS = [
	['internet', 'ai'],
	['difference', 'layout'],
	['layout', null],
	['speed', null],
	['apps', null],
	['systems', 'download'],
	['price', null],
	['rights', 'download'],
	['remove', 'settings']
];

/** The catalogue key of each linked page's name. */
const LABELS = {
	ai: 'ai.name',
	layout: 'nav.layout',
	download: 'nav.download',
	settings: 'settings.name'
};

/** The questions, on the page and in its structured data. */
export function load({ params }) {
	const { t } = translator(params.lang);
	const questions = QUESTIONS.map(([id, route]) => ({
		id,
		question: t(`help.items.${id}.question`),
		answer: t(`help.items.${id}.answer`),
		more: route && { route: ROUTES[route], label: t(LABELS[route]) }
	}));
	return {
		head: pageHead({
			language: params.lang,
			path: ROUTES.help,
			title: t('help.title'),
			description: t('help.description'),
			jsonld: [faqPage(questions.map(({ question, answer }) => ({ question, answer })))]
		}),
		questions
	};
}
