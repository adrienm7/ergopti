// packages/analysis/optimizer/tests/web/unit/page_handoffs.test.js

/**
 * ==============================================================================
 * MODULE: Optimiser Hand-off Tests
 * DESCRIPTION:
 * Where the Optimiser sends a result and the score settings: to the app's own
 * tabs through its host, to the site that frames the page, or to the sibling
 * page when it stands alone, and what it says when this browser tab's storage
 * refuses. Then which of « Download », « Install » and « Emulate » each of them
 * offers, and why not.
 *
 * FEATURES & RATIONALE:
 * 1. One finished run per place: the tests of a place share its page and empty
 *    what they read, since a search is the slow part.
 * 2. The run is answered by the test as the worker would, so the layout handed
 *    over is known.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { change, openPage, plain, said } = require('../support/optimizer_page.js');

const ORIGIN = 'http://studio.test';
const EDITOR_PAGE = `${ORIGIN}/ui/layout_editor/index.html?lang=fr`;
const COMPARER_PAGE = `${ORIGIN}/ui/layout_analysis/index.html?lang=fr`;
const EDITOR_LAYOUT = 'ergopti.studio.editor_handoff.v1';
const EDITOR_INTENT = 'ergopti.studio.editor_intent.v1';
const COMPARER_LAYOUT = 'ergopti.studio.compare_handoff.v1';
const OPEN_EDITOR = { message: { type: 'ergopti-studio:open-editor' }, origin: ORIGIN };
const OPEN_COMPARER = { message: { type: 'ergopti-studio:open-comparer' }, origin: ORIGIN };
const GET_BUTTONS = ['lo-get-download', 'lo-get-install', 'lo-get-emulate'];

/** Runs a search to its end: the worker answers the start with Q and W exchanged. */
async function finish(page) {
	page.$('lo-run').click();
	await page.clock.advance(1);
	const { start, identity } = page.workers[0].sent[0].request;
	const rows = Object.assign({}, start.rows, { KeyQ: start.rows.KeyW, KeyW: start.rows.KeyQ });
	page.result = Object.assign({}, start, identity, { rows });
	const result = { layout: page.result, engineScore: 0, score: 0, restart: 0, evaluations: 9 };
	result.method = 'late_acceptance';
	result.change = { share: 0, count: 0, units: [] };
	page.workers[0].onmessage({ data: { type: 'done', result } });
	return page;
}

/** A page whose run has ended, opened once for the tests that name it. */
const finished = (options) => {
	let opened = null;
	return () =>
		(opened =
			opened ||
			finish(openPage(Object.assign({ workers: true, threads: 2, search: '?lang=fr' }, options))));
};

const framed = finished({ framed: true });
const alone = finished({});

/** Which « get it » buttons can be used. */
const usable = (page) => GET_BUTTONS.filter((id) => !page.$(id).disabled);

/** The notes under the buttons, as shown. */
const notes = (page) =>
	['lo-get-install-note', 'lo-get-emulate-note']
		.filter((id) => !page.$(id).hidden)
		.map((id) => page.$(id).textContent);

/** Clicks a button and gives what the framing site was told by it. */
function told(page, id) {
	page.posted.length = 0;
	page.$(id).click();
	return page.posted;
}

// ====================================
// ======= 1/ In the app ==============
// ====================================

test('the app opens the result, the exports and the score settings in its own tabs', async () => {
	const calls = [];
	const record =
		(name) =>
		(...given) =>
			calls.push([name, ...plain(given)]);
	const host = { emulates: () => true };
	for (const name of ['openEditor', 'openComparer', 'exportLayout', 'openScoreSettings'])
		host[name] = record(name);
	const page = openPage({ workers: true, threads: 2, framed: true, host });
	assert.deepEqual(usable(page), []);
	assert.deepEqual(notes(page), [
		said('layout_optimizer.get.install_note'),
		said('layout_optimizer.get.emulate_note')
	]);

	await finish(page);
	assert.deepEqual(usable(page), GET_BUTTONS);
	change(page.$('lo-get-format'), 'klc');
	for (const id of ['lo-open-editor', 'lo-open-comparer', ...GET_BUTTONS, 'lo-settings-edit'])
		page.$(id).click();
	assert.deepEqual(calls, [
		['openEditor', page.result],
		['openComparer', page.result],
		['exportLayout', page.result, { action: 'download', format: 'klc' }],
		['exportLayout', page.result, { action: 'install' }],
		['exportLayout', page.result, { action: 'emulate' }],
		['openScoreSettings']
	]);
	assert.deepEqual(page.posted, []);
	assert.equal(page.session.entries.size, 0);
});

