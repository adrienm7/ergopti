// tools/test/lib/visual-geometry/walks.cjs

/**
 * ==============================================================================
 * MODULE: Visual Geometry Walks
 * DESCRIPTION:
 * The renderings of the visual geometry gate, as jobs: every window of the
 * app in every state its fixtures give it, and every page of the built site
 * as loaded, with its disclosures open and on each of its tabs, in each
 * language. The windows, their states and the pages are the accessibility
 * gates' own lists, so a screen added there is measured here.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const path = require('node:path');
const { WINDOWS } = require('../../browser/app-windows-fixtures.cjs');
const { AUDITED_ROUTES, pageIn } = require('../../browser/site-accessibility.playwright.cjs');
const { APP_SERVE_ROOT, serveStatic } = require('../app-window-host.cjs');
const { sizeOf, statesOf, withFilledWindow } = require('../app-window-visit.cjs');
const {
	assertFrameLanguage,
	frameLanguage,
	loadSitePage,
	openSitePage,
	withSite,
	withSiteContext
} = require('../site-visit.cjs');
const { LANGUAGES, VIEWS, inFrame, settleView, showView, stillness } = require('./views.cjs');

// Longest a frame may stay busy (aria-busy="true") before the walk fails.
const BUSY_TIMEOUT_MS = 60000;
// Longest one page may take: several times the slowest one on a CI machine. A
// frozen page answers nothing and has no limit of its own.
const JOB_TIMEOUT_MS = 600000;
// Time a click is given to leave its page before the page is looked at.
const LEAVE_MS = 200;
// The language of the site's pages is in their address; their frames alone
// follow the browser, so a page without one is walked in one language.
const PAGE_LANGUAGE = 'fr';
// The Comparer lays out 800 layouts on each of its thirty views: its walk is
// split between the workers, each looking at the views no other one took, on the
// page that owns it whichever page shows it first.
const SPLIT = Object.freeze({
	'/lab/comparer': Object.freeze({ screen: 'layout_analysis', shares: 4 })
});
const sharesOf = (route) => SPLIT[route]?.shares ?? 1;

/** Waits until a document shows its result. */
function settled(frame) {
	return frame.waitForFunction(() => !document.querySelector('[aria-busy="true"]'), null, {
		timeout: BUSY_TIMEOUT_MS
	});
}

/** Whether a screen is a window of the app. */
const isWindow = (name) => WINDOWS.some((target) => target.id === name);

/** The app's jobs: one per window, state and language. */
function appJobs(languages, only) {
	return WINDOWS.filter((target) => !only || only.includes(target.id)).flatMap((target) =>
		statesOf(target).flatMap((state) => languages.map((language) => ({ target, state, language })))
	);
}

/**
 * Opens one window in one state and looks at it in every view, its own size
 * first. A state placed as it opens (`placed` in its fixture: a tooltip picks its
 * side then) is entered again in a larger text, set before it as a reader's is.
 */
async function walkWindow(browser, origin, job, look) {
	const { target, state, language } = job;
	const own = { viewport: sizeOf(target), scheme: 'light', text: null };
	const where = `${target.id} (${state.name}, ${language})`;
	const open = (visit) =>
		withFilledWindow(
			browser,
			origin,
			target,
			{ locale: language, context: { viewport: own.viewport }, where },
			visit
		);
	const lookAt = (page, view) =>
		look({
			page,
			frame: page.mainFrame(),
			screen: target.id,
			state: state.name,
			language,
			view
		});
	const views = Object.entries({ window: own, ...VIEWS });
	const enteredAgain = ([, settings]) => Boolean(state.placed && settings.text);
	await open(async (page) => {
		if (state.enter) await state.enter(page);
		for (const [view, settings] of views.filter((each) => !enteredAgain(each))) {
			await showView(page, settings);
			await lookAt(page, view);
		}
	});
	for (const [view, settings] of views.filter(enteredAgain))
		await open(async (page) => {
			await showView(page, settings);
			await state.enter(page);
			await settleView(page);
			await lookAt(page, view);
		});
}

