// tools/test/test-mutation-metrics-tools-hotstring-usage.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Usage Request Test
 * DESCRIPTION:
 * When the page asks the host which hotstrings the selection holds: once, only
 * with the card on screen and the host free, again when the selection or its
 * uses change, and what an answer, a failure or a silent host leaves behind.
 * The answer names what the user types, so nothing of it may leave the module.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { shared } = require('../lib/paths.cjs');

const WATCHDOG_MS = 30000;

/**
 * The real module over a host and a card.
 * @param {object} [options] - { transport, observer }: how the page reaches its
 *   host, and whether the browser can tell when the card is on screen.
 */
function load({ transport = 'slot', observer = true, post } = {}) {
	const posted = [];
	const errors = [];
	const renders = [];
	const timers = new Map();
	const observers = [];
	const elements = {
		date_start: { value: '2026-03-01' },
		date_end: { value: '2026-03-07' },
		hs_habit_card: { id: 'hs_habit_card' }
	};
	const port = {
		postMessage:
			post ??
			function (message) {
				posted.push(message);
			}
	};
	let next = 0;
	const context = vm.createContext({
		document: { getElementById: (id) => elements[id] },
		console: { error: (...args) => errors.push(args.map(String).join(' ')) },
		app_state: {
			loading_data: false,
			active_cache_reset_id: 0,
			range_request_sequence: 1,
			cache_reset_sequence: 1
		},
		apps: ['Editor'],
		get_app_selection_request_apps: () => context.apps,
		RANGE_REQUEST_WATCHDOG_MS: WATCHDOG_MS,
		hostHasCapability: (name) => transport === 'linux' && name === 'document_bridge',
		render_hotstring_rankings: () => renders.push(context.run('_hotstring_usage.state')),
		setTimeout(callback, delay) {
			timers.set(++next, { callback, delay });
			return next;
		},
		clearTimeout: (id) => timers.delete(id)
	});
	context.window = context;
	if (transport === 'webview') context.chrome = { webview: port };
	if (transport === 'linux' || transport === 'mac_handler')
		context.webkit = { messageHandlers: { metrics_typing_bridge: port } };
	if (transport === 'bare') context.chrome = {};
	if (observer)
		context.IntersectionObserver = class {
			constructor(callback) {
				observers.push(this);
				this.callback = callback;
				this.observed = [];
			}
			observe(node) {
				this.observed.push(node);
			}
		};
	context.run = (code) => vm.runInContext(code, context);
	vm.runInContext(
		fs.readFileSync(shared('ui', 'metrics_typing', 'hotstring_usage.js'), 'utf8'),
		context
	);
	return handle(context, { elements, posted, errors, renders, observers, timers });
}

/** What a test reads and does on a loaded page. */
function handle(context, parts) {
	const { posted, observers, timers } = parts;
	const plain = (value) =>
		JSON.parse(typeof value === 'string' ? value : JSON.stringify(value ?? null));
	const delays = () => [...timers.values()].map((timer) => timer.delay).sort((a, b) => a - b);
	return {
		context,
		...parts,
		delays,
		plain,
		state: () => context.run('_hotstring_usage.state'),
		answer: () => plain(context.run('_hotstring_usage.answer')),
		update: (uses) => context.run(`update_hotstring_usage(${uses})`),
		retry: () => context.run('retry_hotstring_usage()'),
		receive: (usage, id) => context.receive_hotstring_usage(usage, id),
		/** The card entering or leaving the screen. */
		seen: (...visible) =>
			observers[0].callback(visible.map((isIntersecting) => ({ isIntersecting }))),
		/** The requests sent since the last look. */
		taken() {
			if (context._lua_request) posted.push(context._lua_request);
			context._lua_request = null;
			return posted.splice(0).map(plain);
		},
		/** Lets the timers of one delay fire. */
		elapse(delay) {
			for (const [id, timer] of [...timers])
				if (timer.delay === delay && timers.delete(id)) timer.callback();
		}
	};
}

/** A page whose card is on screen. */
function shown(options) {
	const page = load(options);
	page.update(0);
	page.seen(true);
	return page;
}

const request = (id, more = {}) => ({
	action: 'hotstring_usage',
	request_id: id,
	start_date: '2026-03-01',
	end_date: '2026-03-07',
	apps: ['Editor'],
	...more
});
const WHOLE = { rows: [{ trigger: 'ct', uses: 2 }], unreadable: 0 };

