// tools/test/ui-pages/dialogs/error-dialog-page.test.cjs

/**
 * ==============================================================================
 * MODULE: Error Window Page Behaviour
 * DESCRIPTION:
 * Pins what the error window shows for each host message and what its buttons
 * post.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { STRINGS, loadErrorDialog } = require('../support/mutation-error-dialog-page.cjs');

const ACTING = ['btn-report', 'btn-copy', 'btn-open-log'];
const init = (over = {}) => ({
	type: 'init',
	module: 'menu.build',
	message: 'boom',
	log_path: '/l/log.txt',
	text: 'report text',
	more: 0,
	...over
});

/** The page with the host's handles on it. */
function open(globals) {
	const page = loadErrorDialog(globals);
	const el = (id) => page.byId.get(id);
	return {
		...page,
		el,
		text: (id) => el(id).textContent,
		enabled: () => ACTING.map((id) => !el(id).disabled),
		status: () => [el('status').textContent, el('status').className],
		receive: (message) => page.context.receiveErrorDialog(message)
	};
}

const ALL_ON = [true, true, true];
const ALL_OFF = [false, false, false];

// ===== Before the error arrives =====
{
	const page = open();
	assert.deepEqual(page.messages, ['ready']);
	assert.equal(page.text('heading'), 'Loading');
	assert.deepEqual(page.enabled(), ALL_OFF);
	assert.equal(page.el('btn-close').disabled, false);
	for (const junk of [null, undefined, 0, 'init', Object.assign(() => {}, init())])
		page.receive(junk);
	page.receive({ type: 'more', count: 3 });
	page.receive({ type: 'other' });
	assert.equal(page.text('heading'), 'Loading');
	assert.equal(page.text('intro'), '');
	assert.deepEqual(page.status(), ['', 'status info']);
}

// ===== The error =====
{
	const page = open();
	page.receive({ type: 'action', action: 'copy', ok: true });
	assert.deepEqual(page.status(), ['copied', 'status ok']);
	page.receive(init());
	assert.deepEqual(page.status(), ['', 'status info'], 'a new error clears the status');
	assert.deepEqual(page.enabled(), ALL_ON);
	const shown = {
		heading: 'Heading',
		intro: 'Intro',
		module: 'menu.build',
		message: 'boom',
		logged: 'logged in /l/log.txt',
		'btn-open-log': 'Open the log',
		'details-text': 'report text',
		'disable-hint': 'turn off: Debug > Show errors',
		more: ''
	};
	for (const [id, text] of Object.entries(shown)) assert.equal(page.text(id), text, id);
	assert.equal(page.el('more').hidden, true);

	const more = () => [page.el('more').hidden, page.text('more')];
	page.receive({ type: 'more', count: 1 });
	assert.deepEqual(more(), [false, '1 more']);
	assert.equal(page.text('message'), 'boom', 'the first error stays');
	for (const count of [0, -1, undefined, 'x']) {
		page.receive({ type: 'more', count: 2 });
		page.receive({ type: 'more', count });
		assert.deepEqual(more(), [true, ''], String(count));
	}
	page.receive(init({ more: '4' }));
	assert.deepEqual(more(), [false, '4 more']);
}

// ===== The outcome of an action =====
{
	const page = open();
	page.receive(init());
	const outcomes = [
		[{ action: 'copy', ok: true }, ['copied', 'status ok']],
		[{ action: 'open_log', ok: 1 }, ['', 'status info']],
		[{ action: 'report', ok: true }, ['reported', 'status ok']],
		[{ action: 'copy', ok: false }, ['failed', 'status fail']],
		[{ action: 'copy', ok: 'true' }, ['failed', 'status fail']],
		[{ action: 'copy', ok: 0, missing: false }, ['failed', 'status fail']],
		[{ action: 'open_log', ok: false, missing: true }, ['missing', 'status info']],
		[{ action: 'copy', ok: true, missing: 1 }, ['missing', 'status info']]
	];
	for (const [message, expected] of outcomes) {
		page.receive({ type: 'action', ...message });
		assert.deepEqual(page.status(), expected, JSON.stringify(message));
	}
	assert.equal(page.text('heading'), 'Heading');
}

// ===== The buttons =====
{
	const page = open();
	page.receive(init());
	page.messages.length = 0;
	for (const id of [...ACTING, 'btn-close']) page.el(id).click();
	assert.deepEqual(page.messages, [
		{ action: 'report' },
		{ action: 'copy' },
		{ action: 'open_log' },
		{ action: 'close' }
	]);
}

// ===== The Linux response hook =====
{
	const page = open();
	const encoded = encodeURIComponent(JSON.stringify(init()));
	page.context.__hostBridgeResponse('other', false, encoded);
	assert.equal(page.text('heading'), 'Loading');
	page.context.__hostBridgeResponse('error_dialog', false, '%');
	assert.equal(page.text('heading'), 'Loading');
	assert.equal(page.errors.length, 1);
	page.context.__hostBridgeResponse('error_dialog', false, encoded);
	assert.equal(page.text('heading'), 'Heading');
	const base64 = Buffer.from(JSON.stringify({ type: 'more', count: 2 })).toString('base64');
	page.context.__hostBridgeResponse('error_dialog', true, base64);
	assert.equal(page.text('more'), '2 more');
}

// ===== Translations =====
{
	const page = open({ _i18n_strings: undefined });
	assert.equal(page.text('heading'), 'common.loading');
	page.receive(init());
	assert.equal(page.text('logged'), 'error_dialog.logged_in');
}
{
	// The locale arrives after the script and the error: the window draws again.
	const applied = [];
	const page = open({ _i18n_strings: {}, i18n_apply: (strings) => applied.push(strings) });
	page.receive(init());
	page.context._i18n_strings = STRINGS;
	page.context.i18n_apply(STRINGS);
	assert.equal(applied.length, 1);
	assert.equal(applied[0], STRINGS);
	assert.equal(page.text('heading'), 'Heading');
}
{
	const page = open({ _i18n_strings: {} });
	page.context._i18n_strings = STRINGS;
	page.context.i18n_apply(STRINGS);
	assert.equal(page.text('heading'), 'Loading');
}

console.log('error dialog page: all checks passed');
