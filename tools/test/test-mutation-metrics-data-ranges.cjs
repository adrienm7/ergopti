// tools/test/test-mutation-metrics-data-ranges.cjs

/**
 * ==============================================================================
 * MODULE: Typing Metrics Range Reads
 * DESCRIPTION:
 * Drives the real page's period reads: what is asked of each host, which answer
 * is accepted, what a failure or silence leaves on screen, and the purge.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { TODAY, typingPage, item, runner } = require('./support/metrics-data-page.cjs');

const { test, report } = runner();

const WATCHDOG = 120000;
const plain = (value) => JSON.parse(JSON.stringify(value));
const t = (page, key) => page.context._t(['ui_typing', key].join('.'));
const history = (letter, count) => ({ historical: { c: { [letter]: item(count) } }, today: {} });

/** A page whose first figures are on screen, with its host messages kept. */
function ready(host = 'macos') {
	const page = typingPage(host);
	page.posted = [];
	if (host === 'windows') page.context.chrome.webview.postMessage = (raw) => page.posted.push(raw);
	if (host === 'linux')
		page.context.webkit.messageHandlers.metrics_typing_bridge.postMessage = (body) =>
			page.posted.push(JSON.stringify(body));
	if (host === 'linux') page.context.__ergopti_host_capabilities = { document_bridge: true };
	page.publish({ '2026-09-02': { a: { chars: 1 }, b: { chars: 1 } } }, history('z', 3));
	page.advance();
	page.posted.length = 0;
	page.context._lua_request = null;
	return page;
}

const table = (page) => page.html('metrics_table_body');
const status = (page) => page.element('range_status').textContent;

test('a read names the period, the applications and a new request number', () => {
	const page = ready();
	page.period('2026-09-01', '2026-09-03');
	page.context.request_range_data();
	assert.deepEqual(page.polled(), {
		request_id: 2,
		start_date: '2026-09-01',
		end_date: '2026-09-03',
		apps: ['a', 'b'],
		historical_serial: null
	});
	assert.equal(page.state.loading_data, true);
	assert.ok(table(page).includes(t(page, 'range_loading')));
	assert.equal(status(page), t(page, 'range_loading'));
});

test('the applications asked follow the filter', () => {
	const page = ready();
	const asked = () => {
		page.context.request_range_data();
		return page.polled().apps.slice().sort();
	};
	page.apps('b');
	assert.deepEqual(asked(), ['b']);
	page.apps();
	assert.deepEqual(asked(), []);
	page.state.app_selection_mode = 'uninitialized';
	page.state.selected_apps = new Set();
	page.period('2026-09-01', TODAY);
	assert.deepEqual(asked(), ['a', 'b']);
});

test('Windows and Linux receive the request on their own bridge', () => {
	for (const host of ['windows', 'linux']) {
		const page = ready(host);
		page.context.request_range_data();
		assert.equal(page.posted.length, 0, 'the loader draws before the request leaves');
		page.advance();
		assert.equal(page.posted.length, 1, host);
		const message = JSON.parse(page.posted[0]);
		assert.equal(message.action, 'range', host);
		assert.equal(message.request_id, 2, host);
		assert.deepEqual(message.apps, ['a', 'b'], host);
		assert.equal(page.context._lua_request, null, host);
	}
});

test('a host that cannot be reached fails the read and puts the table back', () => {
	for (const host of ['windows', 'linux']) {
		const page = ready(host);
		const refuse = () => {
			throw new Error('closed');
		};
		if (host === 'windows') page.context.chrome.webview.postMessage = refuse;
		else page.context.webkit.messageHandlers.metrics_typing_bridge.postMessage = refuse;
		page.element('metrics_table_body').innerHTML = 'last rows';
		page.context.request_range_data();
		page.advance();
		assert.equal(table(page), 'last rows', host);
		assert.equal(status(page), t(page, 'range_failed'), host);
		assert.equal(page.state.loading_data, false, host);
	}
});

