// apps/site/src/web/routes/(site)/+page.server.js

import { figures } from '../../content/data/catalog/app_figures.json';
import {
	betterOn,
	board,
	content,
	homeRow,
	hotstring,
	layoutVersion,
	ranking
} from '#lib/server/data.server.js';
import { hotstringFamilies } from '#lib/server/hotstring-catalogue.server.js';
import { pageHead } from '#lib/server/head.server.js';
import { card } from '#lib/server/learn.server.js';
import { translator } from '#lib/i18n/index.js';

const { t } = translator();
const RANKED = ['ergopti', 'optimot', 'ergol', 'bepo', 'colemak_dh', 'dvorak', 'qwerty', 'azerty'];
const FRENCH = 'fr_wikipedia_1m';
const ARTICLES = [
	'what-are-home-row-mods',
	'what-is-keyboard-layout-optimisation',
	'typing-ergonomics-and-rsi'
];

/** The home page's data, read at build time. */
export function load() {
	const { counts } = content;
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
		sfb: betterOn(FRENCH, 'sfb', RANKED),
		entries: hotstringFamilies().reduce((sum, { count }) => sum + count, 0),
		counts: {
			hotstrings: counts.hotstrings,
			settings: counts.settings,
			languages: counts.ui_languages.length
		},
		figures,
		articles: ARTICLES.map((slug) => card('articles', slug))
	};
}