/** The name of a framed screen: its folder, as the app's windows are named. */
const screenOf = (address) => path.basename(path.dirname(address));

/** The documents of a page worth measuring: itself and the frames it shows. */
function documentsOf(page) {
	return page
		.frames()
		.filter((frame) => frame === page.mainFrame() || /^https?:/.test(frame.url()))
		.map((frame) => ({
			frame,
			name: frame === page.mainFrame() ? null : screenOf(new URL(frame.url()).pathname)
		}));
}

/** Opens every disclosure of a document; answers whether there was one. */
const unfold = (frame) =>
	frame.evaluate(() => {
		const folded = Array.from(document.querySelectorAll('details:not([open])'));
		for (const disclosure of folded) disclosure.open = true;
		return folded.length > 0;
	});

/** What shows another view of a document: its tabs, and the buttons of its navigation. */
const TABS = '[role="tab"], nav button:not([aria-expanded], [aria-haspopup])';
/** What opens a panel or a dialog; a row's own buttons repeat one another. */
const OPENERS = ['[aria-expanded="false"][aria-controls]', '[aria-haspopup="dialog"]']
	.map((kind) => `button${kind}:not(table *, li *)`)
	.join(', ');

/**
 * Clicks the next control of a kind that is shown and was not clicked yet: the
 * last one, so the views a group just revealed come before the next group.
 * @returns {Promise<string|null>} Its name, or null when all were clicked.
 */
const clickNext = (frame, selector, clicked) =>
	frame.evaluate(
		([kind, names]) => {
			const shown = (element) =>
				element.checkVisibility({ visibilityProperty: true }) && !element.disabled;
			const nameOf = (element) => element.id || element.textContent.trim().slice(0, 40);
			const next = Array.from(document.querySelectorAll(kind))
				// A tab that is a link opens another page, walked on its own.
				.filter((element) => shown(element) && !element.matches('a[href]'))
				.filter((element) => !element.matches('[aria-selected="true"], [aria-current="page"]'))
				.filter((element) => nameOf(element) && !names.includes(nameOf(element)))
				.at(-1);
			if (!next) return null;
			// Many buttons share a name (« i »): the one clicked is remembered.
			window.__geometryClicked = next;
			next.click();
			return nameOf(next);
		},
		[selector, clicked]
	);

/** Closes the panel or the dialog a button opened. */
const closeOpened = (frame, name) =>
	frame.evaluate((opener) => {
		const button = Array.from(document.querySelectorAll('button[aria-expanded="true"]')).find(
			(element) => (element.id || element.textContent.trim().slice(0, 40)) === opener
		);
		if (button) button.click();
		for (const dialog of document.querySelectorAll('dialog[open]')) dialog.close();
	}, name);

/**
 * Opens a panel again: a reader opens one at the size the window has, and one
 * placed beside its button stays where the button was before a resize.
 */
async function openAgain(frame, name) {
	await closeOpened(frame, name);
	await frame.evaluate(() => {
		const button = window.__geometryClicked;
		if (button.isConnected && button.checkVisibility({ visibilityProperty: true })) button.click();
		scrollTo({ top: 0, behavior: 'instant' });
	});
	await stillness(frame);
}

/**
 * Looks at the given documents of a page in every view.
 * @param {string} [opener] - The button that opened the panel being looked at.
 */
async function lookAround(page, documents, context, look, opener) {
	for (const [view, settings] of Object.entries(VIEWS)) {
		await showView(page, settings);
		for (const { frame, name } of documents) {
			const lookAt = async () => {
				if (opener && settings !== VIEWS.computer) await openAgain(frame, opener);
				await settled(frame);
				await look({ page, frame, screen: name || context.route, ...context, view });
			};
			// A page swaps its demos of the app's windows, which have their own walk;
			// any other document that goes away is a hole in this one.
			await (isWindow(name) ? inFrame(frame, lookAt) : lookAt());
		}
	}
	await showView(page, VIEWS.computer);
}

