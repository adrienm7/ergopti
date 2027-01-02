// tools/test/screen-reader/dry-reader.cjs

/**
 * ==============================================================================
 * MODULE: Dry Screen Reader
 * DESCRIPTION:
 * The reader that needs none: it says what the accessibility tree of a page holds,
 * so that the walk and its expectations run on any machine. The real readers are in
 * readers.cjs.
 * ==============================================================================
 */

'use strict';

const phrases = require('./phrases.cjs');

// What a live region shows once an action has ended is written within it.
const LIVE_TEXT_MS = 300;
// How the dry reader says a role whose name is not a reader's own words for it
// (NVDA's), so that ROLE_WORDS judges it as it judges the real readers.
const DRY_ROLE_SPEECH = Object.freeze({
	textbox: 'edit',
	searchbox: 'search edit',
	checkbox: 'check box',
	combobox: 'combo box'
});

/**
 * The element holding the keyboard focus, in the page or one of its frames,
 * as its aria snapshot reads it (role, name, states); null when the focus is
 * on no element of the content.
 * @param {object} page
 * @returns {Promise<object|null>}
 */
async function focusedControl(page) {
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
		const control = phrases.parseSnapshotLine(snapshot);
		return control && { ...control, value: phrases.chosenValue(snapshot) };
	}
	return null;
}

/**
 * Has the next Tab reach the first stop of a page. A page that opens with the focus in
 * its search field was walked from there: the field itself was never met.
 * @param {object} page
 */
async function tabFromTop(page) {
	await page.evaluate(() => {
		const start = document.createElement('span');
		start.tabIndex = -1;
		document.body.prepend(start);
		start.focus();
		start.remove();
	});
}

/**
 * The choice of the list a focused field drives, as the page shows it.
 * @param {object} page
 * @returns {Promise<{drives: boolean, choice: string|null}>} Whether the focus is in a
 *   field that filters a list of several choices, and the first line of the one it points
 *   at (what follows, a hint or a mark, may be worded apart); null when it points at none.
 */
async function activeChoice(page) {
	return page.evaluate(() => {
		const field = document.activeElement;
		const drives =
			field?.getAttribute('aria-autocomplete') === 'list' &&
			Array.from(document.querySelectorAll('[role="option"]')).filter((option) =>
				option.checkVisibility()
			).length > 1;
		const active = drives && document.getElementById(field.getAttribute('aria-activedescendant'));
		return { drives, choice: active ? active.innerText.trim().split('\n')[0] : null };
	});
}

/**
 * The active choice of the focused list, when the focus came to it straight from the
 * combo box that drives it.
 * @param {object} page
 * @param {string} from - The id of the element focused before (focusedId).
 * @returns {Promise<string|null>} Its first line; null when the focus is elsewhere or came
 *   from elsewhere, or when the list points at no choice.
 */
async function choiceAfterField(page, from) {
	return page.evaluate((id) => {
		const list = document.activeElement;
		const field = document.getElementById(id);
		if (list?.getAttribute('role') !== 'listbox' || !field?.matches('input[role="combobox"]'))
			return null;
		if (!(field.getAttribute('aria-controls') ?? '').split(/\s+/).includes(list.id)) return null;
		const active = document.getElementById(list.getAttribute('aria-activedescendant'));
		return active ? active.innerText.trim().split('\n')[0] : null;
	}, from);
}

/** The id of the focused element, '' for one without. */
const focusedId = (page) => page.evaluate(() => document.activeElement?.id ?? '');

/**
 * The dry reader: says what the page's accessibility tree holds, the way a
 * reader words it (« name, heading, level n »). It reads the tree through
 * Playwright's aria snapshot, the source of the expectations, so it checks
 * the walk's mechanics (moves, end of walk, live-region capture), not the
 * tree; the tree is the real readers' job.
 */
function dryReader() {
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
			await tabFromTop(page);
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
		async arrow() {
			await page.keyboard.press('ArrowDown');
			const { choice } = await activeChoice(page);
			return choice ? [choice] : [];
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
			await new Promise((resolve) => setTimeout(resolve, LIVE_TEXT_MS));
			return page.evaluate(() => {
				window.__srDryObserver.disconnect();
				return window.__srLive;
			});
		}
	};
}

module.exports = {
	DRY_ROLE_SPEECH,
	activeChoice,
	choiceAfterField,
	dryReader,
	focusedControl,
	focusedId
};
