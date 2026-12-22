// apps/site/src/web/static/js/statistics.js

/**
 * ==============================================================================
 * MODULE: Visit Counter
 * DESCRIPTION:
 * Counts a visit with GoatCounter: the page's path, its title and the site the
 * visitor came from. No cookie, nothing kept in the browser, no third-party
 * script. A page carries this file only while the site has a GoatCounter code
 * (statistics.js of the site-seo tool).
 *
 * FEATURES & RATIONALE:
 * 1. Nothing is sent before the page is loaded and the browser idle.
 * 2. The former pages change without a new document: each address counts once
 *    in a row, through the Navigation API where the browser has it.
 * 3. A browser driven by a program is not a visit.
 * ==============================================================================
 */

const IDLE_FALLBACK_MS = 1000;
const { endpoint } = document.querySelector('script[data-endpoint]').dataset;
let counted;

/** Send the visit of the page shown now. */
function count() {
	if (navigator.webdriver || location.pathname === counted) return;
	const visit = new URLSearchParams({ p: location.pathname, t: document.title });
	if (counted === undefined && document.referrer) visit.set('r', document.referrer);
	counted = location.pathname;
	fetch(`${endpoint}?${visit}`, {
		credentials: 'omit',
		keepalive: true,
		mode: 'no-cors',
		referrerPolicy: 'no-referrer'
	}).catch(() => {
		// A blocker or a lost connection: this visit stays uncounted, by the visitor's choice.
	});
}

/** Count once the browser has nothing better to do. */
function countWhenIdle() {
	if (window.requestIdleCallback) requestIdleCallback(count);
	else setTimeout(count, IDLE_FALLBACK_MS);
}

if (document.readyState === 'complete') countWhenIdle();
else addEventListener('load', countWhenIdle, { once: true });
window.navigation?.addEventListener('navigatesuccess', countWhenIdle);
