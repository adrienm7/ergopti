// tools/test/ui-pages/pages/download-window-network.test.cjs

/**
 * ==============================================================================
 * MODULE: Managed Download Failure Behaviour
 * DESCRIPTION:
 * Runs the real failure renderer, alone and beside the window script: what it
 * draws, what it refuses without touching the page, and what its buttons post.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadPage } = require('../support/mutation-download-window-page.cjs');

const STRINGS = {
	cause: 'The proxy blocked the download',
	open: 'Open settings',
	again: 'Try again',
	number: 5,
	empty: '',
	list: ['not a string']
};
const ALONE = { scripts: ['host_bridge.js', 'download_window/network_failure.js'] };

let passed = 0;
/** Runs one case on a fresh page. */
function test(name, run, options) {
	try {
		run(loadPage({ strings: { ...STRINGS }, ...options }));
	} catch (error) {
		console.error('FAILED: ' + name);
		throw error;
	}
	passed++;
}

/** A valid report. */
function report(
	actions = [
		{ id: 'open_settings', label_key: 'open' },
		{ id: 'a', label_key: 'again' }
	]
) {
	return { message_key: 'cause', actions };
}

const show = (page, value = report(), session = 3, epoch = 5) =>
	page.context.showNetworkFailure(value, session, epoch);
const panel = (page) => page.byId('managed-network-actions');
const labels = (page) => panel(page).childNodes.map((button) => button.textContent);

/** A refused report leaves the page exactly as it was. */
function refused(page, ...args) {
	const retry = page.byId('btn-retry');
	retry.style.display = 'inline-block';
	page.byId('done-msg').textContent = 'host message';
	const before = panel(page) && [...panel(page).childNodes];
	assert.equal(page.context.showNetworkFailure(...args), false, JSON.stringify(args));
	assert.equal(page.byId('done-msg').textContent, 'host message');
	assert.equal(retry.style.display, 'inline-block');
	assert.deepEqual(panel(page) && [...panel(page).childNodes], before);
}

test(
	'a report draws its message and one button per action',
	(page) => {
		assert.equal(panel(page), null);
		page.byId('btn-retry').style.display = 'inline-block';
		assert.equal(show(page), true);
		assert.equal(page.byId('done-msg').textContent, STRINGS.cause);
		assert.equal(page.byId('btn-retry').style.display, 'none');
		assert.equal(panel(page).tagName, 'P');
		assert.equal(panel(page).className, 'btn-row');
		assert.deepEqual(labels(page), ['Open settings', 'Try again']);
		assert.deepEqual(
			panel(page).childNodes.map((button) => button.tagName),
			['BUTTON', 'BUTTON']
		);
		assert.equal(show(page, report([]), 3, 6), true);
		assert.deepEqual(labels(page), []);
		assert.equal(page.byId('ui-controls').childNodes.length, 1);
	},
	ALONE
);

test(
	'a button posts only the session, epoch and action id',
	(page) => {
		show(page);
		panel(page).childNodes[1].click();
		panel(page).childNodes[0].click();
		assert.deepEqual(page.messages, [
			{ action: 'failure_action', id: 'a', session: 3, epoch: 5 },
			{ action: 'failure_action', id: 'open_settings', session: 3, epoch: 5 }
		]);
	},
	ALONE
);

test(
	'a malformed session, epoch or report is refused',
	(page) => {
		for (const bad of [0, -1, 1.5, '1', undefined]) {
			refused(page, report(), bad, 5);
			refused(page, report(), 3, bad);
		}
		for (const value of [
			null,
			undefined,
			{ actions: [] },
			{ message_key: ['cause'], actions: [] },
			{ message_key: 'cause' },
			{ message_key: 'cause', actions: new Set(report().actions) },
			{ message_key: 'unknown', actions: [] },
			{ message_key: 'number', actions: [] },
			{ message_key: 'empty', actions: [] },
			{ message_key: 'list', actions: [] }
		]) {
			refused(page, value, 3, 5);
		}
		assert.equal(show(page, report(), 1, 1), true);
	},
	ALONE
);

