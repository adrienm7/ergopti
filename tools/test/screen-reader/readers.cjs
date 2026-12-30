// tools/test/screen-reader/readers.cjs

/**
 * ==============================================================================
 * MODULE: Screen Readers
 * DESCRIPTION:
 * One small interface over the three real screen readers Guidepup drives
 * (NVDA on Windows, VoiceOver on macOS, Orca on Linux) and a « dry » reader
 * that speaks the page's own accessibility tree, so the walk in run.cjs runs
 * on any machine without a reader: the dry reader proves the walk and its
 * expectations locally, the real ones prove what a blind user hears in CI.
 *
 * Each reader answers: start, stop, toContent(page) (put its cursor at the top
 * of the page's content, the browser window in front), nextHeading,
 * nextLandmark, tab, and during(action) (what it said while an action ran,
 * for live regions; the action is given settle(), which waits until the
 * reader has said what the page owes it so far). Each move returns every phrase said from its start
 * until the reader is silent again (transcript.cjs).
 *
 * The moves to the web content follow @guidepup/playwright 0.21.0
 * (navigate*ToWebContent, MIT licence, Craig Morten), rewritten here because
 * that package needs @playwright/test, which this repository does not use.
 * ==============================================================================
 */

'use strict';

// How long a live-region announcement may take to be said once the page
// changed: the readers queue a polite region behind what they are saying.
const LIVE_REGION_WAIT_MS = 4000;
// Attempts at bringing the browser window in front of the reader, and at
// hearing the reader read the top of the page.
const MAX_FOCUS_ATTEMPTS = 10;
// Starts of a reader before the run fails.
const READER_START_ATTEMPTS = 3;
// Reaches of a page by Orca before its walk fails: its window, then its top.
const ORCA_REACH_ATTEMPTS = 3;
// Pause between two such attempts: long enough for a window manager-less X
// server or Windows to hand the focus over.
const FOCUS_RETRY_MS = 500;
// The text the walk puts first in the page: the readers' cursor is on it once
// at the top, so the first next-heading or next-landmark move reaches the
// page's first heading or landmark even when it is the page's first line, and
// hearing it proves the reader's copy of the page (NVDA's virtual buffer,
// Orca's document) holds the page as loaded.
const TOP_MARKER_TEXT = 'Screen reader walk start';

// How the dry reader says a role whose name is not a reader's own words for it
// (NVDA's), so that ROLE_WORDS judges it as it judges the real readers.
const DRY_ROLE_SPEECH = Object.freeze({
	textbox: 'edit',
	searchbox: 'search edit',
	checkbox: 'check box',
	combobox: 'combo box'
});

const delay = (milliseconds) => new Promise((resolve) => setTimeout(resolve, milliseconds));
const { createTranscript, pollSpeech, tapClient } = require('./transcript.cjs');

