// tools/test/test-mutation-metrics-controls-maintenance.cjs

/**
 * ==============================================================================
 * MODULE: Dashboard Export and Purge Controls
 * DESCRIPTION:
 * Drives the Export and Purge controls of the real typing dashboard page on the
 * three hosts. A Purge erases the user's metrics for good, so every refusal is
 * proved: nothing is sent before the confirmation, one request is sent once,
 * only the answer of that request is applied, and the buttons come back.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const vm = require('node:vm');
const { loadMetricsTypingPage } = require('./support/metrics-apps-page.cjs');

/**
 * The typing page of one host, with the maintenance bar as its HTML declares it
 * and every host message and timer under the test's eye.
 * @param {string} host - "macos", "linux" or "windows".
 */
function open(host = 'windows') {
	const page = loadMetricsTypingPage(host);
	const { context, elements } = page;
	const run = (code) => vm.runInContext(code, context);
	// The page announces itself as it loads: only what a control sends counts.
	page.posts.length = 0;
	context.window._lua_request = null;
	const timers = [];
	const cleared = [];
	context.setTimeout = (callback, delay) => timers.push({ callback, delay });
	context.clearTimeout = (id) => cleared.push(id);
	for (const id of ['metrics_maintenance_bar', 'btn_maintenance_confirm', 'btn_maintenance_cancel'])
		elements.get(id).hidden = true;
	for (const id of ['btn_metrics_export', 'btn_metrics_purge']) elements.get(id).disabled = false;
	/** Every request the host received, whatever its transport. */
	const sent = () => {
		const mailbox = context.window._lua_request;
		if (mailbox) page.posts.push(mailbox);
		context.window._lua_request = null;
		return page.posts.map((post) =>
			JSON.parse(typeof post === 'string' ? post : JSON.stringify(post))
		);
	};
	const text = (key) => {
		assert.ok(context._i18n_strings[key], `${key} is a text of the page`);
		return context._i18n_strings[key];
	};
	const said = () => elements.get('metrics_maintenance_text').textContent;
	const state = () => ({
		bar: elements.get('metrics_maintenance_bar').hidden,
		confirm: elements.get('btn_maintenance_confirm').hidden,
		cancel: elements.get('btn_maintenance_cancel').hidden,
		export: elements.get('btn_metrics_export').disabled,
		purge: elements.get('btn_metrics_purge').disabled
	});
	const send = (kind) => {
		assert.equal(run(`ask_metrics_maintenance('${kind}')`), true);
		return run('confirm_metrics_maintenance()');
	};
	const answer = (...values) =>
		run(`complete_metrics_maintenance(${values.map((v) => JSON.stringify(v)).join(', ')})`);
	const resets = () => sent().filter((post) => post.action === 'clear_cache').length;
	return {
		page,
		context,
		elements,
		run,
		timers,
		cleared,
		sent,
		text,
		said,
		state,
		send,
		answer,
		resets
	};
}

const IDLE_BUTTONS = { export: false, purge: false };
const BUSY_BUTTONS = { export: true, purge: true };

// ============================================
// ============================================
// ======= 1/ Nothing before Confirm ==========
// ============================================
// ============================================

for (const kind of ['export', 'purge']) {
	const view = open();
	assert.equal(view.run(`ask_metrics_maintenance('${kind}')`), true);
	assert.equal(view.said(), view.text(`ui_typing.maintenance_confirm_${kind}`));
	assert.deepEqual(view.state(), {
		bar: false,
		confirm: false,
		cancel: false,
		...IDLE_BUTTONS
	});
	assert.deepEqual(view.sent(), [], `${kind}: asking sends nothing`);
	view.run('cancel_metrics_maintenance()');
	assert.equal(view.state().bar, true, `${kind}: Cancel closes the bar`);
	assert.equal(view.run('confirm_metrics_maintenance()'), 0, `${kind}: Cancel withdraws`);
	assert.deepEqual(view.sent(), [], `${kind}: nothing was ever sent`);
}
{
	const view = open();
	assert.equal(view.run('confirm_metrics_maintenance()'), 0, 'Confirm without a question');
	for (const kind of ['drop', ''])
		assert.equal(view.run(`ask_metrics_maintenance('${kind}')`), false, `no kind "${kind}"`);
	assert.equal(view.state().bar, true, 'an unknown kind shows nothing');
	assert.deepEqual(view.sent(), []);
}

// =========================================
// =========================================
// ======= 2/ One request, one owner =======
// =========================================
// =========================================

for (const host of ['macos', 'windows', 'linux']) {
	const view = open(host);
	const id = view.send('purge');
	assert.equal(id, 1, `${host}: the first request is number one`);
	assert.deepEqual(view.sent(), [{ action: 'metrics_purge', maintenance_id: 1 }], host);
	assert.equal(view.said(), view.text('ui_typing.maintenance_pending'));
	assert.deepEqual(view.state(), { bar: false, confirm: true, cancel: true, ...BUSY_BUTTONS });
	assert.equal(view.run('confirm_metrics_maintenance()'), 0, `${host}: a second click`);
	for (const kind of ['export', 'purge'])
		assert.equal(view.run(`ask_metrics_maintenance('${kind}')`), false, `${host}: busy`);
	assert.equal(view.sent().length, 1, `${host}: still one request`);
}
{
	// Windows takes a text, the Linux bridge an object, macOS polls the mailbox.
	const windows = open('windows');
	windows.send('export');
	assert.equal(typeof windows.page.posts[0], 'string');
	const linux = open('linux');
	linux.send('export');
	assert.equal(typeof linux.page.posts[0], 'object');
	const macos = open('macos');
	macos.send('export');
	assert.deepEqual(macos.page.posts, [], 'macOS posts nothing on the WebKit handler');
	assert.equal(typeof macos.context.window._lua_request, 'string');
	const bare = open('linux');
	bare.context.webkit = {};
	bare.send('export');
	assert.equal(typeof bare.context.window._lua_request, 'string', 'no handler: the mailbox');
}
{
	// Confirm once: the finished request is not replayed by a later click.
	const view = open();
	const id = view.send('purge');
	assert.equal(view.answer(id, false, null), true);
	assert.equal(view.run('confirm_metrics_maintenance()'), 0, 'the question was consumed');
	assert.equal(view.sent().length, 1);
	assert.equal(view.send('export'), id + 1, 'ids never repeat');
}

