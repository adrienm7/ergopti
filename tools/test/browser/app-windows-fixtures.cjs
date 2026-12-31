// tools/test/browser/app-windows-fixtures.cjs

/**
 * ==============================================================================
 * MODULE: App Windows Fixtures
 * DESCRIPTION:
 * The WebView windows of Ergopti+ that app-windows-accessibility.playwright.cjs
 * scans and walks, each with the fake host that fills it. One entry per
 * window:
 *   id     — the page's folder under common/ui/ and its apps.manifest.json key
 *            (the window's size comes from there);
 *   size   — only for a pane with no window of its own: { width, height };
 *   seed   — optional { script, arg } run before the page's scripts, the
 *            boot data a host prepends (addInitScript);
 *   bridge — the message handler name the page posts to (host_bridge.js);
 *   host   — optional `function (message) {...}` run in the page for each
 *            message it posts, answering as the native host does; it is sent
 *            as source text, so it may only use the page's own globals;
 *   fill   — optional async (page) => {...} run after the page loads;
 *   ready  — a selector shown once the fixture data has rendered;
 *   states — optional further states, each { name, enter: async (page) => {} },
 *            scanned and walked from a freshly filled window.
 * A state is entered once the count its search asked for is written: the page
 * waits for the typing to stop (common/ui/search_status.js), and a check that
 * read it before would have read the count of the state before.
 * The data fills every section a user can reach, so the scan sees each control.
 * ==============================================================================
 */

'use strict';

/**
 * A state whose steps end once the page has nothing left to write.
 * @param {{name: string, enter: Function}} state
 * @returns {{name: string, enter: Function}}
 */
const settled = (state) => ({
	...state,
	enter: async (page, ...given) => {
		await state.enter(page, ...given);
		await page.waitForFunction(() => !window.SearchStatus?.isWaiting());
	}
});

const WINDOWS = Object.freeze(
	[
		...require('./app-windows-fixtures/dialogs.cjs'),
		...require('./app-windows-fixtures/pickers.cjs'),
		...require('./app-windows-fixtures/onboarding.cjs'),
		...require('./app-windows-fixtures/editors.cjs'),
		...require('./app-windows-fixtures/keyboard.cjs'),
		...require('./app-windows-fixtures/metrics.cjs')
	].map((each) => (each.states ? { ...each, states: each.states.map(settled) } : each))
);

module.exports = { WINDOWS };
