// apps/site/src/web/lib/server/lab.server.js

import { translator } from '../i18n/index.js';
import { ROUTES } from '../navigation.js';
import { pageHead } from './head.server.js';

/**
 * What the page of one of the Lab's tools loads.
 * @param {string} tool Its name in ROUTES and among the Lab's words.
 * @returns {(event: {params: {lang?: string}}) => {head: string}} The page's load function.
 */
export function labPage(tool) {
	return ({ params }) => {
		const { t } = translator(params.lang);
		return {
			head: pageHead({
				language: params.lang,
				path: ROUTES[tool],
				title: t(`lab.pages.${tool}.title`),
				description: t(`lab.pages.${tool}.description`)
			})
		};
	};
}