// ====================================
// ======= 1/ Only on screen ==========
// ====================================

{
	const page = load();
	page.update(5);
	assert.deepEqual(page.taken(), [], 'nothing is counted off screen');
	assert.equal(page.observers.length, 1);
	assert.deepEqual(page.observers[0].observed, [page.elements.hs_habit_card]);
	page.seen(false);
	assert.deepEqual(page.taken(), []);
	page.seen(false, true);
	assert.deepEqual(page.taken(), [request(1)]);
	assert.deepEqual(page.renders, ['loading'], 'the wait is drawn');
	assert.deepEqual(page.delays(), [WATCHDOG_MS]);
	page.seen(true);
	page.update(5);
	assert.deepEqual(page.taken(), [], 'asked once for the same figures');
	assert.equal(page.observers.length, 1, 'the card is watched once');
	page.seen(false);
	page.update(6);
	assert.deepEqual(page.taken(), [], 'off screen again, the new figures wait');
}
{
	const page = shown();
	assert.deepEqual(page.taken(), [], 'a selection without a use names no trigger');
	page.update(1);
	assert.deepEqual(page.taken(), [request(1)], 'one use is worth asking');
}
{
	const page = load({ observer: false });
	page.update(2);
	assert.deepEqual(page.taken(), [request(1)], 'a browser that cannot tell is asked at once');
}

// ====================================
// ======= 2/ The host ================
// ====================================

for (const transport of ['webview', 'linux', 'slot', 'bare', 'mac_handler']) {
	const page = shown({ transport });
	page.update(3);
	if (transport === 'webview' || transport === 'linux') {
		assert.equal(page.posted.length, 1, `${transport}: posted to the host`);
		assert.equal(typeof page.posted[0], transport === 'webview' ? 'string' : 'object');
		assert.equal(page.context._lua_request, undefined);
	} else {
		assert.equal(page.posted.length, 0, `${transport}: left for the host to collect`);
		assert.equal(typeof page.context._lua_request, 'string');
	}
	assert.deepEqual(page.taken(), [request(1)], transport);
}

// The host is busy: wait for it and never overwrite its pending request.
for (const [busy, free] of [
	['app_state.loading_data = true', 'app_state.loading_data = false'],
	['app_state.active_cache_reset_id = 4', 'app_state.active_cache_reset_id = 0'],
	["window._lua_request = 'other'", 'window._lua_request = null']
]) {
	const page = shown();
	page.context.run(busy);
	page.update(3);
	assert.equal(page.state(), 'loading', busy);
	assert.deepEqual(page.renders, ['loading']);
	assert.deepEqual(page.delays(), [300], `${busy}: looks again shortly`);
	page.elapse(300);
	page.update(3);
	assert.deepEqual(page.delays(), [300], 'one wait at a time');
	assert.deepEqual(page.renders, ['loading'], 'the wait is drawn once');
	if (busy.includes('_lua_request')) assert.equal(page.context._lua_request, 'other');
	page.context.run(free);
	page.elapse(300);
	assert.deepEqual(page.taken(), [request(1)], `${free}: then asks`);
	assert.deepEqual(page.delays(), [WATCHDOG_MS]);
}

// ====================================
// ======= 3/ Answers =================
// ====================================

{
	// A webview host takes each request at once: the macOS slot would stay full.
	const page = shown({ transport: 'webview' });
	assert.equal(page.receive(WHOLE, 0), false, 'no request is waiting');
	page.update(3);
	assert.equal(page.receive(WHOLE, 0), false);
	assert.equal(page.receive(WHOLE, 2), false, 'a stranger’s answer');
	assert.equal(page.answer(), null);
	assert.equal(page.receive(WHOLE, 1), true);
	assert.equal(page.state(), 'ready');
	assert.deepEqual(page.answer(), WHOLE);
	assert.deepEqual(page.delays(), [], 'its watchdog is stopped');
	assert.equal(page.renders.at(-1), 'ready');
	assert.equal(page.receive(WHOLE, 1), false, 'answered once');

	// New uses in the same selection: the old ranking stays while it is counted.
	page.update(4);
	assert.deepEqual(page.answer(), WHOLE);
	assert.equal(page.state(), 'ready');
	assert.deepEqual(page.taken().at(-1), request(2));
	assert.equal(page.receive(null, 2), true);
	assert.equal(page.state(), 'ready', 'a failed recount keeps the ranking shown');
	assert.deepEqual(page.answer(), WHOLE);

	// The Lua encoders write an empty list as an object, and may leave it out.
	page.update(5);
	page.receive({ rows: {}, unreadable: 1 }, 3);
	assert.deepEqual(page.answer(), { rows: [], unreadable: 1 });
	page.update(6);
	page.receive({ rows: { 1: { trigger: 'a' } } }, 4);
	assert.deepEqual(page.answer(), { rows: [{ trigger: 'a' }] });
	page.update(7);
	page.receive({ locked: true }, 5);
	assert.deepEqual(page.answer(), { locked: true, rows: [] });
}

