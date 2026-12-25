// tools/test/mutation/healthcheck-page-render.test.js

/**
 * ==============================================================================
 * MODULE: Diagnostics Page Rendering Mutation Suite
 * DESCRIPTION:
 * Pins what the diagnostics page (_shared/ui/healthcheck/script.js) shows and
 * asks for: loading and toolbar states, the collection controls, the checks and
 * their cancellation, host messages and every button.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import {
	CHECKBOXES,
	TOOLBAR_BUTTONS,
	config,
	loadPage,
	plain,
	snapshot
} from './healthcheck-page-fixture.js';

const LOADING = '<p class="loading">esc(<loading>)</p>';

/**
 * A page after init, with its posts drained.
 * @param {object} [fields] Snapshot fields.
 * @param {object} [extra] Init message fields.
 * @returns {{page: object, shown: object}}
 */
function ready(fields, extra) {
	const page = loadPage();
	const shown = page.init(snapshot(fields), extra);
	page.posted();
	return { page, shown };
}

test('before the host answers, nothing is actionable', () => {
	const page = loadPage();
	assert.deepEqual(page.calls.bridge, ['healthcheck']);
	assert.deepEqual(page.posted(), ['ready']);
	assert.equal(page.el('content').innerHTML, LOADING);
	for (const id of [...TOOLBAR_BUTTONS, ...CHECKBOXES])
		assert.equal(page.el(id).disabled, true, id);
});

test('init renders the snapshot and enables the toolbar', () => {
	const { page } = ready({ detailed: 1, extensive: true });
	assert.equal(page.el('content').innerHTML, 'HTML of linux');
	const preview = JSON.parse(page.el('preview-text').textContent.slice('SHARE '.length));
	assert.equal(preview.driver, 'linux');
	assert.deepEqual(preview.page_check_observations, {
		source: 'installed_page_reported',
		qualification: 'unqualified',
		results: { c1: { state: 'pending' } }
	});
	assert.equal(page.el('chk-details').checked, true);
	assert.equal(page.el('chk-extensive').checked, true);
	assert.equal(page.el('deep-progress').textContent, 'progress 2/2');
	assert.equal(page.el('deep-results').textContent, 'report linux <loading>');
	for (const id of [...CHECKBOXES, 'btn-copy', 'btn-refresh', 'btn-open-logs']) {
		assert.equal(page.el(id).disabled, false, id);
	}
	const quiet = ready({ detailed: 'yes' }).page;
	assert.equal(quiet.el('chk-details').checked, false);
	assert.equal(quiet.el('chk-extensive').checked, false);
	assert.equal(quiet.el('deep-progress').textContent, '');
});

test('a host that sends no snapshot leaves the loading state', () => {
	const page = loadPage();
	assert.throws(() => page.send({ type: 'init', config: config() }));
	page.el('content').innerHTML = '';
	page.relabel();
	assert.equal(page.el('content').innerHTML, LOADING);
});

test('a host must state its collection capability', () => {
	for (const stated of [
		undefined,
		{},
		{ capabilities: {} },
		{ capabilities: { diagnostic_collection: 1 } }
	]) {
		assert.throws(
			() => loadPage().send({ type: 'init', config: stated, snapshot: snapshot() }),
			/^Error: health check host must state its diagnostic_collection capability$/
		);
	}
});

test('the collection controls follow the host phase', () => {
	const { page } = ready();
	const controls = () => ({
		start: page.el('btn-collect-windows').disabled,
		cancel: page.el('btn-collection-cancel').hidden,
		guided: page.el('btn-collection-guided').hidden,
		skip: page.el('btn-collection-skip').hidden,
		open: page.el('btn-collection-open').hidden,
		text: page.el('collection-progress').textContent
	});
	const rows = [
		[{ phase: 'idle' }, false, true, true, true, true, ''],
		[{ phase: 'completed' }, false, true, true, true, true, 'healthcheck.collection.complete'],
		[{ phase: 'failed' }, false, true, true, true, true, 'healthcheck.collection.failed'],
		[{ phase: 'running', completed: 1, total: 3 }, true, false, true, true, true, 'progress 1/3'],
		[{ phase: 'guided' }, true, false, false, false, true, 'progress 0/0'],
		[
			{ phase: 'completed', owner_pending: 1 },
			true,
			false,
			true,
			true,
			true,
			'healthcheck.collection.complete'
		],
		[{ phase: 'idle', archive_created: true }, false, true, true, true, false, ''],
		[{ phase: 'idle', folder_available: 1 }, false, true, true, true, false, '']
	];
	for (const [collection, start, cancel, guided, skip, open, text] of rows) {
		page.send({ type: 'collection', collection });
		assert.deepEqual(
			controls(),
			{ start, cancel, guided, skip, open, text },
			JSON.stringify(collection)
		);
		assert.equal(page.el('btn-collect-windows').title, '');
	}
	for (const message of [{}, { collection: {} }, { collection: { phase: 1 } }]) {
		page.send({ type: 'collection', ...message });
		assert.equal(page.el('btn-collection-open').hidden, false);
	}
});