test('silence for two minutes ends the read and says so', () => {
	const page = ready();
	page.element('metrics_table_body').innerHTML = 'last rows';
	page.context.request_range_data();
	page.advance(WATCHDOG - 1);
	assert.equal(page.state.loading_data, true);
	page.advance(WATCHDOG);
	assert.equal(page.state.loading_data, false);
	assert.equal(table(page), 'last rows');
	assert.equal(status(page), t(page, 'range_timeout'));
	assert.equal(page.reply(history('q', 1)), false, 'the late answer is refused');
});

test('asking again for the same period sends nothing new', () => {
	const page = ready();
	page.context.request_range_data();
	page.context.request_range_data();
	assert.equal(page.state.range_request_sequence, 2);
	page.period('2026-09-02', '2026-09-02');
	page.context.request_range_data();
	assert.equal(page.state.range_request_sequence, 3);
	assert.equal(page.polled().request_id, 3);
});

test('an older answer never replaces a newer one', () => {
	const page = ready();
	page.element('metrics_table_body').innerHTML = 'first rows';
	page.context.request_range_data();
	page.period('2026-09-02', '2026-09-02');
	page.context.request_range_data();
	assert.equal(page.context.receive_range_data(history('old', 9), 2), false);
	assert.equal(page.state.data.c.z.count, 3);
	assert.equal(page.state.data.c.old, undefined);
	assert.equal(page.context.receive_range_data(history('n', 5), 3), true);
	assert.equal(page.state.data.c.n.count, 5);
	assert.equal(page.context.receive_range_data(history('twice', 5), 3), false);
});

test('a superseded read hands the previous table to its replacement', () => {
	const page = ready();
	page.element('metrics_table_body').innerHTML = 'first rows';
	page.context.request_range_data();
	page.period('2026-09-02', '2026-09-02');
	page.context.request_range_data();
	page.context.complete_range_request(page.state.active_range_request_id, 'failed');
	assert.equal(table(page), 'first rows');
});

test('a silent refresh keeps the rows on screen', () => {
	const page = ready();
	page.element('metrics_table_body').innerHTML = 'rows';
	page.context.request_range_data(false);
	assert.equal(table(page), 'rows');
	page.element('metrics_table_body').innerHTML = 'newer rows';
	page.context.complete_range_request(page.state.active_range_request_id, 'failed');
	assert.equal(table(page), 'newer rows');
	assert.equal(status(page), '');
});

test('only the request in flight can be completed', () => {
	const page = ready();
	page.context.request_range_data();
	for (const id of [0, -1, 1, 3, 1.5, '2', undefined, null]) {
		assert.equal(page.context.complete_range_request(id, 'ok'), false, String(id));
	}
	assert.equal(page.state.loading_data, true);
	assert.equal(page.context.complete_range_request(2, 'ok'), true);
	assert.equal(page.context.complete_range_request(0, 'ok'), false, 'nothing is in flight');
});

test('untagged data waits while a read or a purge is running', () => {
	const page = ready();
	assert.equal(page.context.can_receive_range_data(), true);
	page.context.request_range_data();
	assert.equal(page.context.can_receive_range_data(), false);
	assert.equal(page.context.receive_range_data(history('u', 1)), false);
	assert.equal(page.context.can_receive_range_data(2), true);
	assert.equal(page.context.can_receive_range_data(1), false);
	page.state.active_cache_reset_id = 1;
	assert.equal(page.context.can_receive_range_data(2), false);
});

test('an empty answer is a failed read', () => {
	const page = ready();
	page.element('metrics_table_body').innerHTML = 'last rows';
	page.context.request_range_data();
	assert.equal(page.reply(null), false);
	assert.equal(table(page), 'last rows');
	assert.equal(status(page), t(page, 'range_failed'));
	assert.equal(page.context.receive_range_data(null), false);
});

