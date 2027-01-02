// tools/test/browser/site-page-failures.cjs

/**
 * ==============================================================================
 * MODULE: What A Page Of The Site Walk Reports As Failed
 * DESCRIPTION:
 * Records the errors and the unanswered requests of the pages the walk opens, and tells
 * an error of the site from what WebKit says of a request it cut as the walk left the page.
 * Also says whether WebKit's network process ended while a page opened.
 * All are read by site-structure.playwright.cjs and held by test-site-directory-redirect.cjs.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');

/** What WebKit says of a module it could not import, whatever the cause. */
const WEBKIT_MODULE_ERROR = 'TypeError: Importing a module script failed.';

/** What WebKit says when it ends a request by an error of its own, whatever the cause. */
const INTERNAL_ERROR = 'WebKit encountered an internal error';

/** Why a request of WebKit has no answer when its page was left. */
const WEBKIT_CANCELED = 'Load request cancelled';

/**
 * Records what a page of the walk reports as failed, with the address of the page.
 * @param {object} context - The browser context.
 * @param {string} origin - The served site's origin.
 * @param {string[]} errors - Receives the page errors and the refused resources.
 * @param {string[]} unanswered - Receives the requests that got no answer: WebKit's
 *   module error names neither the module nor why it failed.
 */
function recordFailures(context, origin, errors, unanswered) {
	context.on('weberror', (error) =>
		errors.push(error.error().message + ' (on ' + error.page()?.url() + ')')
	);
	context.on('requestfailed', (request) =>
		unanswered.push(request.url() + ' ' + request.failure()?.errorText)
	);
	context.on('console', (message) => {
		// The page that logged it, so a failure names the address.
		if (message.type() === 'error')
			errors.push(message.text() + ' (' + message.location().url + ')');
	});
	context.on('response', (response) => {
		if (new URL(response.url()).origin === origin && response.status() >= 400)
			errors.push(response.url() + ' HTTP ' + response.status());
	});
}

/**
 * Whether an error is only WebKit cutting a request of the site as its page is left. It then
 * names « access control checks », which no request to the page's own origin can fail; a file
 * the server refuses is named by its status and by the server.
 *
 * A module cut the same way is reported without its address, so the error counts as cut only
 * when every script of the site that got no answer was canceled: a module that is missing has a
 * status, and one that never arrived has another reason.
 */
function cutByLeaving(error, origin, unanswered) {
	if (error.startsWith(WEBKIT_MODULE_ERROR)) {
		const reasons = unanswered.map(splitUnanswered).flatMap(([address, reason]) => {
			const isScript = address.origin === origin && /\.m?js$/.test(address.pathname);
			return isScript ? [reason] : [];
		});
		return reasons.length > 0 && reasons.every((reason) => reason === WEBKIT_CANCELED);
	}
	const [, path] = /\/\/?[\d.]+:\d+(\/\S+) due to access control checks/.exec(error) ?? [];
	return path !== undefined && unanswered.some((request) => request.startsWith(origin + path));
}

/** What each engine says of a request it cut, not of one the server failed. */
const CUT_REASONS = Object.freeze([WEBKIT_CANCELED, 'net::ERR_ABORTED']);

/**
 * Tells the requests a page lost because the walk went on to another address. A tool may ask
 * for a script long after its load: no wait for a quiet network can know that it will, and on
 * 2027-01-01 the ranking of the analyzer, cut that way, counted as a missing file.
 * @returns {{asked: (request: object) => void, cut: (request: object) => boolean}} asked()
 *   takes every request as it starts; cut() says whether a failed one was asked before the
 *   page began to open another address, and was then given up by the browser itself.
 */
function departures() {
	let openings = 0;
	const askedIn = new WeakMap();
	return {
		asked(request) {
			const frame = request.frame();
			if (request.isNavigationRequest() && frame === frame.page().mainFrame()) openings += 1;
			askedIn.set(request, openings);
		},
		cut: (request) =>
			CUT_REASONS.includes(request.failure()?.errorText) && askedIn.get(request) < openings
	};
}

/**
 * Leaves out what WebKit wrote in the console of an opening it gave up, once the same address
 * was opened again and reached (run 52898002862). One line goes per opening given up: the
 * same words for another address, or once more than it was reopened, stay an error.
 * @param {string[]} errors - What recordFailures wrote.
 * @param {string[]} reopened - The addresses WebKit gave up and that were then reached.
 * @returns {string[]} The errors left.
 */
function forgetReopened(errors, reopened) {
	const left = [...errors];
	for (const address of reopened) {
		// The console names the anchor of the address, which a request never has.
		const said = left.findIndex(
			(error) =>
				error.replace(/#[^)]*/, '') === `Failed to load resource: ${INTERNAL_ERROR} (${address})`
		);
		if (said !== -1) left.splice(said, 1);
	}
	return left;
}

/** The address and the reason of an entry recordFailures wrote. */
function splitUnanswered(request) {
	const end = request.indexOf(' ');
	return [new URL(request.slice(0, end)), request.slice(end + 1)];
}

/**
 * The names Linux keeps of WebKit's network process, their first 15 characters: without a
 * window, then with one.
 */
const NETWORK_PROCESSES = Object.freeze(['WPENetworkProce', 'WebKitNetworkPr']);

/**
 * The network processes of every WebKit running on this machine.
 * @param {string} processes Folder where the system describes each process.
 * @returns {string[]|null} Their numbers, or null on a system without that folder.
 */
function networkProcesses(processes = '/proc') {
	if (!fs.existsSync(processes)) return null;
	return fs.readdirSync(processes).filter((entry) => {
		try {
			const name = fs.readFileSync(path.join(processes, entry, 'comm'), 'utf8').trim();
			return NETWORK_PROCESSES.includes(name);
		} catch {
			// Not a process, or one that ended since the folder was read.
			return false;
		}
	});
}

/**
 * Says whether WebKit's network process ended while a page opened: WebKit tells the
 * navigations it was serving as its own internal error, and nothing else names the cause.
 * @param {string[]|null} before networkProcesses() before the opening.
 * @param {string[]|null} after The same, once the opening failed.
 * @returns {string} One line, empty where the system cannot say.
 */
function networkProcessFate(before, after) {
	if (before === null || after === null) return '';
	if (before.length === 0) return "\nWebKit's network process was not found before the opening.";
	const ended = before.filter((pid) => !after.includes(pid));
	return ended.length > 0
		? `\nWebKit's network process ended meanwhile (${ended.join(', ')}; now ${after.join(', ') || 'none'}).`
		: `\nWebKit's network process lived on (${after.join(', ') || 'none'}).`;
}

module.exports = {
	INTERNAL_ERROR,
	forgetReopened,
	networkProcesses,
	networkProcessFate,
	cutByLeaving,
	departures,
	recordFailures
};
