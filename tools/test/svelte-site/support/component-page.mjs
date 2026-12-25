// tools/test/svelte-site/support/component-page.mjs

/**
 * ==============================================================================
 * MODULE: Site Component Test Support
 * DESCRIPTION:
 * A page of the site in one language, and what its component tests read from a
 * rendered markup: the words of the catalogue, never typed again in a test.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { elements, openSite } from '../../../mutation/modules/svelte-site/index.mjs';

export { assert, elements };

/**
 * A site opened on one page of a language.
 * @param {string} [language] `en` or `fr`.
 * @param {string} [route] The route id of the page.
 * @param {object} [options] Further options of openSite().
 * @returns {Promise<object>} The site, with `t`, `list`, `number` of the
 *   language, `render` of one component and `navigation` (its addresses).
 */
export async function languagePage(language = 'en', route = '/', options = {}) {
	const params = language === 'en' ? {} : { lang: language };
	const site = openSite({ page: { params, route: { id: route } }, ...options });
	const { translator } = await site.import('lib/i18n/index.js');
	const navigation = await site.import('lib/navigation.js');
	const words = translator(language);
	const html = async (component, props, context) =>
		(await site.render(component, props, context)).html;
	return { site, ...words, navigation, html };
}

/** The text of each element of one tag, in order. */
export const texts = (html, name) => elements(html, name).map((element) => element.text);

/** The one element of a tag that has an attribute with a value. */
export function byAttribute(html, name, attribute, value) {
	const found = elements(html, name).filter((element) => element.attributes[attribute] === value);
	assert.equal(found.length, 1, `one <${name} ${attribute}="${value}"> expected`);
	return found[0];
}

/** The one element of a tag. */
export function only(html, name) {
	const found = elements(html, name);
	assert.equal(found.length, 1, `one <${name}> expected, ${found.length} found`);
	return found[0];
}

/** The addresses of every link, in order. */
export const hrefs = (html) => elements(html, 'a').map((link) => link.attributes.href);

/** The classes of an element, sorted. */
export const classes = (element) =>
	(element.attributes.class ?? '').split(' ').filter(Boolean).sort();
