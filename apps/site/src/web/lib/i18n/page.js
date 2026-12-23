// apps/site/src/web/lib/i18n/page.js

/**
 * ==============================================================================
 * MODULE: Page Language
 * DESCRIPTION:
 * What a component of the new pages writes with: the words, the numbers and the
 * links of the language its page is in, which the address gives.
 * ==============================================================================
 */

import { resolve } from '$app/paths';
import { page } from '$app/state';
import { ROUTES, addressOf } from '../navigation.js';
import { DEFAULT_LANGUAGE, LANGUAGES, inLanguage, isTranslated } from './languages.js';
import { translator } from './index.js';

/**
 * The same page in the other languages, or their home page when it has no translation.
 * @returns {{language: string, href: string}[]} One address per other language.
 */
export function otherLanguages() {
	const current = page.params.lang ?? DEFAULT_LANGUAGE;
	const address = addressOf(page.route.id, page.params);
	const route = isTranslated(address) ? address : ROUTES.home;
	return LANGUAGES.filter((language) => language !== current).map((language) => ({
		language,
		href: resolve(inLanguage(language, route).path)
	}));
}

/**
 * The translator of the current page, with its links. For a component, while it starts.
 * @returns {ReturnType<typeof translator> & {language: string,
 *   link: (route: string) => {href: string, hreflang?: string}, date: (day: string) => string}} `link`
 *   gives the attributes of a link to a page of the site: its address in this language, or its
 *   English one, named as such. `date` writes a day (YYYY-MM-DD) in full.
 */
export function pageTranslator() {
	const language = page.params.lang ?? DEFAULT_LANGUAGE;
	const link = (route) => {
		const target = inLanguage(language, route);
		return {
			href: resolve(target.path),
			...(target.language !== language && { hreflang: target.language })
		};
	};
	const words = translator(language);
	const days = new Intl.DateTimeFormat(words.locale, { dateStyle: 'long', timeZone: 'UTC' });
	return { ...words, language, link, date: (day) => days.format(new Date(day)) };
}