test('a host without collection says why the button is off', () => {
	const unsupported = config();
	unsupported.capabilities.diagnostic_collection = false;
	const page = loadPage();
	page.send({ type: 'init', config: unsupported, snapshot: snapshot() });
	const early = loadPage();
	early.send({ type: 'collection', collection: { phase: 'idle' } });
	for (const current of [page, early]) {
		assert.equal(current.el('btn-collect-windows').disabled, true);
		assert.equal(current.el('btn-collect-windows').title, 'healthcheck.collection.unavailable');
		assert.equal(
			current.el('collection-progress').textContent,
			'healthcheck.collection.unavailable'
		);
	}
});

test('init takes the collection state it is given, or idle', () => {
	const { page } = ready({}, { collection: { phase: 'guided' } });
	assert.equal(page.el('btn-collection-guided').hidden, false);
	page.init();
	assert.equal(page.el('btn-collection-guided').hidden, true);
	assert.equal(page.el('collection-progress').textContent, '');
});

test('the check owner is started with the page rules and timers', () => {
	const { page, shown } = ready();
	const [run] = page.calls.starts;
	assert.equal(run.shown, shown);
	assert.deepEqual(plain(run.schema), config().schema);
	assert.equal(run.rules, 'rules');
	assert.equal(run.redact, page.window.ErgoptiRedact.apply);
	assert.equal(shown.diagnostic_checks, run.results);
	const step = () => {};
	assert.equal(run.schedule(step), 42);
	assert.deepEqual(page.calls.timers, [[step, 0]]);
	run.unschedule(42);
	assert.deepEqual(page.calls.cleared, [42]);
});

test('a published check is stored and shown, unless its snapshot is gone', () => {
	const { page, shown } = ready();
	const [run] = page.calls.starts;
	const renders = page.calls.renderHtml.length;
	run.publish('c1', { state: 'ok' });
	assert.deepEqual(plain(shown.diagnostic_checks.c1), { state: 'ok' });
	assert.equal(page.calls.renderHtml.length, renders + 1);
	page.send({ type: 'snapshot', snapshot: snapshot() });
	assert.equal(run.cancels, 1);
	run.publish('c2', {});
	assert.equal('c2' in shown.diagnostic_checks, false);
	assert.equal(page.calls.renderHtml.length, renders + 2);
});

test('a new snapshot clears the status', () => {
	const { page } = ready();
	page.action({ action: 'copy', ok: true });
	page.send({ type: 'snapshot', snapshot: snapshot({ driver: 'macos' }) });
	assert.equal(page.el('status').textContent, '');
	assert.equal(page.el('status').className, 'status info');
	assert.equal(page.el('content').innerHTML, 'HTML of macos');
});

test('messages that need a config or a snapshot are ignored before init', () => {
	const page = loadPage();
	page.send({ type: 'snapshot', snapshot: snapshot() });
	page.send({ type: 'probe', id: 'p', result: {} });
	page.send({ type: 'unknown' });
	assert.equal(page.el('content').innerHTML, LOADING);
	page.action({ action: 'cancel', ok: true, snapshot: snapshot() });
	assert.equal(page.el('content').innerHTML, LOADING);
	assert.equal(page.calls.starts.length, 0);
});

