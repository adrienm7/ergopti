// packages/analysis/analyzer/src/web/comparer/shared_view.js

/**
 * ==============================================================================
 * MODULE: From One Tab of the Analyser to the Next
 * DESCRIPTION:
 * The Comparer and the Optimiser are two pages under one bar of tabs
 * (tabs_markup.js). A tab of the other page opens it on the same text and
 * keyboard: the app's window through its host, the site and a page alone through
 * this browser tab's storage. Needs corpus_files.js.
 * ==============================================================================
 */

window.LAYOUT_ANALYSIS_SHARED_VIEW = (function () {
	'use strict';

	const FILES = window.LAYOUT_ANALYSIS_FILES;
	// Each page: where its view waits, the message its frame answers, its address.
	const PAGES = {
		comparer: {
			key: 'ergopti.studio.comparer_view.v1',
			message: FILES.OPEN_COMPARER_MESSAGE,
			address: '../layout_analysis/index.html'
		},
		optimizer: {
			key: 'ergopti.studio.optimizer_view.v1',
			message: FILES.OPEN_OPTIMIZER_MESSAGE,
			address: '../layout_optimizer/index.html'
		}
	};

	/**
	 * Makes the bar's tabs of the other page open it.
	 * @param {Element} root - The mounted page.
	 * @param {'comparer'|'optimizer'} page - The other page.
	 * @param {function(): {corpus: string, keyboard: string}} inUse - What is shared.
	 * @param {function(object): void} [host] - The app window's own way to it.
	 */
	function wire(root, page, inUse, host) {
		for (const button of root.querySelectorAll('button[data-go]'))
			button.addEventListener('click', () => {
				const shared = Object.assign({ view: button.dataset.go }, inUse());
				if (typeof host === 'function') {
					host(shared);
					return;
				}
				const { key, message, address } = PAGES[page];
				try {
					window.sessionStorage.setItem(key, JSON.stringify(shared));
				} catch {
					// Unavailable storage: the other page opens on its own text and keyboard.
				}
				if (window.parent !== window) window.parent.postMessage({ type: message }, location.origin);
				else location.href = new URL(`${address}${location.search}`, location.href).href;
			});
	}

	/**
	 * Takes what the other page handed over, once.
	 * @param {'comparer'|'optimizer'} page - The page that asks.
	 * @returns {{view: string, corpus: string, keyboard: string}|null}
	 */
	function take(page) {
		const { key } = PAGES[page];
		try {
			const text = window.sessionStorage.getItem(key);
			window.sessionStorage.removeItem(key);
			return JSON.parse(text);
		} catch {
			return null;
		}
	}

	/**
	 * Chooses what is shared in a page's own lists, as its reader would: a text
	 * or a keyboard the page does not list leaves its choice alone.
	 * @param {HTMLSelectElement} corpora
	 * @param {HTMLSelectElement} keyboards
	 * @param {{corpus: string, keyboard: string}} shared
	 */
	function choose(corpora, keyboards, shared) {
		for (const [select, value] of [
			[corpora, shared.corpus],
			[keyboards, shared.keyboard]
		]) {
			const known = Array.from(select.options).some((option) => option.value === value);
			if (!known || select.value === value) continue;
			select.value = value;
			select.dispatchEvent(new Event('change', { bubbles: true }));
		}
	}

	return { wire, take, choose };
})();
