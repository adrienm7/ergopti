// apps/site/src/web/static/js/statistics.js

/**
 * ==============================================================================
 * MODULE: Visit Counter
 * DESCRIPTION:
 * Counts a visit with GoatCounter: the page's path and title, the site the
 * visitor came from and the width of the screen; GoatCounter reads the browser
 * and the country from the request itself. No cookie, nothing kept in the
 * browser. These few lines take the place of GoatCounter's own script, so its
 * count is the only request that leaves the site.
 *
 * FEATURES & RATIONALE:
 * 1. Nothing is sent before the page is loaded and the browser idle.
 * 2. Only the published site counts: not a copy, a preview or a test, nor a
 *    browser that a program drives or that asks not to be tracked.
 * 3. The former pages change without a new document: each address counts once
 *    in a row, through the Navigation API where the browser has it.
 * ==============================================================================
 */

const IDLE_FALLBACK_MS = 1000;
const { endpoint, origin } = document.querySelector('script[data-endpoint]').dataset;
let counted;

/** Whether this visit is one to count. */
function counts() {
	const refused = navigator.globalPrivacyControl || navigator.doNotTrack === '1';
	return location.origin === origin && !navigator.webdriver && !refused;
}

/** Send the visit of the page shown now. */
function count() {
	if (location.pathname === counted) return;
	const visit = new URLSearchParams({
		p: location.pathname,
		t: document.title,
		s: screen.width
	});
	if (counted === undefined && document.referrer) visit.set('r', document.referrer);
	counted = location.pathname;
	fetch(`${endpoint}?${visit}`, {
		credentials: 'omit',
		keepalive: true,
		mode: 'no-cors',
		referrerPolicy: 'no-referrer'
	}).catch(() => {
		// A blocker or a lost connection: the visit stays uncounted, and nothing depends on it.
	});
}

/** Count once the browser has nothing better to do. */
function countWhenIdle() {
	if (window.requestIdleCallback) requestIdleCallback(count);
	else setTimeout(count, IDLE_FALLBACK_MS);
}

if (counts()) {
	if (document.readyState === 'complete') countWhenIdle();
	else addEventListener('load', countWhenIdle, { once: true });
	window.navigation?.addEventListener('navigatesuccess', countWhenIdle);
}
