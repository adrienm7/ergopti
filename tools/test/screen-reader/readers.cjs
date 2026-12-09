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
 * for live regions). Each move returns the phrases said since it began.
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
// Pause between polls of the reader's log while waiting.
const POLL_MS = 200;
// Attempts at bringing the browser window in front of the reader.
const MAX_FOCUS_ATTEMPTS = 10;

const delay = (milliseconds) => new Promise((resolve) => setTimeout(resolve, milliseconds));

/** Folds a title the way the navigate helpers compare window titles. */
function cleanTitle(text) {
	return String(text || '')
		.toLowerCase()
		.replace(/[|¦:;'"`\-‐–—·_()[\]{}\\^~]/g, ' ')
		.replace(/\s+/g, ' ')
		.trim();
}

/**
 * Wraps a Guidepup reader: every move returns the phrases said during it.
 * @param {object} reader - nvda, voiceOver or orca from @guidepup/guidepup.
 * @param {object} hooks - { toContent(page), landmarks: boolean }.
 */
function guidepupReader(name, reader, hooks) {
	const said = async (move) => {
		const before = (await reader.spokenPhraseLog()).length;
		await move();
		const log = await reader.spokenPhraseLog();
		return log.slice(before);
	};
	return {
		name,
		landmarks: hooks.landmarks,
		start: () => reader.start({ capture: 'initial' }),
		stop: () => reader.stop(),
		toContent: (page) => hooks.toContent(page),
		// Full capture: Orca says a heading's name and its role as two
		// utterances and echoes the Tab key before the focused control, which
		// the default capture of the first utterance cut off.
		nextHeading: () => said(() => reader.nextHeading({ capture: true })),
		nextLandmark: () => said(() => reader.nextLandmark({ capture: true })),
		tab: () => said(() => reader.press('Tab', { capture: true })),
		async during(action) {
			const before = (await reader.spokenPhraseLog()).length;
			await action();
			const deadline = Date.now() + LIVE_REGION_WAIT_MS;
			while (Date.now() < deadline) await delay(POLL_MS);
			// A reader logs a queued polite region only once it has said it:
			// the log is read after the whole wait.
			const log = await reader.spokenPhraseLog();
			return log.slice(before);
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
	const toTop = { keyCode: [WindowsKeyCodes.Home], modifiers: [WindowsModifiers.Control] };
	const switchApplication = {
		keyCode: [WindowsKeyCodes.Escape],
		modifiers: [WindowsModifiers.Alt]
	};
	return guidepupReader('nvda', nvda, {
		landmarks: true,
		async toContent(page) {
			await nvda.perform(NVDAKeyCodeCommands.exitFocusMode, { capture: false });
			const title = cleanTitle(await page.title());
			for (let attempt = 0; ; attempt++) {
				await nvda.perform(NVDAKeyCodeCommands.reportTitle);
				const window = cleanTitle(await nvda.lastSpokenPhrase());
				if ((title && window.startsWith(title)) || window.includes('chrome for testing')) break;
				if (attempt === MAX_FOCUS_ATTEMPTS)
					throw new Error('NVDA could not reach the browser window « ' + title + ' »: ' + window);
				await nvda.perform(switchApplication, { capture: false });
				await delay(500);
			}
			await page.bringToFront();
			await page.locator('body').focus();
			await page.locator('body').click({ position: { x: 1, y: 1 } });
			await page.locator('body').blur();
			await nvda.perform(NVDAKeyCodeCommands.readNextFocusableItem, { capture: false });
			await nvda.perform(NVDAKeyCodeCommands.toggleBetweenBrowseAndFocusMode, { capture: false });
			await nvda.perform(NVDAKeyCodeCommands.toggleBetweenBrowseAndFocusMode, { capture: false });
			await nvda.perform(NVDAKeyCodeCommands.exitFocusMode, { capture: false });
			// Browse mode, or the walk's H and D keys are typed into the field
			// that has the focus: no element keeps it, and NVDA says which mode a
			// toggle leaves it in, so a second toggle fixes a focus mode.
			await page.evaluate(() => document.activeElement?.blur());
			await nvda.perform(NVDAKeyCodeCommands.toggleBetweenBrowseAndFocusMode, { capture: true });
			if (/focus mode/i.test(await nvda.lastSpokenPhrase()))
				await nvda.perform(NVDAKeyCodeCommands.toggleBetweenBrowseAndFocusMode, {
					capture: true
				});
			if (!/browse mode/i.test(await nvda.lastSpokenPhrase()))
				throw new Error('NVDA did not enter browse mode: ' + (await nvda.lastSpokenPhrase()));
			await nvda.perform(toTop, { capture: false });
			await nvda.perform(NVDAKeyCodeCommands.stopSpeech, { capture: false });
		}
	});
}

/** Orca on Linux (Xvfb, AT-SPI and speech-dispatcher started by Guidepup). */
function orcaReader() {
	const { orca, orcaKeyCodeCommands } = require('@guidepup/guidepup');
	const { execFileSync } = require('node:child_process');
	return guidepupReader('orca', orca, {
		landmarks: true,
		async toContent(page) {
			const title = cleanTitle(await page.title());
			for (let attempt = 0; ; attempt++) {
				await orca.perform(orcaKeyCodeCommands.WhereAmIPresenter.PresentTitle, {
					capture: 'initial'
				});
				if (cleanTitle(await orca.lastSpokenPhrase()).includes(title)) break;
				if (attempt === MAX_FOCUS_ATTEMPTS)
					throw new Error('Orca could not reach the browser window « ' + title + ' »');
				execFileSync('xdotool', ['key', '--clearmodifiers', 'alt+Tab']);
				await delay(200);
			}
			await page.bringToFront();
			await page.locator('body').focus();
			await page.locator('body').click({ position: { x: 1, y: 1 } });
			await page.locator('body').blur();
			await orca.perform(orcaKeyCodeCommands.CaretNavigator.StartOfFile, { capture: false });
		}
	});
}

/**
 * VoiceOver on macOS. Its « next landmark » command is the auto web spot,
 * not the landmark rotor, so the landmark walk is left to the other readers
 * and to the outline gate (heading-landmarks.cjs).
 * @param {string} applicationId - The browser's bundle identifier.
 */
function voiceOverReader(applicationId) {
	const {
		voiceOver,
		voiceOverKeyCodeCommands,
		MacOSKeyCodes,
		macOSActivateId
	} = require('@guidepup/guidepup');
	return guidepupReader('voiceover', voiceOver, {
		landmarks: false,
		async toContent(page) {
			await macOSActivateId(applicationId);
			await voiceOver.perform({ keyCode: MacOSKeyCodes.Control }, { capture: false });
			await page.bringToFront();
			await page.locator('body').waitFor();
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
					await voiceOver.perform(voiceOverKeyCodeCommands.openItemChooser, { capture: true });
					opened = (await voiceOver.lastSpokenPhrase()).toLowerCase().includes('item chooser');
				}
				if (!opened) throw new Error('VoiceOver did not open its item chooser');
				let matched = false;
				for (const character of 'web content') {
					await voiceOver.type(character, { capture: 'initial' });
					if ((await voiceOver.lastSpokenPhrase()).toLowerCase().includes('web content')) {
						matched = true;
						break;
					}
				}
				if (!matched) throw new Error('VoiceOver found no « web content » in its item chooser');
				await voiceOver.perform({ keyCode: MacOSKeyCodes.Enter }, { capture: false });
				await voiceOver.interact({ capture: false });
			} finally {
				await page.evaluate(() => document.querySelector('#__sr_marker__')?.remove());
			}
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
			const role = { textbox: 'edit', checkbox: 'check box', combobox: 'combo box' }[control.role];
			return [[control.name, role || control.role, ...states].join(', ')];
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
			await action();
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

module.exports = { LIVE_REGION_WAIT_MS, focusedControl, openReader };
