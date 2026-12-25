// apps/site/src/web/lib/js/tryLink.js

/**
 * ==============================================================================
 * MODULE: Try Link
 * DESCRIPTION:
 * The site frames the Lab's « Essayer » page (apps/ergoptia/src/_shared/
 * ui/layout_try). Its address names the layout typed (?layout=ergopti); this
 * module hands that parameter, and an anchor of the former « Essayer » page,
 * on to the frame. The page is prerendered: the address is read in the
 * browser.
 * ==============================================================================
 */

/** The message the framed page posts when the visitor picks a layout (try_page.js). */
export const TRY_LAYOUT_MESSAGE = 'ergopti-studio:try-layout';

/** The layout the « Essayer » tab types when the address names none (try_page.js DEFAULT_LAYOUT). */
export const TRY_DEFAULT_LAYOUT = 'ergopti';

/** The anchors of the former « Essayer » page, which name parts of the framed page. */
export const TRY_ANCHORS = Object.freeze(['input-text', 'keyboard_emulation']);

/**
 * The address of a tool that types with a layout.
 * @param {string} page - The tool's page.
 * @param {string} lang - The language it speaks.
 * @param {string} search - The visited address's query, whose « layout » it takes.
 * @returns {string}
 */
export function layoutSrc(page, lang, search) {
	const query = new URLSearchParams({ lang });
	const layout = new URLSearchParams(search).get('layout');
	if (layout !== null && layout !== '') query.set('layout', layout);
	return page + '?' + query.toString();
}

/**
 * The address of the framed « Essayer » page.
 * @param {string} page - Its page.
 * @param {string} lang - The language it speaks.
 * @param {string} search - The visited address's query.
 * @param {string} hash - The visited address's anchor: a former one names a part of the page.
 * @returns {string}
 */
export function trySrc(page, lang, search, hash) {
	const anchor = String(hash).replace(/^#/, '');
	return layoutSrc(page, lang, search) + (TRY_ANCHORS.includes(anchor) ? '#' + anchor : '');
}
