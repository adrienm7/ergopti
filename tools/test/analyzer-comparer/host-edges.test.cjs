// tools/test/analyzer-comparer/host-edges.test.cjs

/**
 * ==============================================================================
 * MODULE: The Comparer's Host at Its Edges
 * DESCRIPTION:
 * An editor that hands nothing over, a metric added before any result, the
 * handover to the Optimiser without an app window, a filter the host's store
 * could still have offered, and the words of a refused link.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { dom } = require('../lib/comparer-mount.cjs');
const { open, tr } = require('./host-helpers.cjs');

const EDITOR_EVENT = 'ergopti-studio:editor-layouts';

const turn = () => new Promise((done) => setTimeout(done, 10));

/** An editor with no list is not read as a list of one unreadable layout. */
async function nothingFromTheEditor() {
	const page = await open();
	window.dispatchEvent(new dom.CustomEvent(EDITOR_EVENT, { detail: null }));
	await page.settle();
	assert.deepEqual(page.warnings, []);
}

/** With nothing compared and no metric yet, one can still be added. */
async function metricBeforeAnyResult() {
	const page = await open({ saved: { selected: [], userMetrics: [] } });
	await page.press('la-user-metrics-add');
	assert.equal(page.saved().userMetrics.length, 1);
}

/** Without an app window, the text and keyboard wait for the other page. */
async function handOver() {
	const page = await open({ saved: { tab: 'load' } });
	await page.press(page.one('button[data-go]'));
	const kept = JSON.parse(page.sessionStorage.getItem('ergopti.studio.optimizer_view.v1'));
	assert.equal(kept.view, page.one('button[data-go]').dataset.go);
	assert.equal(kept.keyboard, 'iso');
}

/** Once the store has answered, a family no layout has stops filtering. */
async function goneFamily() {
	const page = await open({
		saved: { tab: 'table', table: { family: 'gone' } },
		host: { store: { list: () => Promise.resolve([]) } }
	});
	await turn();
	await page.settle();
	assert.equal(page.$('la-row-family').value, '');
	await page.openView('load');
	assert.equal(page.saved().table.family, '');
}

/** A link that does not read says why. */
async function refusedLink() {
	const page = await open({ autostart: true, hash: '#l=1.garbage' });
	const status = () => page.$('la-share-status');
	for (let i = 0; i < 300 && status().hidden; i++) await turn();
	await page.settle();
	const [before] = tr('layout_analysis.share.link_refused', { reason: '\u0000' }).split('\u0000');
	assert.ok(status().textContent.startsWith(before), status().textContent);
	assert.ok(!status().textContent.includes('{'), status().textContent);
}

(async () => {
	for (const scenario of [
		nothingFromTheEditor,
		metricBeforeAnyResult,
		handOver,
		goneFamily,
		refusedLink
	])
		await scenario();
	console.log('[OK] the Comparer’s host at its edges');
})().catch((error) => {
	console.error(error);
	process.exit(1);
});
