// packages/features/touch-keyboard/src/web/app_page.js

/**
 * ==============================================================================
 * MODULE: A Page Of The Computers, Inside A Phone Application
 * DESCRIPTION:
 * The page's side of the frame that WebPage.java and WebPage.swift are the other
 * side of. A page says what it wants with APP_PAGE.send() and hears the
 * application through APP_PAGE.on(); each message is one JSON text with the
 * version of the contract (docs/app_pages.md, app_pages.json).
 *
 * FEATURES & RATIONALE:
 * 1. First script of the page: i18n.js finds the language and the texts here.
 * 2. Nothing is lost at the start: what the page says before the application
 *    listens waits, and the application speaks only once the page is ready.
 * 3. A page made for the computers' windows runs unchanged: what it posts to its
 *    host (host_bridge.js) reaches the application as a « post » message, and
 *    the application answers the same way.
 * ==============================================================================
 */

/* exported APP_PAGE */
var APP_PAGE = (function () {
	'use strict';

	const VERSION = 1;
	/** The name under which WKWebView gives the application to the page. */
	const HANDLER = 'page';
	const NAME = /^[a-z][a-z_]*$/;

	const heard = new Map();
	/** What to call with a text for the application; null until it listens. */
	let deliver = null;
	let waiting = [];

	// i18n.js reads both before the document is ready.
	window.__i18n_base = 'texts/';
	window._i18n_locale = new URLSearchParams(window.location.search).get('lang') || 'en';

	/**
	 * Tells the application something.
	 * @param {string} name - What: a name of the frame (docs/app_pages.md) or of the page.
	 * @param {object} [data] - What goes with it.
	 */
	function send(name, data) {
		if (!NAME.test(name)) throw new Error(`app page: no message ${name}`);
		const text = JSON.stringify({ ...data, v: VERSION, do: name });
		if (deliver) deliver(text);
		else waiting.push(text);
	}

	/**
	 * Listens to one kind of message.
	 * @param {string} name - What.
	 * @param {function(object): void} hear - Called with the whole message.
	 */
	function on(name, hear) {
		if (!NAME.test(name) || heard.has(name)) throw new Error(`app page: ${name} heard twice`);
		heard.set(name, hear);
	}

	/**
	 * Takes a message of the application.
	 * @param {string} text - The JSON text.
	 * @throws {Error} On another version, or on a name the page does not hear.
	 */
	function receive(text) {
		const message = JSON.parse(text);
		if (message.v !== VERSION) throw new Error(`app page: version ${message.v}`);
		const hear = heard.get(message.do);
		if (!hear) throw new Error(`app page: nobody hears ${message.do}`);
		hear(message);
	}

	/** The application listens from now on. */
	function join(post) {
		deliver = post;
		for (const text of waiting) post(text);
		waiting = [];
	}

	const webkit = window.webkit && window.webkit.messageHandlers;
	if (webkit && webkit[HANDLER]) join((text) => webkit[HANDLER].postMessage(text));
	else
		window.addEventListener('message', function first(event) {
			const [port] = event.ports;
			// The one message with a port is the application's: no other window can reach this page.
			if (!port) return;
			window.removeEventListener('message', first);
			port.onmessage = ({ data }) => receive(data);
			join((text) => port.postMessage(text));
		});

	// What a page posts to its window on a computer (host_bridge.js, which tries this name first) goes to the
	// application, and what the application posts comes back the way WebView2 gives it.
	const posted = [];
	const chrome = (window.chrome = window.chrome || {});
	chrome.webview = {
		postMessage: (payload) => send('post', { payload }),
		addEventListener: (_, hear) => posted.push(hear)
	};
	on('post', ({ payload }) => {
		for (const hear of posted) hear({ data: payload });
	});

	return Object.freeze({
		VERSION,
		send,
		on,
		receive,
		/** The page can be opened: the application answers « open », with what the page asked for before in `kept`. */
		ready: () => send('ready'),
		/** What to give back if the system closes the application meanwhile. */
		keep: (state) => send('keep', { state }),
		close: () => send('close')
	});
})();
