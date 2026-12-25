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
import { componentStub, elements, openSite } from '../../../mutation/modules/svelte-site/index.mjs';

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
	const days = new Intl.DateTimeFormat(words.locale, { dateStyle: 'long', timeZone: 'UTC' });
	const date = (day) => days.format(new Date(day));
	return { site, ...words, date, navigation, html };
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

const SITE_COMPONENTS = 'lib/components/site';
/** The folder of the pages written in every language. */
export const PAGES = 'routes/(site)/[[lang=language]]';

/** Stubs that write what each child component of a page is given. */
export const stubsOf = (names) =>
	Object.fromEntries(
		names.map((name) => [`${SITE_COMPONENTS}/${name}.svelte`, componentStub(name)])
	);

/** The props each stubbed child received, by its name, in order. */
export const given = (html, name) =>
	elements(html, 'site-stub')
		.filter((stub) => stub.attributes['data-stub'] === name)
		.map((stub) => JSON.parse(stub.attributes['data-props']));

/**
 * One page of the site, its child components replaced by stubs.
 * @param {string} path The folder of the page under PAGES ('' for the home page).
 * @param {{language?: string, data?: object, stubbed?: string[], params?: object, options?: object}} [setup]
 * @returns {Promise<object>} The language page, with `out` (markup) and `head`.
 */
export async function renderPage(path, setup = {}) {
	const { language = 'en', data, stubbed = [], options = {} } = setup;
	const route = `/(site)/[[lang=language]]${path && `/${path}`}`;
	const page = await languagePage(language, route, { stubs: stubsOf(stubbed), ...options });
	const file = `${PAGES}/${path && `${path}/`}+page.svelte`;
	const props = data === undefined ? {} : { data };
	const { html, head } = await page.site.render(file, props);
	return { ...page, out: html, head };
}

/**
 * `$app/paths` whose addresses say which route or file they were asked for: on the real site
 * both depend on the folder the page is served from.
 */
export const MARKED_PATHS = {
	'$app/paths': {
		resolve: (route) => `/at[${route}]`,
		asset: (file) => `/asset[${file}]`,
		base: ''
	}
};