test('a history the host names is kept and reused only when the page holds it', () => {
	const page = ready();
	const answer = (payload) => {
		page.period('2026-09-01', `2026-09-0${(page.state.range_request_sequence % 8) + 1}`);
		page.context.request_range_data();
		return page.reply(payload);
	};
	assert.equal(answer({ ...history('h', 4), historical_serial: 7 }), true);
	page.context.request_range_data(false);
	page.context.complete_range_request(page.state.active_range_request_id, 'ok');
	assert.equal(page.state.historical_serial, 7);
	const reused = { historical_reused: true, historical_serial: 7, today: {} };
	assert.equal(answer(reused), true);
	assert.equal(page.state.data.c.h.count, 4);
	page.context._lua_request = null;
	page.period('2026-09-02', '2026-09-02');
	page.context.request_range_data();
	assert.equal(page.polled().historical_serial, 7);
	const logged = page.page.diagnostics.length;
	assert.equal(page.reply({ ...reused, historical_serial: 8 }), false);
	assert.equal(page.state.historical_serial, null, 'the next read asks for the whole history');
	assert.equal(page.page.diagnostics.length, logged + 1);
	assert.equal(status(page), t(page, 'range_failed'));
	assert.equal(page.state.data.c.h.count, 4);
});

test('a reuse without a serial or without a held history is refused', () => {
	for (const [name, held, serial] of [
		['no serial', { c: {} }, undefined],
		['no history held', null, 7]
	]) {
		const page = ready();
		page.state.historical_cache = held;
		page.state.historical_serial = serial === undefined ? null : serial;
		const payload = { historical_reused: true, historical_serial: serial, today: {} };
		assert.equal(page.context.receive_range_data(payload), false, name);
	}
});

test('an incomplete read says so to the banner', () => {
	const page = ready();
	const marked = [];
	page.context.metrics_freshness = {
		mark_incomplete: (part, value) => marked.push([part, value])
	};
	page.context.receive_range_data({ ...history('a', 1), incomplete: true });
	assert.equal(page.state.historical_cache_incomplete, true);
	page.context.receive_range_data(history('a', 1));
	assert.equal(page.state.historical_cache_incomplete, false);
	assert.deepEqual(marked, [
		['range', true],
		['range', false]
	]);
});

test('broken today metadata is refused and changes nothing', () => {
	const bad = [
		[{ today_partial_types: 'pg' }, /table metadata/],
		[{ today_partial_types: [7], today_date: TODAY }, /table metadata/],
		[{ today_partial_types: ['nope'], today_date: TODAY }, /table metadata/],
		[{ today_partial_types: ['toString'], today_date: TODAY }, /table metadata/],
		[{ today_date: 20260907 }, /snapshot date/],
		[{ today_date: `x${TODAY}` }, /snapshot date/],
		[{ today_date: `${TODAY}x` }, /snapshot date/],
		[{ today_partial_types: ['pg'] }, /date/]
	];
	const page = ready();
	for (const [fields, message] of bad) {
		assert.throws(
			() => page.context.receive_range_data({ ...history('bad', 1), ...fields }),
			(error) => error.name === 'TypeError' && message.test(error.message),
			JSON.stringify(fields)
		);
	}
	assert.equal(page.state.data.c.bad, undefined);
});

test('today replaces itself, keeping only the omitted tables of the same day', () => {
	const page = ready();
	const send = (today, day, partial) =>
		page.context.receive_range_data({
			historical: {},
			today,
			today_date: day,
			...(partial ? { today_partial_types: partial } : {})
		});
	const live = () => plain(page.state.today_live_data);
	send({ a: { pg: { x: item(1) }, c: { y: item(1) } } }, TODAY);
	send({ a: { c: { w: item(2) } } }, TODAY, ['pg', 'pg']);
	assert.deepEqual(Object.keys(live().a).sort(), ['c', 'pg']);
	assert.deepEqual(Object.keys(live().a.c), ['w']);
	assert.deepEqual(Array.from(page.state.today_partial_types), ['pg']);
	send({}, TODAY, ['pg']);
	assert.deepEqual(Object.keys(live().a), ['pg'], 'an application absent today keeps them too');
	send({}, '2026-09-08', ['pg']);
	assert.deepEqual(live(), {});
});

