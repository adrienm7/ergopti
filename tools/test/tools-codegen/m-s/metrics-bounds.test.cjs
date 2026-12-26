// tools/test/tools-codegen/m-s/metrics-bounds.test.cjs

/**
 * ==============================================================================
 * MODULE: Metrics and Theme Codegen Bounds
 * DESCRIPTION:
 * The smallest accepted ledger bound, what the site keeps of an unmeasured
 * figure, and the theme check that refuses a malformed palette color.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { load } = require('../helpers/memory-sandbox.cjs');

test('a ledger bound of 1 is a positive integer', () => {
	const { validate } = load('metrics/codegen-ledger-rows.cjs', { expose: ['validate'] }).internals;
	assert.doesNotThrow(() =>
		validate({
			format_version: 1,
			ledger_version: 1,
			idle_cut_ms: 1,
			max_events: 1,
			max_events_json_bytes_per_keystroke: 1,
			boundary_markers: [],
			control_tokens: {},
			meta_keys: {}
		})
	);
});

test('a figure the analyzer did not measure stays unmeasured, not zero', () => {
	const { round } = load('site/codegen-site-layout-metrics.cjs', { expose: ['round'] }).internals;
	assert.equal(round(null, 2), null);
	assert.equal(round(undefined, 2), undefined);
	assert.equal(round(1.005001, 2), 1.01);
});

test('the theme check refuses a malformed palette color by its row', () => {
	const { validate } = load('app/codegen-native-theme.cjs', { expose: ['validate'] }).internals;
	const theme = {
		hotstring_palette: [{ name: 'red', hex: 'red', i18n: 'k' }],
		download_accent: { model: '#000000' }
	};
	assert.throws(() => validate(theme, { k: 'Red' }, {}), /"red" has hex "red"/);
});