// Another selection forgets the triggers at once.
for (const change of [
	(page) => (page.elements.date_start.value = '2026-02-01'),
	(page) => (page.elements.date_end.value = '2026-03-08'),
	(page) => (page.context.apps = ['Browser'])
]) {
	const page = shown();
	page.update(3);
	page.receive(WHOLE, 1);
	change(page);
	page.context.app_state.loading_data = true;
	page.update(3);
	assert.equal(page.answer(), null, 'no trigger of another selection stays');
	assert.equal(page.state(), 'loading');
}
{
	const page = shown();
	page.update(3);
	page.receive(WHOLE, 1);
	page.elements.date_start.value = '2026-02-01';
	page.update(0);
	assert.equal(page.answer(), null);
	assert.equal(page.state(), 'idle', 'nothing to ask for an empty selection');
	page.taken();
	page.retry();
	assert.equal(page.taken().length, 1);
}

// An answer to a page loaded before this one is not this page's.
{
	const page = load();
	assert.equal(page.receive(WHOLE, 1), false, 'nothing was asked yet');
	assert.equal(page.answer(), null);
}

// ====================================
// ======= 4/ Failures ================
// ====================================

{
	const page = shown();
	page.update(3);
	page.elapse(WATCHDOG_MS);
	assert.equal(page.state(), 'failed', 'a silent host is a failure');
	assert.equal(page.renders.at(-1), 'failed');
	assert.equal(page.receive(WHOLE, 1), false, 'its late answer is ignored');
	page.taken();
	page.update(3);
	assert.deepEqual(page.taken(), [], 'a failure is not asked again on its own');
	page.retry();
	assert.deepEqual(page.taken(), [request(2)], 'its button asks again');
	assert.equal(page.state(), 'loading');
}

// Uses that fall back to none drop the request being waited for.
{
	const page = shown();
	page.update(3);
	page.update(0);
	assert.deepEqual(page.delays(), []);
	assert.equal(page.receive(WHOLE, 1), false);
}

// A range or a Reset sent afterwards may have taken its slot: asked again.
for (const rival of [
	'app_state.range_request_sequence++',
	'app_state.cache_reset_sequence++',
	'app_state.range_request_sequence = 11; app_state.cache_reset_sequence = 0'
]) {
	const page = shown();
	page.context.run('app_state.range_request_sequence = 1; app_state.cache_reset_sequence = 10');
	page.update(3);
	page.taken();
	page.context.run(rival);
	page.update(3);
	assert.deepEqual(page.taken(), [request(2)], rival);
	assert.equal(page.receive(WHOLE, 1), false, 'the overtaken answer is ignored');
}
{
	const page = shown();
	page.update(3);
	page.receive(WHOLE, 1);
	page.taken();
	page.context.app_state.range_request_sequence++;
	page.update(3);
	assert.deepEqual(page.taken(), [], 'an answered request cannot be overtaken');
}

// A host that cannot be reached fails at once, and the failure is logged.
{
	const page = load({
		transport: 'webview',
		post: () => {
			throw new Error('bridge gone');
		}
	});
	page.update(3);
	page.seen(true);
	assert.equal(page.state(), 'failed');
	assert.deepEqual(page.delays(), []);
	assert.equal(page.errors.length, 1);
	assert.match(page.errors[0], /host is unreachable.*bridge gone/);
}

console.log('[OK] hotstring usage request: when it is asked and what answers leave.');
