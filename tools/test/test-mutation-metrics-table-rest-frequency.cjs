// tools/test/test-mutation-metrics-table-rest-frequency.cjs

/**
 * ==============================================================================
 * MODULE: Typing Metrics Heatmap Key Frequency
 * DESCRIPTION:
 * A key's popup gives its share of all the physical presses, the whole of them
 * when it is the only press.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { entry } = require('./support/metrics-table-mutation-page.cjs');
const { loadHeatmapPage } = require('./support/metrics-table-mutation-heatmap.cjs');

const page = loadHeatmapPage('mac');

/** The popup's lines for the Q key when it holds every recorded press. */
function popupOfQ(count) {
	page.setData({ kc_physical: { 12: entry(count) }, kc: { 12: entry(count) } });
	page.show('kc');
	return page.lines('hm_kc', 12).join(' / ');
}

assert.match(popupOfQ(1), /100\.00%/);

console.log('OK typing metrics heatmap key frequency');