test('a probe answer is stored and its sections merged', () => {
	const kept = { old: 1, a: 1 };
	const { page, shown } = ready({
		sections: { kept, list: [1], text: 'x', empty: null }
	});
	page.send({
		type: 'probe',
		id: 'p',
		result: { state: 'ok' },
		sections: {
			kept: { a: 2 },
			list: { b: 2 },
			text: { c: 3 },
			empty: { d: 4 },
			added: { e: 5 },
			none: null
		}
	});
	assert.deepEqual(plain(shown.probes), { p: { state: 'ok' } });
	assert.equal(shown.sections.kept, kept);
	assert.deepEqual(plain(shown.sections), {
		kept: { old: 1, a: 2 },
		list: { b: 2 },
		text: { c: 3 },
		empty: { d: 4 },
		added: { e: 5 },
		none: {}
	});
	assert.equal(Array.isArray(shown.sections.list), false);
	page.send({ type: 'probe', id: 'q', result: 1 });
	assert.deepEqual(Object.keys(shown.probes), ['p', 'q']);
});

test('cancel stays enabled while checks run or cleanup is unsettled', () => {
	const disabled = (fields) => ready(fields).page.el('btn-cancel').disabled;
	const cases = [
		[{}, true],
		[{ count: { completed: 1, total: 2 } }, false],
		[{ probes: { p: { cleanup: 'pending' } } }, false],
		[{ probes: { p: { cleanup: 'settled' }, q: {}, r: null } }, true],
		[{ retired_probes: [null, { probes: { p: { cleanup: 'unknown' } } }] }, false],
		[{ retired_probes: [{}] }, true]
	];
	for (const [fields, expected] of cases) {
		assert.equal(disabled(fields), expected, JSON.stringify(fields));
	}
	const { page } = ready();
	page.calls.starts[0].publish('c1', { cleanup: 'pending' });
	assert.equal(page.el('btn-cancel').disabled, false);
});

test('cancel stops the checks once and marks pending probes cancelled', () => {
	const done = { state: 'ok' };
	const { page, shown } = ready({ probes: { a: { state: 'pending' }, b: done } });
	page.click('btn-cancel');
	assert.deepEqual(plain(shown.probes), {
		a: { state: 'cancelled', cleanup: 'pending' },
		b: done
	});
	assert.equal(page.el('btn-cancel').disabled, false);
	assert.deepEqual(page.posted(), [{ action: 'cancel' }]);
	page.click('btn-cancel');
	assert.equal(page.calls.starts[0].cancels, 1);
	const bare = ready().page;
	bare.click('btn-cancel');
	assert.deepEqual(bare.posted(), [{ action: 'cancel' }]);
});

test('a cancel answer replaces the snapshot and keeps the checks', () => {
	const { page, shown } = ready();
	const checks = shown.diagnostic_checks;
	const next = snapshot({ driver: 'windows' });
	page.action({ action: 'cancel', ok: true, snapshot: next });
	assert.equal(page.calls.renderHtml.at(-1), next);
	assert.equal(next.diagnostic_checks, checks);
	assert.equal(page.el('content').innerHTML, 'HTML of windows');
	assert.equal(page.el('status').textContent, '');
	assert.equal(page.el('status').className, 'status info');
	page.action({ action: 'open_path', ok: true, snapshot: snapshot() });
	assert.equal(page.el('content').innerHTML, 'HTML of windows');
	page.action({ action: 'cancel', ok: true });
	assert.equal(page.el('content').innerHTML, 'HTML of windows');
});

test('a missing file is information, a failure is a failure', () => {
	const { page } = ready();
	const status = () => [page.el('status').textContent, page.el('status').className];
	page.action({ action: 'open_path', ok: false, missing: 1 });
	assert.deepEqual(status(), ['healthcheck.status.missing', 'status info']);
	page.action({ action: 'copy', ok: false });
	assert.deepEqual(status(), ['healthcheck.status.failed', 'status fail']);
	page.action({ action: 'open_path', ok: true });
	assert.deepEqual(status(), ['', 'status info']);
});

test('translation fills placeholders in order and falls back to the key', () => {
	const { page } = ready({ extensive: true });
	page.window._i18n_strings['healthcheck.deep_tests.progress'] = '%s %s %s';
	page.relabel();
	assert.equal(page.el('deep-progress').textContent, '2 2 undefined');
	page.window._i18n_strings['healthcheck.deep_tests.progress'] = 7;
	page.relabel();
	assert.equal(page.el('deep-progress').textContent, 'healthcheck.deep_tests.progress');
	delete page.window._i18n_strings;
	page.relabel();
	assert.equal(page.el('deep-progress').textContent, 'healthcheck.deep_tests.progress');
});

