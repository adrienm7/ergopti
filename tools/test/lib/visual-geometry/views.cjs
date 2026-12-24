// tools/test/lib/visual-geometry/views.cjs

/**
 * ==============================================================================
 * MODULE: Visual Geometry Views
 * DESCRIPTION:
 * The ways a screen is looked at by the visual geometry gate, and the
 * measure of one open document in one of them. A page is loaded once and
 * looked at in every view, resized and recoloured in place: loading takes
 * most of the time of a rendering.
 *
 * FEATURES & RATIONALE:
 * 1. A colour scheme moves no box, so the dark one shares its view with a
 *    width instead of doubling them all.
 * 2. « text-200 » is the reading settings' own 200 % text, applied as they
 *    apply it (a11y_prefs.js), in a computer window.
 * ==============================================================================
 */

'use strict';

const reading = require('../../browser/site-reading.cjs');
const { RULES, measureGeometry } = require('./index.cjs');

const COMPUTER = Object.freeze({ width: 1440, height: 900 });
const VIEWS = Object.freeze({
	computer: Object.freeze({ viewport: COMPUTER, scheme: 'light', text: null }),
	tablet: Object.freeze({
		viewport: Object.freeze({ width: 820, height: 1180 }),
		scheme: 'dark',
		text: null
	}),
	phone: Object.freeze({
		viewport: Object.freeze({ width: 390, height: 844 }),
		scheme: 'light',
		text: null
	}),
	'text-200': Object.freeze({ viewport: COMPUTER, scheme: 'light', text: '200' })
});

/**
 * The languages a screen is read in: French and English, the site's own, and
 * German, whose catalogue is the longest of the 21.
 */
const LANGUAGES = Object.freeze({ fr: 'fr-FR', en: 'en-US', de: 'de-DE' });

// What site-reading.cjs already measures, asked here in these views too.
const TEXT_CHECKS = Object.freeze(['text-clipped', 'text-overlap', 'reflow']);
const TWO_DIMENSIONAL = Object.freeze(['svg', 'canvas', 'table', '[role="img"]', '[role="grid"]']);

// What Playwright says of a document its frame left while it was read.
const LEFT_DOCUMENT = /Execution context was destroyed|Frame was detached/;

/**
 * Runs something in a frame; answers null when the page took the frame away
 * meanwhile (a page that shows one demo at a time replaces its frame, or
 * sends it to another address).
 * @param {object} frame - A Playwright frame.
 * @param {function(object): Promise<*>} act - Receives the frame.
 */
async function inFrame(frame, act) {
	try {
		return await act(frame);
	} catch (error) {
		const framed = frame !== frame.page().mainFrame();
		if (framed && (frame.isDetached() || LEFT_DOCUMENT.test(error.message))) return null;
		throw error;
	}
}

/**
 * Waits until what moves in a document has arrived: a panel that slides in is
 * measured where it stops. An endless animation has no such place.
 */
const stillness = (frame) =>
	frame.evaluate(async () => {
		const ends = (animation) => animation.effect?.getComputedTiming().endTime !== Infinity;
		await Promise.all(
			document
				.getAnimations()
				.filter((animation) => ends(animation) && animation.playState === 'running')
				.map((animation) => animation.finished.catch(() => null))
		);
	});

/**
 * Brings every box that scrolls sideways back to its start: one left scrolled
 * by an earlier view shows its content beside its title.
 */
const unscroll = (frame) =>
	frame.evaluate(() => {
		for (const element of document.querySelectorAll('*'))
			if (element.scrollLeft) element.scrollTo({ left: 0, behavior: 'instant' });
	});

/** Gives the window a size and waits until the page knows it. */
async function resize(page, { width, height }) {
	await page.setViewportSize({ width, height });
	await page.waitForFunction((asked) => innerWidth === asked, width);
}

/**
 * Shows a page in a view; the frames of the page follow its text size. The
 * text size comes first, as a reader's own is set before a page draws: a chart
 * drawn for its card on a resize was otherwise drawn before or after it, by
 * chance.
 */
async function showView(page, view) {
	const { viewport, scheme, text } = view;
	await page.emulateMedia({ colorScheme: scheme, reducedMotion: 'reduce' });
	for (const frame of page.frames())
		await inFrame(frame, () =>
			frame.evaluate((size) => {
				const root = document.documentElement;
				if (size) root.setAttribute('data-a11y-text', size);
				else root.removeAttribute('data-a11y-text');
			}, text)
		);
	// A window that keeps its size tells its drawings nothing: it takes a detour.
	if (page.viewportSize().width === viewport.width)
		await resize(page, { ...viewport, width: viewport.width - 1 });
	await resize(page, viewport);
	await settleView(page);
}

/** Shows a page from its start and waits until what it draws and moves has arrived. */
async function settleView(page) {
	for (const frame of page.frames()) await inFrame(frame, unscroll);
	// Scripts that fit a drawing to its box answer a resize a frame later, and
	// draw on the next one.
	await page.evaluate(async () => {
		// From the top, where a floating bar covers nothing it was not meant to.
		scrollTo({ top: 0, behavior: 'instant' });
		await document.fonts.ready;
		for (let frame = 0; frame < 4; frame++) await new Promise(requestAnimationFrame);
	});
	for (const frame of page.frames()) await inFrame(frame, stillness);
}

// The class a build gives a component's elements, different at each change of it.
const BUILD_CLASS = /\.(?:s|svelte)-[\w-]{6,}/g;

/** The reading checks' sentences as findings: the element is the part before its text. */
function textFindings(measured) {
	return TEXT_CHECKS.flatMap((rule) =>
		measured[rule]
			.map((written) => written.replace(BUILD_CLASS, ''))
			.map((sentence) => ({
				rule,
				element: sentence
					.split(' ↔ ')
					.map((side) => side.split(' « ')[0].replace(/ (scrolls|ends) .*$/, ''))
					.join(' ↔ '),
				region: sentence.includes('dev-banner') ? 'ribbon' : 'page',
				text: '',
				detail: sentence,
				boxes: []
			}))
	);
}

/**
 * Measures one document as it is shown now.
 * @param {object} frame - A Playwright page or frame.
 * @param {readonly string[]} [rules] - The rules to run; the text checks run
 *   with the whole set only.
 * @returns {Promise<{found: object[], excuses: object[]}>}
 */
async function measureDocument(frame, rules = RULES) {
	const { found, excuses } = await measureGeometry(frame, rules);
	if (rules !== RULES) return { found, excuses };
	const measured = await frame.evaluate(reading.measureReading, {
		...reading.optionsFor('zoom'),
		checks: [...TEXT_CHECKS],
		reflowExempt: [...TWO_DIMENSIONAL],
		reflowScrollers: false
	});
	return { found: [...found, ...textFindings(measured)], excuses };
}

module.exports = {
	LANGUAGES,
	TEXT_CHECKS,
	VIEWS,
	inFrame,
	measureDocument,
	settleView,
	showView,
	stillness
};
