// tools/test/test-mutation-metrics-data-insights-request.cjs

/**
 * ==============================================================================
 * MODULE: Typing Metrics Range Request Timing
 * DESCRIPTION:
 * Asks the real page for a period and reads when the request leaves it for the
 * macOS host and when its status is announced as the application filter closes.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { typingPage } = require('./support/metrics-data-page.cjs');

test('a period request leaves the page fifty milliseconds after it was asked', () => {
	const page = typingPage();
	page.publish({});
	page.advance(1000);
	page.context._lua_request = null;
	page.context.request_range_data();
	page.advance(49);
	assert.equal(page.context._lua_request, null);
	page.advance(50);
	assert.notEqual(page.context._lua_request, null);
});

/** A page that has closed the application filter on a new selection. */
function closedFilter() {
	const page = typingPage();
	page.publish({ '2026-09-02': { a: { chars: 1 }, b: { chars: 1 } } });
	page.advance(1000);
	page.element('app_modal').style.display = 'flex';
	page.apps('a');
	page.context.close_app_modal();
	return page;
}

const status = (page) => page.element('range_status').textContent;
const said = (page, key) => page.context._t(['ui_typing', key].join('.'));

test('closing the filter announces the loading once the page is back', () => {
	const page = closedFilter();
	assert.equal(page.state.loading_data, true);
	assert.ok(!status(page), 'nothing is written while the dialog still covers the page');
	page.advance(0);
	assert.equal(status(page), said(page, 'range_loading'));
});

test('a status still waiting never replaces a newer one', () => {
	const page = closedFilter();
	page.context.complete_range_request(page.state.active_range_request_id, 'failed');
	page.advance(0);
	assert.equal(status(page), said(page, 'range_failed'));
});