test('new labels are applied before the page renders again', () => {
	const seen = [];
	const page = loadPage({ i18nApply: (strings) => seen.push(strings) });
	page.el('content').innerHTML = '';
	page.window.i18n_apply('labels');
	assert.deepEqual(seen, ['labels']);
	assert.equal(page.el('content').innerHTML, LOADING);
});

test('the Linux bridge hook routes only its own decodable answers', () => {
	const { page } = ready();
	const hook = page.window.__hostBridgeResponse;
	const payload = JSON.stringify({ type: 'action', action: 'copy', ok: true });
	const before = page.el('status').textContent;
	hook('other', false, payload);
	hook('healthcheck', false, 'bad');
	assert.equal(page.el('status').textContent, before);
	hook('healthcheck', true, payload);
	assert.equal(page.el('status').textContent, 'healthcheck.status.copied');
});

test('buttons post their action and nothing else', () => {
	const { page } = ready();
	for (const [id, action] of [
		['btn-collect-windows', 'collect_windows'],
		['btn-collection-cancel', 'collection_cancel'],
		['btn-collection-guided', 'collection_guided'],
		['btn-collection-skip', 'collection_skip'],
		['btn-collection-open', 'collection_open']
	]) {
		page.click(id);
		assert.deepEqual(page.posted(), [{ action }]);
	}
	page.click('btn-open-logs');
	assert.deepEqual(page.posted(), [{ action: 'open_path', id: 'logs_dir' }]);
});

test('refresh shows loading, forgets the pending export and states both options', () => {
	const { page } = ready();
	page.click('btn-copy');
	page.posted();
	page.el('chk-extensive').checked = true;
	page.click('btn-refresh');
	assert.equal(page.el('status').textContent, '<loading>');
	assert.equal(page.el('status').className, 'status info');
	assert.deepEqual(page.posted(), [{ action: 'refresh', detailed: false, extensive: true }]);
	page.click('btn-copy');
	assert.equal(page.posted().length, 1);
});

test('row buttons post their action and id', () => {
	const { page } = ready();
	const selectors = [];
	const attributes = { 'data-action': 'open_settings', 'data-id': 'keyboard' };
	const button = { getAttribute: (name) => attributes[name] ?? null };
	page.el('content').fire('click', {
		target: { closest: (selector) => (selectors.push(selector), button) }
	});
	page.el('content').fire('click', { target: { closest: () => null } });
	assert.deepEqual(selectors, ['button[data-action]']);
	assert.deepEqual(page.posted(), [{ action: 'open_settings', id: 'keyboard' }]);
});

test('unticking extensive checks stops them at once', () => {
	const { page, shown } = ready({ extensive: true });
	page.check('chk-extensive', true);
	assert.equal(page.calls.starts[0].cancels, 0);
	assert.equal(shown.extensive, true);
	assert.deepEqual(page.posted(), [{ action: 'refresh', detailed: false, extensive: true }]);
	page.check('chk-extensive', false);
	assert.equal(page.calls.starts[0].cancels, 1);
	assert.equal(shown.extensive, false);
	assert.deepEqual(page.posted(), [{ action: 'refresh', detailed: false, extensive: false }]);
	const early = loadPage();
	early.posted();
	early.check('chk-extensive', false);
	assert.equal(early.posted().length, 1);
});

test('unticking details drops the opt-in facts before asking again', () => {
	const { page } = ready({ detailed: true, secret: 'x' });
	page.check('chk-details', true);
	assert.match(page.el('preview-text').textContent, /"secret":"x"/);
	page.posted();
	page.check('chk-details', false);
	assert.equal(page.el('content').innerHTML, 'HTML of linux-stripped-100');
	assert.doesNotMatch(page.el('preview-text').textContent, /secret/);
	assert.equal(page.el('status').textContent, '<loading>');
	assert.equal(page.el('status').className, 'status info');
	assert.deepEqual(page.posted(), [{ action: 'refresh', detailed: false, extensive: false }]);
	const early = loadPage();
	early.posted();
	early.check('chk-details', false);
	assert.deepEqual(early.posted(), [{ action: 'refresh', detailed: false, extensive: false }]);
});
