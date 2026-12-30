// apps/site/src/web/routes/(site)/[[lang=language]]/+page.server.js

import { figures } from '../../../content/data/catalog/app_figures.json';
import { home as SHOWN } from '../../../content/data/catalog/shown_features.json';
import {
	betterOn,
	content,
	homeRow,
	hotstring,
	layerBoard,
	layoutVersion,
	ranking
} from '#lib/server/data.server.js';
import { pressedKeys } from '#lib/server/board-layers.server.js';
import { mainDownload } from '#lib/server/downloads.server.js';
import { shownFeatures } from '#lib/server/features.server.js';
import { hotstringFamilies } from '#lib/server/hotstring-catalogue.server.js';
import { pageHead } from '#lib/server/head.server.js';
import { card } from '#lib/server/learn.server.js';
import { DEFAULT_LANGUAGE, inLanguage } from '#lib/i18n/languages.js';
import { ROUTES } from '#lib/navigation.js';
import { translator } from '#lib/i18n/index.js';
import { shareImage } from '#lib/js/shareImage.js';

const RANKED = ['ergopti', 'optimot', 'ergol', 'bepo', 'colemak_dh', 'dvorak', 'qwerty', 'azerty'];
const FRENCH = 'fr_wikipedia_1m';
const ARTICLES = [
	'what-are-home-row-mods',
	'what-is-keyboard-layout-optimization',
	'typing-ergonomics-and-rsi'
];

/** The home page's data, read at build time. */
export function load({ params }) {
	const { t, list } = translator(params.lang);
	const { counts } = content;
	// The articles of the page's language, once the section has it.
	const { language: written } = inLanguage(params.lang ?? DEFAULT_LANGUAGE, ROUTES.learn);
	return {
		head: pageHead({
			language: params.lang,
			path: '/',
			title: t('home.title'),
			description: t('home.description'),
			image: shareImage.path,
			imageAlt: shareImage.alt,
			imageSize: shareImage
		}),
		svg: layerBoard('base'),
		pressed: pressedKeys(params.lang),
		version: layoutVersion,
		main: mainDownload(params.lang),
		homeRow: homeRow(),
		tools: Object.fromEntries(
			Object.entries(SHOWN).map(([tool, ids]) => [
				tool,
				shownFeatures(ids, 'windows', params.lang)
					.map(({ summary }) => summary)
					.join(' ')
			])
		),
		expansion: hotstring(list('app.expansion.shown')[0]),
		french: ranking(FRENCH, RANKED, params.lang),
		sfb: betterOn(FRENCH, 'sfb', RANKED),
		entries: hotstringFamilies().reduce((sum, { count }) => sum + count, 0),
		counts: {
			hotstrings: counts.hotstrings,
			settings: counts.settings,
			languages: counts.ui_languages.length
		},
		figures,
		articlesLanguage: written,
		articles: ARTICLES.map((slug) => card(written, 'articles', slug))
	};
}
