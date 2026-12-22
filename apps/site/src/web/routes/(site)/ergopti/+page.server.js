// apps/site/src/web/routes/(site)/ergopti/+page.server.js

import { board, layoutVersion, versus } from '#lib/server/data.server.js';
import { softwareApplication } from '../../../../../../../tools/site-seo/lib/jsonld.js';
import { pageHead, seo } from '#lib/server/head.server.js';
import { translator } from '#lib/i18n/index.js';
import { ROUTES } from '#lib/navigation.js';

const { t } = translator();
const CORPUS = 'fr_wikipedia_1m';
const COMPARED_WITH = 'azerty';
const MEASURES = ['home_row', 'sfb', 'distance', 'redirect'];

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
		svg: board({ slots: ['base', 'shift', 'option', 'shift_option'] }),
		version: layoutVersion,
		measures: MEASURES.map((id) => ({ id, ...versus(CORPUS, id, COMPARED_WITH) }))
	};
}