test('a live update is drawn once after a short pause', () => {
	const page = ready();
	let drawn = 0;
	page.context.render_current_tab = () => drawn++;
	page.context.receive_live_update({ a: { c: { l: item(1) } } });
	page.context.receive_live_update({ a: { c: { l: item(6) } } });
	assert.equal(drawn, 0);
	page.advance(10);
	assert.equal(drawn, 1);
	assert.equal(page.state.data.c.l.count, 6);
	assert.equal(page.state.data.c.z.count, 3, 'the history stays');
	assert.equal(page.state.today_live_date, TODAY);
	assert.deepEqual(Array.from(page.state.today_partial_types), []);
});

const purge = (id) => JSON.stringify({ action: 'clear_cache', reset_id: id });

test('a purge is asked of each host and holds the next read until it succeeds', () => {
	for (const host of ['macos', 'windows', 'linux']) {
		const page = ready(host);
		page.context._prefetch_data = history('p', 1);
		page.context.request_cache_reset();
		assert.equal(page.context._prefetch_data, null);
		const sent = () => (host === 'macos' ? [page.context._lua_request] : page.posted);
		assert.deepEqual(sent(), [purge(1)], host);
		page.context._lua_request = host === 'macos' ? purge(1) : null;
		page.posted.length = 0;
		page.context.request_range_data();
		page.advance();
		assert.equal(page.posted.length, 0, 'the read waits for the purge');
		assert.equal(page.context.complete_cache_reset(1, true), true);
		page.advance();
		const read = host === 'macos' ? page.context._lua_request : page.posted[0];
		assert.equal(JSON.parse(read).request_id, 2, host);
	}
});

test('a refused purge fails the waiting read and says the figures were not rebuilt', () => {
	const page = ready();
	page.element('metrics_table_body').innerHTML = 'last rows';
	page.context.request_cache_reset();
	page.context.request_range_data();
	page.advance();
	assert.equal(page.context.complete_cache_reset(1, false), true);
	assert.equal(page.context._lua_request, null);
	assert.equal(table(page), 'last rows');
	assert.equal(page.state.loading_data, false);
	assert.equal(status(page), t(page, 'reset_failed'));
});

test('only the purge in flight, with a plain outcome, is accepted', () => {
	const page = ready();
	page.context.request_cache_reset();
	for (const [id, outcome] of [
		[0, true],
		[2, true],
		['1', true],
		[1.5, true],
		[1, 'yes'],
		[1, undefined]
	]) {
		assert.equal(page.context.complete_cache_reset(id, outcome), false, `${id} ${outcome}`);
	}
	page.context._lua_request = 'another request';
	assert.equal(page.context.complete_cache_reset(1, true), true);
	assert.equal(page.context._lua_request, 'another request');
	assert.equal(page.context.complete_cache_reset(0, true), false);
});

test('a purge left unanswered fails after two minutes, the newest one only', () => {
	const page = ready();
	page.context.request_cache_reset();
	page.context.request_cache_reset();
	assert.equal(page.state.active_cache_reset_id, 2);
	const watchdogs = [...page.timers.values()].filter((timer) => timer.delay === WATCHDOG);
	assert.equal(watchdogs.length, 1);
	page.advance(WATCHDOG);
	assert.equal(page.state.active_cache_reset_id, 0);
	assert.equal(status(page), t(page, 'reset_failed'));
});

