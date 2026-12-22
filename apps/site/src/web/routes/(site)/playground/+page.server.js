// apps/site/src/web/routes/(site)/playground/+page.server.js

import { translator } from '#lib/i18n/index.js';
import { ROUTES } from '#lib/navigation.js';
import { board } from '#lib/server/data.server.js';
import { pageHead } from '#lib/server/head.server.js';

const { t } = translator();
/** The words the live part shows, by the name it knows them under. */
const WORDS = [
	'options',
	'layout',
	'hotstrings',
	'taphold',
	'repeat',
	'field',
	'leave',
	'keys',
	'written',
	'clear',
	'shortcut',
	'action',
	'layer',
	'capsword',
	'loading',
	'failed'
];

/** The playground before it is started: the layout drawn, and what to try. */
export function load() {
	return {
		head: pageHead({
			path: ROUTES.playground,
			title: t('playground.title'),
			description: t('playground.description')
		}),
		board: board({ single: 'base' }),
		words: JSON.stringify(Object.fromEntries(WORDS.map((id) => [id, t(`playground.live.${id}`)])))
	};
}
