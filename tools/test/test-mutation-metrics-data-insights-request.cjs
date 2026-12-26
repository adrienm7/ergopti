// tools/test/test-mutation-metrics-data-insights-request.cjs

/**
 * ==============================================================================
 * MODULE: Typing Metrics Range Request Delay
 * DESCRIPTION:
 * Asks the real page for a period and reads when the request leaves it for the
 * macOS host: after the dispatch delay, not before.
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