test('a purge no host can receive fails, and so does the read asked with it', () => {
	for (const host of ['windows', 'linux']) {
		const page = ready(host);
		const refuse = () => {
			throw new Error('closed');
		};
		if (host === 'windows') page.context.chrome.webview.postMessage = refuse;
		else page.context.webkit.messageHandlers.metrics_typing_bridge.postMessage = refuse;
		page.context.request_cache_reset();
		page.context.request_range_data();
		page.advance();
		assert.equal(page.state.active_cache_reset_id, 0, host);
		assert.equal(page.state.loading_data, false, host);
		assert.equal(status(page), t(page, 'reset_failed'), host);
		assert.equal(page.page.diagnostics.filter((entry) => entry.level === 'error').length, 1, host);
	}
});

test('a tab whose rows today omitted asks for them without hiding the rows', () => {
	const page = ready();
	const refresh = page.context.request_partial_today_refresh;
	page.state.today_partial_types = ['pg'];
	page.state.current_tab = 'c';
	assert.equal(refresh(), false);
	page.state.current_tab = 'pg';
	page.period(TODAY, TODAY);
	page.element('metrics_table_body').innerHTML = 'rows';
	assert.equal(refresh(), true);
	assert.equal(table(page), 'rows');
	assert.equal(page.polled().start_date, TODAY);
	page.period('2026-09-08', '');
	assert.equal(refresh(), false, 'a period after today');
	page.period('', '2026-09-06');
	assert.equal(refresh(), false, 'a period before today');
	page.period('', '');
	page.apps();
	assert.equal(refresh(), false, 'no application chosen');
});

test('the loader spans the table with a spinner hidden from screen readers', () => {
	const page = ready();
	page.context.request_range_data();
	const spinner = '<div class="loader-spinner" aria-hidden="true"></div> ';
	assert.match(table(page), /^<tr><td colspan="8" [^>]*>.*<\/td><\/tr>$/);
	assert.ok(table(page).includes(`>${spinner}${t(page, 'range_loading')}<`));
});

test('a replaced or purged read leaves its loading status to what follows', () => {
	for (const replace of [
		(page) => {
			page.period('2026-09-02', '2026-09-02');
			page.context.request_range_data(false);
		},
		(page) => page.context.request_cache_reset()
	]) {
		const page = ready();
		page.element('metrics_table_body').innerHTML = 'last rows';
		page.context.request_range_data();
		replace(page);
		assert.equal(table(page), 'last rows');
		assert.equal(status(page), t(page, 'range_loading'));
	}
});

test('a read ended without a named outcome counts as failed', () => {
	const page = ready();
	page.context.request_range_data();
	page.context.complete_range_request(page.state.active_range_request_id);
	assert.equal(status(page), t(page, 'range_failed'));
});

test('a successful read never puts the previous table back', () => {
	for (const finish of [
		(page) => page.context.complete_range_request(page.state.active_range_request_id, 'ok'),
		(page) => page.reply(history('n', 2))
	]) {
		const page = ready();
		page.element('metrics_table_body').innerHTML = 'last rows';
		page.context.request_range_data();
		finish(page);
		assert.notEqual(table(page), 'last rows');
		assert.equal(status(page), '');
	}
});

test('an answered purge leaves no two-minute deadline behind', () => {
	const page = ready();
	page.context.request_cache_reset();
	assert.equal(page.context.complete_cache_reset(1, true), true);
	assert.equal([...page.timers.values()].filter((timer) => timer.delay === WATCHDOG).length, 0);
});

test('an answer holding no dictionary keeps the last figures', () => {
	const page = ready();
	assert.equal(page.context.receive_range_data({}), true);
	assert.equal(page.state.data.c.z.count, 3);
});

test('a kept table never adds an application that had none of it', () => {
	const page = ready();
	const send = (today, extra) =>
		page.context.receive_range_data({ historical: {}, today, today_date: TODAY, ...extra });
	send({ a: { c: { y: item(1) } } }, {});
	send({}, { today_partial_types: ['pg'] });
	assert.deepEqual(Object.keys(page.state.today_live_data), []);
});

report('typing metrics range reads');