/** Folds a title the way the navigate helpers compare window titles. */
function cleanTitle(text) {
	return String(text || '')
		.toLowerCase()
		.replace(/[|¦:;'"`\-‐–—·_()[\]{}\\^~]/g, ' ')
		.replace(/\s+/g, ' ')
		.trim();
}

/**
 * Puts the top marker first in the page, as plain text: no heading, landmark
 * or focusable element, so the outline the walk expects is unchanged.
 * @param {object} page
 */
async function insertTopMarker(page) {
	await page.evaluate((text) => {
		if (document.getElementById('__sr_top__')) return;
		const marker = document.createElement('div');
		marker.id = '__sr_top__';
		marker.textContent = text;
		marker.style.cssText =
			'position:absolute;top:0;left:0;width:1px;height:1px;overflow:hidden;clip:rect(0 0 0 0);white-space:nowrap';
		document.body.prepend(marker);
	}, TOP_MARKER_TEXT);
}

/**
 * Moves the reader to the top of the page until it says the top marker: the
 * reader has the page as loaded and its cursor before the first heading.
 * @param {ReturnType<typeof createTranscript>} transcript
 * @param {function(): Promise<void>} toTop - The reader's move to the top.
 * @param {string} name - The reader, for the error.
 */
async function readTopMarker(transcript, toTop, name) {
	let said = [];
	for (let attempt = 0; attempt < MAX_FOCUS_ATTEMPTS; attempt++) {
		await transcript.quiet();
		const mark = transcript.mark();
		await toTop();
		said = await transcript.collect(mark);
		if (said.some((phrase) => phrase.includes(TOP_MARKER_TEXT))) {
			// What the page load still owes (Orca's « Finished loading ») is said
			// now, before the walk's first move, not inside it.
			await transcript.quiet({ observe: true });
			return;
		}
		await delay(FOCUS_RETRY_MS);
	}
	throw new Error(name + ' never read the top of the page: ' + said.join(' | '));
}

/**
 * Reads the top of the page with no field holding the focus once the reader
 * settled: a page that focuses its field from a timer after load (the token
 * prompt retries at 50 and 150 ms) took the focus back after the walk's
 * blur on some runs, and a reader in a field's focus mode moves to no
 * heading, so the walk heard nothing there. The focus is checked after the
 * reader settled and taken back until it stays on the page.
 * @param {object} page
 * @param {ReturnType<typeof createTranscript>} transcript
 * @param {{name: string, leaveField: function(): Promise<void>, toTop: function(): Promise<void>}} reader
 */
async function readTopUnfocused(page, transcript, { name, leaveField, toTop }) {
	let focused = '';
	for (let attempt = 0; attempt < MAX_FOCUS_ATTEMPTS; attempt++) {
		await page.evaluate(() => document.activeElement?.blur());
		await leaveField();
		await readTopMarker(transcript, toTop, name);
		focused = await page.evaluate(() => document.activeElement?.tagName || 'BODY');
		if (focused === 'BODY') return;
	}
	throw new Error(name + ': a field of the page kept the focus before the walk: ' + focused);
}

/**
 * Wraps a Guidepup reader whose every utterance a transcript holds (NVDA,
 * Orca, VoiceOver): each move waits for the reader to be silent, sends its
 * command without Guidepup's capture, and returns every utterance said until
 * the reader is silent again.
 * @param {string} name
 * @param {object} reader - nvda, orca or voiceOver from @guidepup/guidepup.
 * @param {ReturnType<typeof createTranscript>} transcript
 * @param {{toContent(page): Promise<void>, landmarks: boolean, liveUnheard?: boolean,
 *   recorder?: ReturnType<typeof pollSpeech>,
 *   headingAsked?: function(string[], function): Promise<string[]>}} hooks -
 *   headingAsked: completes what a heading move said; recorder: the speech
 *   poll of a reader with no speech event, run from start to stop;
 *   liveUnheard: its transcript may hold no live-region announcement, which
 *   the walk's calibration then measures instead of failing.
 */
function transcribedReader(name, reader, transcript, hooks) {
	const listening = () => hooks.recorder?.check();
	const move = async (command) => {
		listening();
		await transcript.quiet();
		const mark = transcript.mark();
		await command();
		const said = await transcript.collect(mark);
		listening();
		return said;
	};
	return {
		name,
		landmarks: hooks.landmarks,
		liveUnheard: hooks.liveUnheard === true,
		start: async () => {
			// A cold reader may miss Guidepup's wait for its service once; Guidepup
			// stops what it started before it throws, so a start is tried again.
			for (let attempt = 1; ; attempt++)
				try {
					await reader.start({ capture: 'initial' });
					break;
				} catch (error) {
					if (attempt === READER_START_ATTEMPTS) throw error;
					console.log(`  ${name} did not start (attempt ${attempt}): ${error.message}`);
				}
			if (hooks.recorder) await hooks.recorder.start();
			// The reader's welcome and the desktop it first reads are said now.
			await transcript.quiet({ observe: true });
		},
		async stop() {
			if (hooks.recorder) await hooks.recorder.stop();
			await reader.stop();
		},
		toContent: (page) => hooks.toContent(page),
		async nextHeading() {
			const said = await move(() => reader.nextHeading({ capture: false }));
			return hooks.headingAsked ? hooks.headingAsked(said, move) : said;
		},
		nextLandmark: () => move(() => reader.nextLandmark({ capture: false })),
		tab: () => move(() => reader.press('Tab', { capture: false })),
		async during(action) {
			listening();
			await transcript.quiet();
			const mark = transcript.mark();
			await action({ settle: () => transcript.quiet({ observe: true }) });
			const said = await transcript.collect(mark, LIVE_REGION_WAIT_MS);
			listening();
			return said;
		}
	};
}

/** NVDA on Windows, in browse mode on the web content. */
function nvdaReader() {
	const {
		nvda,
		NVDAKeyCodeCommands,
		WindowsKeyCodes,
		WindowsModifiers
	} = require('@guidepup/guidepup');
	const transcript = createTranscript();
	tapClient(
		require('@guidepup/guidepup/lib/windows/NVDA/NVDAClient').NVDAClient,
		'speak',
		transcript
	);
	const toTop = { keyCode: [WindowsKeyCodes.Home], modifiers: [WindowsModifiers.Control] };
	const switchApplication = {
		keyCode: [WindowsKeyCodes.Escape],
		modifiers: [WindowsModifiers.Alt]
	};
	return transcribedReader('nvda', nvda, transcript, {
		landmarks: true,
		async toContent(page) {
			await nvda.perform(NVDAKeyCodeCommands.exitFocusMode, { capture: false });
			const title = cleanTitle(await page.title());
			for (let attempt = 0; ; attempt++) {
				await transcript.quiet();
				const mark = transcript.mark();
				await nvda.perform(NVDAKeyCodeCommands.reportTitle, { capture: false });
				const window = cleanTitle((await transcript.collect(mark)).join(' '));
				if ((title && window.startsWith(title)) || window.includes('chrome for testing')) break;
				if (attempt === MAX_FOCUS_ATTEMPTS)
					throw new Error('NVDA could not reach the browser window « ' + title + ' »: ' + window);
				await nvda.perform(switchApplication, { capture: false });
				await delay(FOCUS_RETRY_MS);
			}
			await page.bringToFront();
			await page.locator('body').focus();
			await page.locator('body').click({ position: { x: 1, y: 1 } });
			await page.locator('body').blur();
			// Browse mode, or the walk's H and D keys are typed into a field: NVDA
			// leaves browse mode on its own when the focus lands in a field (the
			// guidepup helper's Tab put it in the try page's layout list). Escape
			// leaves such a focus mode, and no element keeps the focus after it, so
			// NVDA stays in the document's browse mode; NVDA does not say its mode
			// to the capture, so the page's focus is what is checked.
			await insertTopMarker(page);
			await readTopUnfocused(page, transcript, {
				name: 'NVDA',
				leaveField: () => nvda.perform(NVDAKeyCodeCommands.exitFocusMode, { capture: false }),
				toTop: () => nvda.perform(toTop, { capture: false })
			});
		}
	});
}

/**
 * Gives the browser window of a page the X input focus. The Orca job's X
 * server runs no window manager, so no Alt+Tab exists and the focus follows
 * the pointer: a window smaller than the screen (most app windows) never got
 * it unless the pointer happened to be over it. The window is found by its
 * title, raised, given the focus and the pointer.
 * @param {string} title - The page's title.
 */
function focusXWindow(title) {
	const { execFileSync } = require('node:child_process');
	if (!title) throw new Error('A page without a title cannot be found among the X windows');
	const pattern = title.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
	let ids = [];
	try {
		ids = execFileSync('xdotool', ['search', '--onlyvisible', '--name', pattern], {
			encoding: 'utf8'
		})
			.split('\n')
			.filter(Boolean);
	} catch (_) {
		// xdotool exits 1 when no window matches: the window is not mapped yet.
		return false;
	}
	if (ids.length === 0) return false;
	const id = ids[ids.length - 1];
	execFileSync('xdotool', ['windowraise', id]);
	execFileSync('xdotool', ['windowfocus', '--sync', id]);
	execFileSync('xdotool', ['mousemove', '--window', id, '20', '20']);
	return true;
}

/**
 * Whether Orca said what a heading is. Jumping from one heading to the next it says
 * the text alone, and nothing for a text of one letter: its role is said again only
 * when it is asked where it is (speech_generator.py, _should_speak_role, Orca 51).
 * @param {string[]} said What the move said.
 * @returns {boolean}
 */
const headingIsWhole = (said) => /\bheading/i.test(said.join(' '));

/** Orca on Linux (Xvfb, AT-SPI and speech-dispatcher started by Guidepup). */
function orcaReader() {
	const { orca, orcaKeyCodeCommands } = require('@guidepup/guidepup');
	const transcript = createTranscript();
	const client = tapClient(
		require('@guidepup/guidepup/lib/linux/Orca/OrcaClient').OrcaClient,
		'speech',
		transcript
	);
	const inFocusMode = () => client().service.DocumentPresenter.runtimeGetters.InFocusMode.get();
	return transcribedReader('orca', orca, transcript, {
		landmarks: true,
		headingAsked: async (said, move) => [
			...said,
			...(headingIsWhole(said)
				? []
				: await move(() =>
						orca.perform(orcaKeyCodeCommands.WhereAmIPresenter.WhereAmIBasic, { capture: false })
					))
		],
		// A window Orca read by its title still answered nothing at its top on
		// some runs (three live states of two runs of one commit, ten tries
		// each): the window is reached again, a bounded number of times.
		async toContent(page) {
			for (let attempt = 1; ; attempt++)
				try {
					return await this.reachTop(page);
				} catch (error) {
					if (attempt === ORCA_REACH_ATTEMPTS || !/never read the top/.test(error.message))
						throw error;
					console.log(
						`  Orca did not read the top (attempt ${attempt}): reaching the window again`
					);
				}
		},
		async reachTop(page) {
			const rawTitle = await page.title();
			const title = cleanTitle(rawTitle);
			let window = '';
			for (let attempt = 0; ; attempt++) {
				focusXWindow(rawTitle);
				await transcript.quiet();
				const mark = transcript.mark();
				await orca.perform(orcaKeyCodeCommands.WhereAmIPresenter.PresentTitle, {
					capture: false
				});
				window = cleanTitle((await transcript.collect(mark)).join(' '));
				if (window.includes(title)) break;
				if (attempt === MAX_FOCUS_ATTEMPTS)
					throw new Error('Orca could not reach the browser window « ' + title + ' »: ' + window);
				await delay(FOCUS_RETRY_MS);
			}
			await page.bringToFront();
			await page.locator('body').focus();
			await page.locator('body').click({ position: { x: 1, y: 1 } });
			await page.locator('body').blur();
			await insertTopMarker(page);
			// Orca stays in a field's focus mode after the field lost the focus,
			// and its structural navigation then moves to no heading (the numeric
			// prompt and the layout manager were heard with no heading on some
			// runs): its mode is read and set back to browse mode.
			await readTopUnfocused(page, transcript, {
				name: 'Orca',
				leaveField: async () => {
					for (let toggles = 0; (await inFocusMode()) && toggles < 2; toggles++)
						await orca.perform(orcaKeyCodeCommands.DocumentPresenter.TogglePresentationMode, {
							capture: false
						});
					if (await inFocusMode()) throw new Error('Orca stayed in focus mode');
				},
				toTop: () =>
					orca.perform(orcaKeyCodeCommands.CaretNavigator.StartOfFile, { capture: false })
			});
		}
	});
}

/**
 * VoiceOver on macOS. Its « next landmark » command is the auto web spot,
 * not the landmark rotor, so the landmark walk is left to the other readers
 * and to the outline gate (heading-landmarks.cjs). VoiceOver has no speech
 * event: its last phrase is polled from start to stop into the transcript
 * (pollSpeech), and each move is judged on it as NVDA's and Orca's are.
 * @param {string} applicationId - The browser's bundle identifier.
 */
function voiceOverReader(applicationId) {
	const {
		voiceOver,
		voiceOverKeyCodeCommands,
		MacOSKeyCodes,
		macOSActivateId
	} = require('@guidepup/guidepup');
	const { lastSpokenPhrase } = require('@guidepup/guidepup/lib/macOS/VoiceOver/lastSpokenPhrase');
	const { cleanSpokenPhrase } = require('@guidepup/guidepup/lib/macOS/VoiceOver/cleanSpokenPhrase');
	const transcript = createTranscript();
	const recorder = pollSpeech(transcript, async () => cleanSpokenPhrase(await lastSpokenPhrase()));
	return transcribedReader('voiceover', voiceOver, transcript, {
		landmarks: false,
		// Its last phrase holds what it said on moving, never a live region's
		// announcement: a polite region and an alert, each a sentence of several
		// seconds, were absent from a capture read every 20 ms in WebKit and in
		// Chromium (2026-12-13). The walk calibrates it on each run.
		liveUnheard: true,
		recorder,
		async toContent(page) {
			await macOSActivateId(applicationId);
			await voiceOver.perform({ keyCode: MacOSKeyCodes.Control }, { capture: false });
			await page.bringToFront();
			await page.locator('body').waitFor();
			// Its cursor enters on the field below and moves to what follows once that is
			// removed. A title there was then under the cursor, and the next heading skipped
			// it: four windows that begin by their title had it « not announced ».
			await insertTopMarker(page);
			let entered = 0;
			await page.evaluate(() => {
				const marker = document.createElement('input');
				marker.id = '__sr_marker__';
				marker.readOnly = true;
				marker.tabIndex = -1;
				marker.setAttribute('aria-label', 'Guidepup Marker');
				marker.style.cssText =
					'position:absolute;width:1px;height:1px;overflow:hidden;clip:rect(0 0 0 0)';
				document.body.prepend(marker);
			});
			try {
				let opened = false;
				for (let attempt = 0; attempt < MAX_FOCUS_ATTEMPTS && !opened; attempt++) {
					await voiceOver.perform({ keyCode: MacOSKeyCodes.Escape }, { capture: false });
					await transcript.quiet();
					const mark = transcript.mark();
					await voiceOver.perform(voiceOverKeyCodeCommands.openItemChooser, { capture: false });
					opened = (await transcript.collect(mark)).some((text) =>
						text.toLowerCase().includes('item chooser')
					);
				}
				if (!opened) throw new Error('VoiceOver did not open its item chooser');
				let matched = false;
				for (const character of 'web content') {
					const mark = transcript.mark();
					await voiceOver.type(character, { capture: false });
					if (
						(await transcript.collect(mark)).some((text) =>
							text.toLowerCase().includes('web content')
						)
					) {
						matched = true;
						break;
					}
				}
				if (!matched) throw new Error('VoiceOver found no « web content » in its item chooser');
				entered = transcript.mark();
				await voiceOver.perform({ keyCode: MacOSKeyCodes.Enter }, { capture: false });
				await voiceOver.interact({ capture: false });
			} finally {
				await page.evaluate(() => document.querySelector('#__sr_marker__')?.remove());
			}
			// Its cursor need not enter on the field: on an Intel Mac one page of the site
			// lost its title in both walks while the marker stood before it (run 52838250533).
			await voiceOver.perform(voiceOverKeyCodeCommands.moveToAreaTop, { capture: false });
			// What entering the web content owes is said now, before the first move.
			await transcript.quiet({ observe: true });
			return transcript.since(entered);
		}
	});
}

/**
 * The dry reader: says what the page's accessibility tree holds, the way a
 * reader words it (« name, heading, level n »). It reads the tree through
 * Playwright's aria snapshot, the source of the expectations, so it checks
 * the walk's mechanics (moves, end of walk, live-region capture), not the
 * tree; the tree is the real readers' job.
 */
function dryReader() {
	const phrases = require('./phrases.cjs');
	let page = null;
	let outline = null;
	let heading = 0;
	let landmark = 0;
	return {
		name: 'dry',
		landmarks: true,
		start: async () => {},
		stop: async () => {},
		async toContent(target) {
			page = target;
			outline = phrases.outlineOfSnapshot(await page.locator('body').ariaSnapshot());
			heading = 0;
			landmark = 0;
		},
		async nextHeading() {
			const item = outline.headings[heading++];
			return [item ? item.name + ', heading, level ' + item.level : 'no next heading'];
		},
		async nextLandmark() {
			const item = outline.landmarks[landmark++];
			return [
				item ? item.role + ' landmark' + (item.name ? ', ' + item.name : '') : 'no next landmark'
			];
		},
		async tab() {
			await page.keyboard.press('Tab');
			const control = await focusedControl(page);
			if (!control) return [];
			const states = [];
			if (control.checked === true) states.push('checked');
			if (control.checked === false) states.push('not checked');
			if (control.expanded === true) states.push('expanded');
			if (control.expanded === false) states.push('collapsed');
			if (control.pressed === true) states.push('pressed');
			if (control.disabled === true) states.push('unavailable');
			const role = DRY_ROLE_SPEECH[control.role] || control.role;
			return [[control.name, role, ...states].join(', ')];
		},
		async during(action) {
			await page.evaluate(() => {
				window.__srLive = [];
				const observer = new MutationObserver(() => {
					for (const region of document.querySelectorAll(
						'[aria-live]:not([aria-live="off"]), [role="status"], [role="alert"], [role="log"], output'
					))
						if (region.checkVisibility() && region.textContent.trim())
							window.__srLive.push(region.textContent.trim());
				});
				observer.observe(document.body, {
					subtree: true,
					childList: true,
					characterData: true,
					attributes: true
				});
				window.__srDryObserver = observer;
			});
			// The dry reader speaks the tree at once: nothing to wait for.
			await action({ settle: async () => {} });
			await delay(300);
			return page.evaluate(() => {
				window.__srDryObserver.disconnect();
				return window.__srLive;
			});
		}
	};
}

/**
 * The element holding the keyboard focus, in the page or one of its frames,
 * as its aria snapshot reads it (role, name, states); null when the focus is
 * on no element of the content.
 * @param {object} page
 * @returns {Promise<object|null>}
 */
async function focusedControl(page) {
	const { parseSnapshotLine } = require('./phrases.cjs');
	for (const frame of page.frames()) {
		let focused = false;
		try {
			// Marked rather than matched with :focus, which does not reach into a
			// shadow root; the mark is removed at once.
			focused = await frame.evaluate(() => {
				for (const old of document.querySelectorAll('[data-sr-focus]'))
					old.removeAttribute('data-sr-focus');
				let active = document.activeElement;
				while (active && active.shadowRoot && active.shadowRoot.activeElement)
					active = active.shadowRoot.activeElement;
				if (
					!document.hasFocus() ||
					!active ||
					active === document.body ||
					active === document.documentElement ||
					active.tagName === 'IFRAME' ||
					!active.isConnected
				)
					return false;
				active.setAttribute('data-sr-focus', '');
				return true;
			});
		} catch (_) {
			continue;
		}
		if (!focused) continue;
		const marked = frame.locator('[data-sr-focus]');
		const snapshot = await marked.ariaSnapshot({ timeout: 5000 });
		await marked.evaluate((element) => element.removeAttribute('data-sr-focus'));
		return parseSnapshotLine(snapshot);
	}
	return null;
}

/**
 * The reader a run asks for, and the browser it reads best.
 * @param {string} name - nvda, voiceover, orca or dry.
 * @returns {{reader: object, browser: string}}
 */
function openReader(name) {
	if (name === 'nvda') return { reader: nvdaReader(), browser: 'chromium' };
	if (name === 'orca') return { reader: orcaReader(), browser: 'firefox' };
	if (name === 'voiceover')
		return { reader: voiceOverReader('com.google.chrome.for.testing'), browser: 'chromium' };
	if (name === 'dry') return { reader: dryReader(), browser: 'chromium' };
	throw new Error('Unknown screen reader: ' + name);
}

module.exports = {
	DRY_ROLE_SPEECH,
	LIVE_REGION_WAIT_MS,
	focusedControl,
	headingIsWhole,
	openReader
};