/** Marks a document, so that another one in its place is told apart from it. */
const mark = (frame) => frame.evaluate(() => (window.__geometryWalked = true));

/** Whether the marked document is still there once a click had time to leave it. */
async function stayed(page, frame) {
	await page.waitForTimeout(LEAVE_MS);
	await page.waitForLoadState();
	const marked = await inFrame(frame, () => frame.evaluate(() => window.__geometryWalked === true));
	return marked === true;
}

/**
 * Deals out the views of one route in one language between the workers that walk it.
 * They press the same controls in the same order, and each view goes to the first
 * that reaches it: views dealt in turn gave one worker the two slowest, twice the
 * time of another's.
 * @returns {function(number, number): boolean} Whether the asker looks at a view:
 *   the place of its document in the page, and its own in the document.
 */
function dealViews() {
	const taken = new Set();
	return (document, place) => {
		const view = `${document} ${place}`;
		return !taken.has(view) && Boolean(taken.add(view));
	};
}

/**
 * Looks at a document on each of its views, then unfolded, then in each panel
 * it opens.
 * @param {object} page - The page that shows it.
 * @param {{frame: object, name: string|null}} document - The document.
 * @param {object} where - The route, the language and which views to look at.
 * @param {function(object): Promise<void>} look - Called on each rendering.
 * @param {function(): Promise<void>} reopen - Loads the page again.
 */
async function openEverything(page, document, where, look, reopen) {
	const { share, ...context } = where;
	let shown = document;
	let states = 0;
	const lookNow = async (state, opener) => {
		if (share.takes(states++)) await lookAround(page, [shown], { ...context, state }, look, opener);
	};
	// A tab can open another page (the Comparer's « Optimise »): that page has
	// its own walk, and this one goes on from where it was.
	const comeBack = async () => {
		await reopen();
		shown = documentsOf(page).find(({ name }) => name === document.name);
		assert.ok(shown, `${document.name || where.route} is shown again`);
		await settled(shown.frame);
		await mark(shown.frame);
	};
	const openEach = async (selector, state, close) => {
		const names = [];
		for (let name; (name = await clickNext(shown.frame, selector, names)) !== null; ) {
			names.push(name);
			if (await stayed(page, shown.frame)) {
				await lookNow(state + name, close ? name : undefined);
				if (close) await closeOpened(shown.frame, name);
			} else await comeBack();
		}
	};
	await mark(shown.frame);
	await openEach(TABS, 'tab-', false);
	if (await unfold(shown.frame)) await lookNow('unfolded');
	await openEach(OPENERS, 'open-', true);
}

/**
 * Whether a framed screen is to be opened tab by tab here: once per language,
 * on the page that owns it or else the first that shows it, and never for a window of the app, which
 * has its own walk.
 */
function firstShown(name, { route, opened, language }) {
	if (isWindow(name)) return false;
	const owner = Object.keys(SPLIT).find((each) => SPLIT[each].screen === name);
	if (owner) return route === owner;
	const key = `${name} ${language}`;
	if (!opened.has(key)) opened.set(key, route);
	return opened.get(key) === route;
}

/** Opens one page in one language and looks at it loaded, unfolded and tab by tab. */
async function walkPage(context, inflight, address, job, look) {
	const { route, language, share } = job;
	await frameLanguage(context, language);
	const { page } = await openSitePage(context, inflight, address);
	try {
		const all = documentsOf(page);
		const documents = language === PAGE_LANGUAGE ? all : all.filter(({ name }) => name);
		if (!documents.length) return;
		for (const shown of documents)
			await inFrame(shown.frame, () => assertFrameLanguage(shown.frame));
		if (share.part === 0)
			await lookAround(page, documents, { route, language, state: 'loaded' }, look);
		for (const [place, shown] of documents.entries()) {
			if (shown.name && !firstShown(shown.name, job)) continue;
			const takes = (view) => share.takes(place, view);
			await openEverything(page, shown, { route, language, share: { takes } }, look, () =>
				loadSitePage(page, inflight, address)
			);
		}
	} finally {
		await page.close();
	}
}

