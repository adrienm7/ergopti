// tools/test/fixtures/phone_page/page_own.js

/** A small page that tries what the frame of the phone applications offers. */

/*! A notice to keep. */
(function () {
	'use strict';

	const show = (text) => {
		document.getElementById('said').textContent = text;
	};
	window.APP_PAGE.on('open', ({ name, kept }) => show(`${name}/${kept ? kept.name : 'none'}`));
	window.APP_PAGE.on('back', () => window.APP_PAGE.close());
	window.chrome.webview.addEventListener('message', ({ data }) => show(data.answer));
	document.addEventListener('DOMContentLoaded', () => {
		window.APP_PAGE.keep({ name: 'draft' });
		window.makeHostBridge('any')({ ask: window._t ? 'never' : 'state' });
		window.APP_PAGE.ready();
	});
	window.tryNetwork = () =>
		window.fetch('https://example.org/').then(
			() => 'reached',
			() => 'refused'
		);
	window.tryInline = () => {
		const script = document.createElement('script');
		script.textContent = 'window.inlined = true';
		document.head.append(script);
		return window.inlined === true;
	};
})();
