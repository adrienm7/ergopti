// apps/site/src/web/routes/(site)/ergopti/+page.server.js

import { layeredBoard } from '#lib/server/board-layers.server.js';
import { best, keysTyping, layoutVersion, ranking, versus } from '#lib/server/data.server.js';
import { softwareApplication } from '#site-seo/lib/jsonld.js';
import { pageHead, seo } from '#lib/server/head.server.js';
import { translator } from '#lib/i18n/index.js';
import { ROUTES } from '#lib/navigation.js';

const { t } = translator();
const CORPUS = 'fr_wikipedia_1m';
const COMPARED_WITH = 'azerty';
const MEASURES = ['home_row', 'sfb', 'distance', 'redirect'];
const RANKED = ['ergopti', 'optimot', 'ergol', 'bepo', 'colemak_dh', 'dvorak', 'qwerty', 'azerty'];
/** The measures where another ranked layout is ahead: the page says which. */
const BEHIND = ['home_row', 'sfb', 'distance'];
/** What each fact shows: keys of the layout, checked against its file, or words. */
const FACTS = {
	digits: keysTyping('base', '12345'),
	french: keysTyping('base', 'éèêà'),
	symbols: keysTyping('option', '()[]{}'),
	keyboards: ['ISO', 'ANSI']
};

/** The layout page's data, read at build time. */
export function load() {
	return {
		head: pageHead({
			path: ROUTES.layout,
			title: t('layout.title'),
			description: t('layout.description'),
			jsonld: [
				softwareApplication(seo, {
					name: t('products.layout'),
					description: t('layout.description'),
					path: ROUTES.layout,
					category: 'UtilitiesApplication',
					operatingSystem: 'Windows, macOS, Linux'
				})
			]
		}),
		board: layeredBoard(),
		version: layoutVersion,
		measures: MEASURES.map((id) => ({ id, ...versus(CORPUS, id, COMPARED_WITH) })),
		behind: BEHIND.map((id) => ({ id, ...best(CORPUS, id, RANKED) })),
		facts: Object.entries(FACTS).map(([id, keys]) => ({ id, keys })),
		french: ranking(CORPUS, RANKED)
	};
}
