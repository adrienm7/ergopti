// apps/site/src/web/routes/(site)/[[lang=language]]/+page.server.js

import { figures } from '../../../content/data/catalog/app_figures.json';
import { home as SHOWN } from '../../../content/data/catalog/shown_features.json';
import {
	content,
	hotstring,
	layerBoard,
	layoutVersion,
	ranking,
	requiredValue
} from '#lib/server/data.server.js';
import { pressedKeys } from '#lib/server/board-layers.server.js';
import { mainDownload } from '#lib/server/downloads.server.js';
import { shownFeatures } from '#lib/server/features.server.js';
import { hotstringFamilies } from '#lib/server/hotstring-catalogue.server.js';
import { pageHead } from '#lib/server/head.server.js';
import { card } from '#lib/server/learn.server.js';
import { phonePictures } from '#lib/server/phone-pictures.server.js';
import { DEFAULT_LANGUAGE, inLanguage } from '#lib/i18n/languages.js';
import { ROUTES } from '#lib/navigation.js';
import { translator } from '#lib/i18n/index.js';
import { shareImages } from '#lib/js/shareImage.js';
import products from '#manifest/products.json' with { type: 'json' };

// The data keys name the app by its folder.
const app = products.products.app.current.slug;

const RANKED = ['ergopti', 'optimot', 'ergol', 'bepo', 'colemak_dh', 'dvorak', 'qwerty', 'azerty'];
const FRENCH = 'fr_wikipedia_1m';
/** The pictures of the phone keyboard: a common layout beside the title, the others in its own part. */
const SCENES = ['common', 'accents', 'drawn'];
const ARTICLES = [
	'what-are-home-row-mods',
	'what-is-keyboard-layout-optimization',
	'typing-ergonomics-and-rsi'
];

/** The home page's data, read at build time. */
export function load({ params }) {
	const { t, list } = translator(params.lang);
	const { counts } = content;
	const shareImage = shareImages[params.lang ?? DEFAULT_LANGUAGE];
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
		expansions: list('app.expansion.shown').map(hotstring),
		computer: shownFeatures(SHOWN.computer, 'windows', params.lang),
		phone: shownFeatures(SHOWN.phone, 'android', params.lang),
		pictures: phonePictures(SCENES),
		threshold: requiredValue(`tap_hold.${app}.default_activation_ms`),
		tools: Object.fromEntries(
			Object.entries(SHOWN.tools).map(([tool, ids]) => [
				tool,
				shownFeatures(ids, 'windows', params.lang)
					.map(({ summary }) => summary)
					.join(' ')
			])
		),
		french: ranking(FRENCH, RANKED, params.lang),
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
