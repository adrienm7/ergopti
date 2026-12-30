// apps/site/src/web/lib/js/visitorSystem.js

/**
 * ==============================================================================
 * MODULE: Visitor System
 * DESCRIPTION:
 * Which computer or phone a visitor is on, as far as the browser tells it, so that the
 * download offered first is the right one. earlyPreferences.js writes these
 * functions into the head of every page: the answer is there before the first
 * paint, stays in the page and is sent nowhere.
 *
 * FEATURES & RATIONALE:
 * 1. A doubt gives no answer: the page then offers every system alike.
 * 2. Each function stands alone, with nothing from outside it: its own text is
 *    what the pages run.
 * 3. A tablet asks for the pages of a computer: Chrome, Firefox and Samsung Internet on
 *    Android then say they are on Linux, and an iPad that it is a Mac. The screen tells
 *    them apart: a finger is the main pointer of a tablet, and never of a laptop, even
 *    one whose screen can be touched.
 * ==============================================================================
 */

/** The answers that have a download, then « arm », Linux on a processor we have no file for, and « phone », a phone we have no app for. */
export const VISITOR_SYSTEMS = Object.freeze([
	'windows',
	'macos',
	'linux',
	'android',
	'ios',
	'arm',
	'phone'
]);

/** Where the visitor's own choice of a distribution is kept. */
export const DISTRIBUTION_STORAGE_KEY = 'ergopti-distribution';

/**
 * The visitor's system.
 * @param {{userAgent: string, platform?: string, maxTouchPoints?: number,
 *   userAgentData?: {mobile: boolean, platform: string}}} browser What `navigator` says.
 * @param {(query: string) => {matches: boolean}} media The page's `matchMedia`.
 * @returns {string} One of VISITOR_SYSTEMS, or nothing when it is unknown or has no version of the app.
 */
export function visitorSystem(browser, media) {
	const agent = browser.userAgent;
	const hints = browser.userAgentData || {};
	const says = agent + (hints.mobile ? ' Mobile ' : ' ') + hints.platform;
	const touched = browser.maxTouchPoints > 1;
	// Systems that name themselves, the most precise first.
	const named = [
		[/Android/, 'android'],
		[/iPhone|iPad|iPod|iOS$/, 'ios'],
		[/Mobile/, 'phone'],
		[/Windows NT/, 'windows']
	].find((entry) => entry[0].test(says));
	if (named) return named[1];
	// An iPad says it is a Mac; no Mac has a touch screen.
	if (/Macintosh/.test(agent)) return touched ? 'ios' : 'macos';
	if (/CrOS|Tizen|Web0S|SMART-TV|BSD/.test(agent) || !/Linux/.test(agent)) return '';
	// With a keyboard or a mouse, a finger is no longer the main pointer. The name Chrome gives
	// every Android device tells it then, and in Firefox a processor its own text denies.
	const disguised =
		browser.platform === 'Linux armv81' ||
		(/x86_64.*Firefox/.test(agent) && /aarch64|arm/i.test(browser.platform || ''));
	if (touched && (disguised || media('(pointer: coarse)').matches)) return 'android';
	return /aarch64|arm/i.test(agent + (browser.platform || '')) ? 'arm' : 'linux';
}

/**
 * The Linux distribution, which few browsers name.
 * @param {{userAgent: string}} browser What `navigator` says.
 * @returns {string} The id of a distribution (content/downloads/linux.json), or nothing.
 */
export function visitorDistribution(browser) {
	const named = /Ubuntu|Fedora|Debian/.exec(browser.userAgent);
	return named && /Linux/.test(browser.userAgent) ? named[0].toLowerCase() : '';
}