// ===========================================
// ===========================================
// ======= 3/ Answers that are refused =======
// ===========================================
// ===========================================

{
	const view = open();
	for (const [id, ok] of [
		[0, true],
		[-1, true],
		[null, true],
		[1, true]
	])
		assert.equal(view.answer(id, ok, null), false, `idle page: answer ${id} is nobody's`);
	assert.equal(view.resets(), 0);
	assert.equal(view.state().bar, true);
	const id = view.send('purge');
	for (const other of [id + 1, id - 1, 0, -id, id + 0.5, String(id)])
		assert.equal(view.answer(other, true, null), false, `answer of ${other} refused`);
	for (const ok of [1, 0, 'true', null])
		assert.equal(view.answer(id, ok, null), false, `ok ${JSON.stringify(ok)} is no boolean`);
	assert.equal(view.said(), view.text('ui_typing.maintenance_pending'), 'still waiting');
	assert.deepEqual(view.state(), { bar: false, confirm: true, cancel: true, ...BUSY_BUTTONS });
	assert.equal(view.resets(), 0, 'a refused answer erases nothing from the page');
	assert.deepEqual(view.cleared, [], 'the watchdog keeps running');
}

// ===============================
// ===============================
// ======= 4/ The outcomes =======
// ===============================
// ===============================

/** One request of a kind and its answer; returns the page. */
function outcome(kind, ...answer) {
	const view = open();
	const id = view.send(kind);
	assert.equal(view.answer(id, ...answer), true);
	assert.deepEqual(view.state(), { bar: false, confirm: true, cancel: true, ...IDLE_BUTTONS });
	assert.deepEqual(view.cleared, [1], 'the watchdog of the request is stopped');
	assert.equal(view.answer(id, ...answer), false, 'answered once');
	return view;
}
const PATH = '/home/u/Downloads/x.sqlite';
const written = (view, key) => view.text(key).replace('{path}', PATH);
{
	assert.ok(open().text('ui_typing.maintenance_export_done').includes('{path}'));
	const done = outcome('export', true, PATH);
	assert.equal(done.said(), written(done, 'ui_typing.maintenance_export_done'));
	assert.equal(done.resets(), 0, 'an Export erases nothing');
	for (const nothing of [null, undefined]) {
		const view = open();
		const id = view.send('export');
		view.context.answered_path = nothing;
		view.run(`complete_metrics_maintenance(${id}, true, answered_path)`);
		assert.equal(view.said(), view.text('ui_typing.maintenance_export_done').replace('{path}', ''));
	}
	const failed = outcome('export', false, PATH);
	assert.equal(failed.said(), written(failed, 'ui_typing.maintenance_export_failed'));
	// Export has no held or recorded state: the boolean decides.
	for (const state of ['held', 'recorded']) {
		const yes = outcome('export', true, PATH, state);
		assert.equal(yes.said(), written(yes, 'ui_typing.maintenance_export_done'), state);
		const no = outcome('export', false, PATH, state);
		assert.equal(no.said(), written(no, 'ui_typing.maintenance_export_failed'), state);
	}
}
for (const [ok, state, key, resets] of [
	[true, '', 'purge_done', 1],
	[true, 'held', 'purge_held', 1],
	[false, 'recorded', 'purge_recorded', 0],
	[false, '', 'purge_failed', 0],
	[false, 'confirm', 'purge_failed', 0],
	[true, 'failed', 'purge_done', 1]
]) {
	const view = outcome('purge', ok, null, state);
	assert.equal(view.said(), view.text(`ui_typing.maintenance_${key}`), `${ok} "${state}"`);
	assert.equal(view.resets(), resets, `${key}: the page redraws only once it is erased`);
}

// ===============================
// ===============================
// ======= 5/ The watchdog =======
// ===============================
// ===============================

{
	const view = open();
	const first = view.send('purge');
	assert.deepEqual(
		view.timers.map((timer) => timer.delay),
		[120_000],
		'the page waits two minutes for the writer'
	);
	view.answer(first, false, null);
	const second = view.send('export');
	view.timers[0].callback();
	assert.equal(view.said(), view.text('ui_typing.maintenance_pending'), 'an old watchdog');
	assert.deepEqual(view.state(), { bar: false, confirm: true, cancel: true, ...BUSY_BUTTONS });
	view.timers[1].callback();
	assert.equal(view.said(), view.text('ui_typing.maintenance_timeout'));
	assert.deepEqual(view.state(), { bar: false, confirm: true, cancel: true, ...IDLE_BUTTONS });
	assert.equal(view.answer(second, true, PATH), false, 'a late answer changes nothing');
	assert.equal(view.resets(), 0);
}

// A page without the bar or the buttons (another layout of the page) still works.
{
	const view = open();
	for (const id of ['metrics_maintenance_bar', 'btn_metrics_export', 'btn_metrics_purge'])
		view.elements.delete(id);
	const id = view.send('purge');
	assert.equal(view.said(), undefined, 'no bar, no line');
	view.run('cancel_metrics_maintenance()');
	assert.equal(view.answer(id, false, null), true);
}

console.log('test-mutation-metrics-controls-maintenance: all checks passed.');
