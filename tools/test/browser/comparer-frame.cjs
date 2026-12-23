// tools/test/browser/comparer-frame.cjs

/**
 * ==============================================================================
 * MODULE: Moving About the Comparer
 * DESCRIPTION:
 * How a browser test reaches a view or a filter's sheet of the Comparer: as a
 * reader does, through the tab, then the button of the view. Every step is a
 * locator, so a page, a frame and a frame locator are driven the same way.
 * ==============================================================================
 */

'use strict';

/**
 * Shows a view of the Comparer.
 * @param {import('playwright').Page|import('playwright').FrameLocator} page
 * @param {string} view - A view's name (comparer/views_markup.js view_<name>).
 */
async function openView(page, view) {
	// A narrow page shows an open sheet alone.
	if (!(await page.locator('#la-results').isVisible())) await closeSheet(page);
	const tab = await page.locator(`#view_${view}`).getAttribute('data-tab');
	await page.locator(`#la-group-${tab}`).click();
	await page.locator(`#la-tab-${view}`).click();
	await page.locator(`#view_${view}`).waitFor({ state: 'visible' });
}

/** The names of every view, in the order of the tabs. */
function viewNames(page) {
	return page
		.locator('[id^="view_"]')
		.evaluateAll((views) => views.map((view) => view.id.slice('view_'.length)));
}

/** The name of the view on screen. */
async function shownView(page) {
	const id = await page.locator('[id^="view_"]:not([hidden])').getAttribute('id');
	return id.slice('view_'.length);
}

/**
 * Opens the sheet of a filter, unless it is open already.
 * @param {import('playwright').Page|import('playwright').FrameLocator} page
 * @param {string} sheet - text, board, layouts, score or help.
 */
async function openSheet(page, sheet) {
	const button = page.locator(`.la-open[data-side="${sheet}"]`);
	// A phone folds the filters.
	if (!(await button.isVisible())) await page.locator('#page_filters_toggle').click();
	if ((await button.getAttribute('aria-expanded')) !== 'true') await button.click();
	await page.locator(`#la-side-${sheet}`).waitFor({ state: 'visible' });
}

/** Closes the sheet that is open, if any. */
async function closeSheet(page) {
	const close = page.locator('.la-side:not([hidden]) .la-side-close');
	if ((await close.count()) > 0) await close.click();
}

/** Waits for a comparison to end. */
async function compared(page) {
	await page.locator('#la-results[aria-busy="false"]').waitFor({ state: 'attached' });
}

/** Shows the ranking table once the layouts are compared, with its first row. */
async function openTable(page) {
	await compared(page);
	await openView(page, 'table');
	await page.locator('#la-table tbody tr').first().waitFor({ state: 'attached' });
}

module.exports = { openView, viewNames, shownView, openSheet, closeSheet, compared, openTable };
