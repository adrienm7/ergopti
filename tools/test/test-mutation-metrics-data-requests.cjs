// tools/test/test-mutation-metrics-data-requests.cjs

/**
 * ==============================================================================
 * MODULE: Typing Metrics Period Answers
 * DESCRIPTION:
 * Drives the real page's period reads from their edges: an answer tagged with
 * no request, an outcome the page does not name, today's omitted tables asked
 * again over an open period, and the cards once an answer has landed.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { TODAY, typingPage, item, runner } = require('./support/metrics-data-page.cjs');

const { test, report } = runner();

const t = (page, key) => page.context._t(['ui_typing', key].join('.'));
const status = (page) => page.element('range_status').textContent;
const table = (page) => page.html('metrics_table_body');

/** A page whose first figures are on screen and whose host asks nothing more. */
function ready(range = { historical: { c: { z: item(3) } }, today: {} }) {
	const page = typingPage();
	page.publish({ '2026-09-02': { a: { chars: 1 } } }, range);
	page.advance();
	page.context._lua_request = null;
	return page;
}

test('an answer tagged zero is no request, even when none is in flight', () => {
	const page = ready();
	assert.equal(page.state.active_range_request_id, 0);
	assert.equal(page.context.can_receive_range_data(0), false);
	const answer = { historical: { c: { q: item(9) } }, today: {} };
	assert.equal(page.context.receive_range_data(answer, 0), false);
	assert.equal(page.state.data.c.q, undefined, 'the figures stay those shown');
	assert.equal(page.state.data.c.z.count, 3);
});

test('an outcome the page does not name puts the table back and says nothing', () => {
	const page = ready();
	page.element('metrics_table_body').innerHTML = 'last rows';
	page.context.request_range_data();
	page.advance(0);
	assert.equal(status(page), t(page, 'range_loading'));
	assert.equal(
		page.context.complete_range_request(page.state.active_range_request_id, 'gone'),
		true
	);
	page.advance(0);
	assert.equal(table(page), 'last rows');
	assert.equal(status(page), '');
});

test('the omitted tables of today are asked again when the period has no start', () => {
	const page = ready();
	page.state.today_partial_types = ['pg'];
	page.state.current_tab = 'pg';
	page.period('', TODAY);
	assert.equal(page.context.request_partial_today_refresh(), true);
	assert.equal(page.polled().end_date, TODAY);
});

test('once an answer has landed, an empty card says there is nothing to show', () => {
	const page = typingPage();
	page.element('ergo_bigram_loading').textContent = 'computing';
	page.publish({}, {});
	page.advance();
	assert.equal(page.element('ergo_bigram_loading').textContent, t(page, 'no_data'));
	assert.equal(page.element('ergo_bigram_details').style.display, 'none');
});

report('typing metrics period answers');