/** A job's screen, state and language, for a failure or a time. */
const labelOf = ({ route, target, state, language }) =>
	[route || target.id, state?.name, language].filter(Boolean).join(', ');

/** Runs something and fails when it is not over in time, whatever it waits for. */
async function inTime(run, limitMs) {
	let timer;
	const late = new Promise((_, reject) => {
		timer = setTimeout(() => reject(new Error(`no answer in ${limitMs} ms`)), limitMs);
	});
	try {
		return await Promise.race([run(), late]);
	} finally {
		clearTimeout(timer);
	}
}

/**
 * Runs jobs side by side, each worker taking the next one.
 * @returns {Promise<Array<{job: string, ms: number}>>} How long each one took.
 */
async function together(jobs, workers, run, limitMs = JOB_TIMEOUT_MS) {
	let next = 0;
	const times = [];
	const worker = async () => {
		while (next < jobs.length) {
			const job = jobs[next++];
			const begun = Date.now();
			await inTime(() => run(job), limitMs).catch((error) => {
				throw new Error(`Walk of ${labelOf(job)}: ${error.message}`, { cause: error });
			});
			times.push({ job: labelOf(job), ms: Date.now() - begun });
		}
	};
	await Promise.all(Array.from({ length: workers }, worker));
	return times;
}

/**
 * Walks the app's windows.
 * @param {{browser: object, languages: string[], only: string[]|null, workers: number}} plan
 * @param {function(object): Promise<void>} look - Called on each rendering.
 * @returns {Promise<Array<{job: string, ms: number}>>} How long each job took.
 */
async function walkApp({ browser, languages, only, workers }, look) {
	const server = await serveStatic(APP_SERVE_ROOT, 0);
	const origin = `http://127.0.0.1:${server.address().port}`;
	try {
		return await together(appJobs(languages, only), workers, (job) =>
			walkWindow(browser, origin, job, look)
		);
	} finally {
		await new Promise((resolve) => server.close(resolve));
	}
}

/**
 * The addresses walked in one language. Pages are walked in one language only, so
 * that walk opens every address of a route, the English page's and the French one's;
 * the others look at the frames alone, which one address of each route shows.
 * @param {string} site - The built site.
 * @param {string} language - A key of LANGUAGES.
 * @returns {string[]}
 */
const addressesIn = (site, language) =>
	language === PAGE_LANGUAGE
		? [...new Set(AUDITED_ROUTES.flatMap((route) => [route, pageIn(site, language, route)]))]
		: [...AUDITED_ROUTES];

/**
 * Walks the built site's pages.
 * @param {{browser: object, languages: string[], only: string[]|null, workers: number,
 *   site: string, basePath: string}} plan
 * @param {function(object): Promise<void>} look - Called on each rendering.
 * @returns {Promise<Array<{job: string, ms: number}>>} How long each job took.
 */
async function walkSite({ browser, languages, only, workers, site, basePath }, look) {
	const routesIn = (language) =>
		addressesIn(site, language).filter((route) => !only || only.includes(route));
	const opened = new Map();
	const jobs = languages.flatMap((language) =>
		routesIn(language).flatMap((route) => {
			const takes = dealViews();
			return Array.from({ length: sharesOf(route) }, (_, part) => ({
				route,
				language,
				opened,
				share: { part, takes }
			}));
		})
	);
	return withSite(site, basePath, (origin) =>
		together(jobs, workers, (job) =>
			withSiteContext(
				browser,
				origin,
				{ viewport: { ...VIEWS.computer.viewport }, locale: LANGUAGES[job.language] },
				(context, inflight) => walkPage(context, inflight, origin + basePath + job.route, job, look)
			)
		)
	);
}

module.exports = { addressesIn, dealViews, together, walkApp, walkSite };