test(
	'one bad action refuses the whole report',
	(page) => {
		const good = { id: 'good', label_key: 'open' };
		for (const action of [
			null,
			{ label_key: 'open' },
			{ id: ['abc'], label_key: 'open' },
			{ id: '', label_key: 'open' },
			{ id: '1ab', label_key: 'open' },
			{ id: 'ab1', label_key: 'open' },
			{ id: '_a', label_key: 'open' },
			{ id: 'A', label_key: 'open' },
			{ id: 'good', label_key: 'again' },
			{ id: 'other' },
			{ id: 'other', label_key: ['open'] },
			{ id: 'other', label_key: 'unknown' },
			{ id: 'other', label_key: 'number' }
		]) {
			refused(page, report([good, action]), 3, 5);
		}
		assert.equal(show(page, report([{ id: 'abc_def', label_key: 'open' }])), true);
	},
	ALONE
);

test(
	'a page without catalogue, message or controls refuses',
	(page) => {
		page.context._i18n_strings = undefined;
		assert.equal(show(page), false);
		page.context._i18n_strings = { ...STRINGS };
		page.remove('done-msg');
		assert.equal(show(page), false);
		assert.equal(panel(page), null);
	},
	ALONE
);

test(
	'a page without its controls refuses',
	(page) => {
		page.remove('ui-controls');
		page.document.getElementById = ((find) => (id) =>
			id === 'managed-network-actions' ? null : find(id))(page.document.getElementById);
		assert.equal(show(page), false);
		assert.equal(page.byId('done-msg').textContent, '');
	},
	ALONE
);

test(
	'a report is drawn without a Retry button on the page',
	(page) => {
		page.remove('btn-retry');
		assert.equal(show(page), true);
	},
	ALONE
);

test(
	'an older or retired epoch of a session is refused, another session starts over',
	(page) => {
		assert.equal(show(page), true);
		refused(page, report(), 3, 4);
		assert.equal(show(page), true, 'the displayed epoch may be redrawn');
		page.context.clearNetworkFailure();
		assert.deepEqual(labels(page), []);
		refused(page, report(), 3, 5);
		refused(page, report(), 3, 4);
		assert.equal(show(page, report(), 3, 6), true);
		assert.equal(show(page, report(), 4, 1), true);
	},
	ALONE
);

test(
	'clearing before anything was drawn is harmless',
	(page) => {
		page.context.clearNetworkFailure();
		page.emit('i18n:applied');
		assert.equal(panel(page), null);
		assert.equal(page.byId('done-msg').textContent, '');
	},
	ALONE
);

test(
	'a new locale redraws the retained report, whatever the host did to its own',
	(page) => {
		const value = report();
		show(page, value);
		value.message_key = 'unknown';
		value.actions.length = 0;
		page.context._i18n_strings = { cause: 'Bloqué', open: 'Réglages', again: 'Réessayer' };
		page.emit('i18n:applied');
		assert.equal(page.byId('done-msg').textContent, 'Bloqué');
		assert.deepEqual(labels(page), ['Réglages', 'Réessayer']);
		panel(page).childNodes[0].click();
		assert.deepEqual(page.messages, [
			{ action: 'failure_action', id: 'open_settings', session: 3, epoch: 5 }
		]);
		page.context.clearNetworkFailure();
		page.byId('done-msg').textContent = 'next';
		page.emit('i18n:applied');
		assert.equal(page.byId('done-msg').textContent, 'next');
		assert.deepEqual(labels(page), []);
	},
	ALONE
);

test('beside the window, only a failed operation of the same session is drawn', (page) => {
	page.context.setKind('mlx_model', 't', '', 3);
	refused(page, report(), 3, 5);
	page.context.done(true, 'ok');
	refused(page, report(), 3, 5);
	page.context.done(false, 'failed');
	refused(page, report(), 4, 5);
	assert.equal(show(page), true);
	page.context.resetUI();
	assert.deepEqual(labels(page), []);
});

test('a legacy window without a session accepts any report once it failed', (page) => {
	page.context.done(false, 'failed');
	assert.equal(show(page, report(), 8, 1), true);
});

console.log(`Managed download failure: ${passed} cases passed.`);
assert.equal(passed, 12);
