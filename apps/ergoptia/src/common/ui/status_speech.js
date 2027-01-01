// common/ui/status_speech.js

/**
 * ==============================================================================
 * MODULE: Status Messages For The Screen Reader (page side)
 * DESCRIPTION:
 * Tells the window host each message a page puts in a live region, since
 * WebKitGTK tells the screen reader nothing when the text of a page changes.
 * The Linux driver (core/ui/adapters/status_speech.lua) runs this in every window, in
 * a world of its own: the page neither sees it nor can call its message handler.
 * WebView2 and the WebKit of macOS tell it themselves, so no page loads this file.
 *
 * FEATURES & RATIONALE:
 * 1. A message is said as a browser says it: the whole region when it is atomic
 *    (a status and an alert are), what was added otherwise, and an alert at once.
 *    What a region held when the page opened, or when it came, is no news.
 * 2. Only what is shown counts: a region that appears is said, one that
 *    disappears is not, and neither are the parts hidden from screen readers.
 * 3. A redraw with the same words says nothing. A region emptied first says them
 *    again, which is how a page repeats itself on purpose.
 * ==============================================================================
 */

'use strict';

(() => {
	const REGION = '[aria-live], [role="status"], [role="alert"], [role="log"], output';
	/** Changes this close together are one message: a page writes in several steps. */
	const TOGETHER_MS = 100;
	/** What can show, hide or silence a region, or a part of it. */
	const ATTRIBUTES = ['class', 'hidden', 'style', 'open', 'role', 'aria-hidden', 'aria-live'];

	/** Each region known, with the words it last held. */
	const held = new WeakMap();
	let changes = [];
	let waiting = false;

	/** « assertive », « polite » or « off », as the region or its role says. */
	function urgency(region) {
		const said = region.getAttribute('aria-live');
		if (said) return said;
		return region.getAttribute('role') === 'alert' ? 'assertive' : 'polite';
	}

	function isAtomic(region) {
		const said = region.closest('[aria-atomic]');
		if (said) return said.getAttribute('aria-atomic') === 'true';
		return region.matches('[role="status"], [role="alert"], output');
	}

	function isShown(element) {
		const style = getComputedStyle(element);
		return style.display !== 'none' && element.getAttribute('aria-hidden') !== 'true';
	}

	/** Whether nothing around the node, or itself, is hidden. */
	function isReachable(node) {
		for (let at = node; at; at = at.parentElement) {
			if (at.nodeType === Node.ELEMENT_NODE && !isShown(at)) return false;
		}
		return node.isConnected;
	}

	/** The words of a node as a screen reader finds them. */
	function wordsOf(node) {
		if (node.nodeType === Node.TEXT_NODE) {
			const parent = node.parentElement;
			return parent && getComputedStyle(parent).visibility !== 'visible' ? '' : node.data;
		}
		if (node.nodeType !== Node.ELEMENT_NODE || !isShown(node)) return '';
		const name = node.getAttribute('aria-label') || node.getAttribute('alt');
		if (name) return ` ${name} `;
		const inside = [...node.childNodes].map(wordsOf).join('');
		return getComputedStyle(node).display.startsWith('inline') ? inside : ` ${inside} `;
	}

	const tidy = (words) => words.replace(/\s+/g, ' ').trim();
	const read = (node) => (isReachable(node) ? tidy(wordsOf(node)) : '');
	const regionOf = (node) =>
		(node.nodeType === Node.ELEMENT_NODE ? node : node.parentElement)?.closest(REGION);

	/** The regions a change touches: the one around it, and those it may show or hide. */
	function touched(change) {
		const around = regionOf(change.target);
		const inside = change.type === 'attributes' ? [change.target] : [...change.addedNodes];
		return [
			...(around ? [around] : []),
			...inside
				.filter((node) => node.nodeType === Node.ELEMENT_NODE)
				.flatMap((node) => [
					...(node.matches(REGION) ? [node] : []),
					...node.querySelectorAll(REGION)
				])
		];
	}

	/** Whether the page took everything out of the region before writing in it. */
	function wasEmptied(region, own) {
		return own.some(
			(change) =>
				change.target === region && change.removedNodes.length > 0 && change.addedNodes.length === 0
		);
	}

	/** What was added to a region that is not atomic; all of it when it only appeared. */
	function news(region, own, words) {
		if (isAtomic(region)) return words;
		const added = own
			.filter((change) => change.type !== 'attributes')
			.flatMap((change) =>
				change.type === 'characterData' ? [change.target] : [...change.addedNodes]
			)
			.filter((node) => region.contains(node));
		return tidy([...new Set(added)].map(read).join(' ')) || words;
	}

	function tell(region, own) {
		const known = held.has(region);
		const before = held.get(region) ?? '';
		const words = read(region);
		held.set(region, words);
		const level = urgency(region);
		if (level === 'off' || words === '') return;
		if (!known && level !== 'assertive') return;
		if (words === before && !wasEmptied(region, own)) return;
		window.webkit.messageHandlers.status_speech.postMessage(
			JSON.stringify({ text: news(region, own, words), urgent: level === 'assertive' })
		);
	}

	function flush() {
		waiting = false;
		const byRegion = new Map();
		for (const change of changes) {
			for (const region of touched(change)) {
				if (!byRegion.has(region)) byRegion.set(region, []);
				byRegion.get(region).push(change);
			}
		}
		changes = [];
		for (const [region, own] of byRegion) if (region.isConnected) tell(region, own);
	}

	for (const region of document.querySelectorAll(REGION)) held.set(region, read(region));
	new MutationObserver((batch) => {
		changes.push(...batch);
		if (waiting) return;
		waiting = true;
		setTimeout(flush, TOGETHER_MS);
	}).observe(document.documentElement, {
		subtree: true,
		childList: true,
		characterData: true,
		attributes: true,
		attributeFilter: ATTRIBUTES
	});
})();