test('an app whose driver does not emulate says so, and still installs', async () => {
	const host = { exportLayout() {}, emulates: () => false };
	const page = await finish(openPage({ workers: true, threads: 2, host }));
	const installsOnly = () => {
		assert.deepEqual(usable(page), ['lo-get-download', 'lo-get-install']);
		assert.deepEqual(notes(page), [
			said('layout_optimizer.get.install_note'),
			said('layout_optimizer.get.no_emulation')
		]);
	};
	installsOnly();
	// An older app does not say whether it emulates; the buttons are drawn again.
	delete host.emulates;
	page.document.dispatchEvent({ type: 'i18n:applied' });
	installsOnly();
});

// ====================================
// ======= 2/ On the site =============
// ====================================

test('the framed page hands its result over and asks the site to open the other tab', async () => {
	const page = await framed();
	assert.deepEqual(told(page, 'lo-open-editor'), [OPEN_EDITOR]);
	assert.deepEqual(page.session.json(EDITOR_LAYOUT), page.result);
	assert.equal(page.session.json(EDITOR_INTENT), null);

	assert.deepEqual(told(page, 'lo-open-comparer'), [OPEN_COMPARER]);
	assert.deepEqual(page.session.json(COMPARER_LAYOUT), page.result);
	assert.deepEqual(told(page, 'lo-settings-edit'), [OPEN_COMPARER]);
	assert.equal(page.window.location.href, `${ORIGIN}/ui/layout_optimizer/index.html?lang=fr`);
});

test('the site downloads only, in the format chosen, and says once that the app does the rest', async () => {
	const page = await framed();
	assert.deepEqual(usable(page), ['lo-get-download']);
	assert.deepEqual(notes(page), [said('layout_optimizer.get.app_only')]);

	page.session.entries.clear();
	change(page.$('lo-get-format'), 'xkb');
	assert.deepEqual(told(page, 'lo-get-download'), [OPEN_EDITOR]);
	assert.deepEqual(page.session.json(EDITOR_LAYOUT), page.result);
	assert.deepEqual(page.session.json(EDITOR_INTENT), { action: 'download', format: 'xkb' });
});

test('a site that knows a driver emulates still cannot emulate without the export of the app', async () => {
	const host = { emulates: () => true };
	const page = await finish(openPage({ workers: true, threads: 2, host }));
	assert.deepEqual(usable(page), ['lo-get-download']);
	assert.deepEqual(notes(page), [said('layout_optimizer.get.app_only')]);
});

test('a browser tab that refuses its storage says so and opens nothing', async () => {
	const page = await framed();
	page.session.blocked = true;
	const refusal = said('layout_optimizer.error.studio_handoff_failed');
	for (const id of ['lo-open-editor', 'lo-open-comparer', 'lo-get-download']) {
		page.$('lo-status').textContent = '';
		page.$('lo-status').classList.remove('lo-error');
		assert.deepEqual(told(page, id), []);
		assert.equal(page.$('lo-status').textContent, refusal);
		assert.equal(page.$('lo-status').classList.contains('lo-error'), true);
	}
	page.session.blocked = false;
});

// ====================================
// ======= 3/ A page alone ============
// ====================================

test('a page alone goes to the sibling page, in the same language', async () => {
	const page = await alone();
	const goes = (id) => {
		page.window.location.href = 'about:blank';
		page.$(id).click();
		return page.window.location.href;
	};
	assert.equal(goes('lo-open-editor'), EDITOR_PAGE);
	assert.equal(goes('lo-open-comparer'), COMPARER_PAGE);
	assert.equal(goes('lo-get-download'), EDITOR_PAGE);
	assert.equal(goes('lo-settings-edit'), COMPARER_PAGE);
});

test('the formats are the downloads of the editor without its navigation layer, the choice kept', () => {
	const page = openPage();
	const formats = ['toml', 'macos_bundle', 'macos_iso', 'macos_ansi', 'xkb', 'klc', 'dll'];
	formats.push('kla', 'kalamine', 'dof', 'genkey', 'cmini');
	assert.deepEqual(
		page.$('lo-get-format').options.map((option) => [option.value, option.textContent]),
		formats.map((id) => [id, said(`layout_editor.export.option.${id}`)])
	);
	assert.equal(page.$('lo-get-format').value, 'toml');
	change(page.$('lo-get-format'), 'dof');
	page.document.dispatchEvent({ type: 'i18n:applied' });
	assert.equal(page.$('lo-get-format').value, 'dof');
});
