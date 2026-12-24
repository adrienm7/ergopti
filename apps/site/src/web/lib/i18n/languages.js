// apps/site/src/web/lib/i18n/languages.js

/**
 * ==============================================================================
 * MODULE: Site Languages
 * DESCRIPTION:
 * The languages the site is written in and the pages each one has. A page of
 * the folder « [[lang=language]] » exists in every language, under its code; the
 * others are in English only, and a link to them says so.
 * ==============================================================================
 */

/** The language of the addresses without a prefix. */
export const DEFAULT_LANGUAGE = 'en';
/** The other languages, by the code their addresses start with. */
export const TRANSLATIONS = Object.freeze(['fr']);
export const LANGUAGES = Object.freeze([DEFAULT_LANGUAGE, ...TRANSLATIONS]);

/**
 * The page every unknown address answers with, which speaks every language itself, and the
 * contributors' documentation, which is the repository's own English files.
 */
const ENGLISH_ONLY = Object.freeze(['/404', '/docs']);
/** The tools, whose pages choose their language themselves. */
const TOOLS = Object.freeze(['/lab']);

/** Whether an address is in one of these sections. */
function isIn(sections, route) {
	const [path] = route.split(/[?#]/);
	return sections.some((section) => path === section || path.startsWith(`${section}/`));
}

/**
 * Whether a page exists in every language.
 * @param {string} route An address without a language, with or without its anchor.
 * @returns {boolean} False for the sections in English only and for the tools.
 */
export function isTranslated(route) {
	return !isIn(ENGLISH_ONLY, route) && !isIn(TOOLS, route);
}

/**
 * The address of a page in a language, in English when it has no translation.
 * @param {string} language One of LANGUAGES.
 * @param {string} route An address without a language.
 * @returns {{path: string, language: string}} The address and the language it is in.
 */
export function inLanguage(language, route) {
	if (isIn(TOOLS, route)) return { path: route, language };
	if (language === DEFAULT_LANGUAGE || !isTranslated(route))
		return { path: route, language: DEFAULT_LANGUAGE };
	return { path: `/${language}${route}`.replace(/\/(?=$|[?#])/, ''), language };
}
