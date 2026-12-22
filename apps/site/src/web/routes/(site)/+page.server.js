// apps/site/src/web/routes/(site)/+page.server.js

import {
	betterOn,
	board,
	content,
	homeRow,
	hotstring,
	layoutVersion,
	ranking
} from '#lib/server/data.server.js';
import { pageHead } from '#lib/server/head.server.js';
import { card } from '#lib/server/learn.server.js';
import { translator } from '#lib/i18n/index.js';

const { t } = translator();
const RANKED = ['ergopti', 'optimot', 'ergol', 'bepo', 'colemak_dh', 'dvorak', 'qwerty', 'azerty'];
const FRENCH = 'fr_wikipedia_1m';
const ENGLISH = 'en_wikipedia_1m';
const ARTICLES = [
	'what-are-home-row-mods',
	'what-is-keyboard-layout-optimisation',
	'typing-ergonomics-and-rsi'
];

/** The home page's data, read at build time. */
export function load() {
	const { counts, packages } = content;
	return {
		head: pageHead({
			path: '/',
			title: t('home.title'),
			description: t('home.description')
		}),
		svg: board({ single: 'base' }),
		version: layoutVersion,
		homeRow: homeRow(),
		expansion: hotstring('asap★'),
		french: ranking(FRENCH, RANKED),
		english: ranking(ENGLISH, RANKED),
		sfb: betterOn(FRENCH, 'sfb', RANKED),
		facts: {
			hotstrings: counts.hotstrings,
			settings: counts.settings,
			languages: counts.ui_languages.length,
			accounts: 0
		},
		articles: ARTICLES.map((slug) => card('articles', slug)),
		packages: packages.length
	};
}
