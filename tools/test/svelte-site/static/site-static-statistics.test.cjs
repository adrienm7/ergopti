// tools/test/svelte-site/static/site-static-statistics.test.cjs

/**
 * ==============================================================================
 * MODULE: Site Visit Counter Test
 * DESCRIPTION:
 * Behaviour of the page script statistics.js: who is counted, when, and what is sent.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { Element, plain, run, settle, check } = require('../support/site-static-page.cjs');

/** A page with the counter run on it. */
function page({
	navigator = {},
	origin = 'https://s.test',
	readyState = 'complete',
	idle = true,
	navigation = true,
	referrer = 'https://from.test/'
} = {}) {
	const script = new Element('script', {
		dataset: { endpoint: 'https://count.test/count', origin: 'https://s.test' }
	});
	const document = new Element('document', { readyState, referrer, title: 'Home' }).on(
		'script[data-endpoint]',
		script
	);
	const location = { origin, pathname: '/' };
	const sent = [];
	const scheduled = [];
	const changes = new Element('navigation');
	const globals = {
		document,
		navigator,
		location,
		screen: { width: 1280 },
		fetch: async (url, options) => {
			sent.push([url, plain(options)]);
			throw new Error('blocked');
		},
		setTimeout: (task, delay) => scheduled.push({ how: 'timeout', delay, task })
	};
	if (idle) globals.requestIdleCallback = (task) => scheduled.push({ how: 'idle', task });
	if (navigation) globals.navigation = changes;
	const made = run('statistics.js', globals);
	const next = () => scheduled.shift();
	return { document, location, sent, scheduled, changes, next, window: made.window };
}

const query = (url) => Object.fromEntries(new URL(url).searchParams);

check(async () => {
	const made = page();
	assert.equal(made.sent.length, 0, 'nothing is sent before the browser is idle');
	assert.equal(made.scheduled.length, 1);
	assert.equal(made.scheduled[0].how, 'idle');
	made.next().task();
	await settle();
	assert.equal(made.sent.length, 1);
	const [url, options] = made.sent[0];
	assert.equal(url, 'https://count.test/count?p=%2F&t=Home&s=1280&r=https%3A%2F%2Ffrom.test%2F');
	assert.deepEqual(options, {
		credentials: 'omit',
		keepalive: true,
		mode: 'no-cors',
		referrerPolicy: 'no-referrer'
	});

	// The same address counts once in a row; a new one counts, without the referrer.
	await made.changes.emit('navigatesuccess');
	made.next().task();
	assert.equal(made.sent.length, 1);
	made.location.pathname = '/next';
	await made.changes.emit('navigatesuccess');
	made.next().task();
	assert.equal(made.sent.length, 2);
	assert.deepEqual(query(made.sent[1][0]), { p: '/next', t: 'Home', s: '1280' });

	const direct = page({ referrer: '' });
	direct.next().task();
	assert.deepEqual(query(direct.sent[0][0]), { p: '/', t: 'Home', s: '1280' });

	// A page still loading is counted once loaded.
	const loading = page({ readyState: 'loading', navigation: false });
	assert.equal(loading.scheduled.length, 0);
	assert.equal(loading.window.listeners[0].options.once, true);
	await loading.window.emit('load');
	assert.equal(loading.scheduled.length, 1);
	await loading.window.emit('load');
	assert.equal(loading.scheduled.length, 1);

	const older = page({ idle: false });
	assert.equal(older.scheduled[0].how, 'timeout');
	assert.equal(older.scheduled[0].delay, 1000);
	older.next().task();
	assert.equal(older.sent.length, 1);

	for (const options of [
		{ navigator: { globalPrivacyControl: true } },
		{ navigator: { doNotTrack: '1' } },
		{ navigator: { webdriver: true } },
		{ origin: 'https://copy.test' }
	]) {
		const refused = page(options);
		assert.equal(refused.scheduled.length, 0, JSON.stringify(options));
		assert.equal(refused.changes.listeners.length, 0);
	}
	assert.equal(page({ navigator: { doNotTrack: '0' } }).scheduled.length, 1);
	await settle();
});
