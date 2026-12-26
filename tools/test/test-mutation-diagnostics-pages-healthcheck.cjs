// tools/test/test-mutation-diagnostics-pages-healthcheck.cjs

/**
 * ==============================================================================
 * MODULE: Diagnostics Page Redraws
 * DESCRIPTION:
 * Pins what the diagnostics page (_shared/ui/healthcheck/script.js) draws again
 * when something changes after the first snapshot: a probe's answer, the labels
 * of another language, a snapshot that drops the day log, and the day log size
 * at the edge of a rounding step. The page runs over the shared mutation
 * fixture of the healthcheck suites.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');

/** The fixture is an ES module. */
const fixture = () => import('./mutation/healthcheck-page-fixture.js');

/** A page after init, its day log ticked and answered. */
async function withDayLog(answered) {
	const { loadPage } = await fixture();
	const page = loadPage();
	page.init();
	page.check('chk-day-log', true);
	page.action({ action: 'day_log', ok: true, ...answered });
	page.posted();
	return page;
}

test("a probe's answer is drawn and reaches the preview at once", async () => {
	const { loadPage } = await fixture();
	const page = loadPage();
	const shown = page.init();
	const drawn = page.calls.renderHtml.length;
	page.send({
		type: 'probe',
		id: 'net',
		result: { state: 'ok' },
		sections: { network: { proxy: 'none' } }
	});
	assert.equal(page.calls.renderHtml.length, drawn + 1);
	const preview = JSON.parse(page.el('preview-text').textContent.slice('SHARE '.length));
	assert.deepEqual(preview.probes, { net: { state: 'ok' } });
	assert.deepEqual(preview.sections, { network: { proxy: 'none' } });
	assert.equal(shown.probes.net.state, 'ok');
});

test('the day log line is said again in the language that lands', async () => {
	const page = await withDayLog({ state: 'empty' });
	page.window._i18n_strings['healthcheck.day_log.empty'] = 'journal vide';
	page.relabel();
	assert.equal(page.el('day-log-status').textContent, 'journal vide');
});

test('a snapshot message that carries none still drops the day log', async () => {
	const page = await withDayLog({ state: 'empty' });
	assert.throws(() => page.send({ type: 'snapshot' }));
	assert.equal(page.el('chk-day-log').checked, false);
	assert.equal(page.el('day-log-status').textContent, '');
	assert.equal(page.el('day-log-preview').hidden, true);
});

test('a size in MiB is rounded from the exact binary unit', async () => {
	const page = await withDayLog({ state: 'too_large', bytes: 1310720, cap_bytes: 1048576 });
	assert.equal(page.el('day-log-status').textContent, 'size=1.3 MiB cap=1.0 MiB');
});
