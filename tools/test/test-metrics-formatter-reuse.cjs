// tools/test/test-metrics-formatter-reuse.cjs

/**
 * ==============================================================================
 * TEST: The Typing Dashboard Reuses Its Intl Formatters
 * DESCRIPTION:
 * Building an Intl formatter costs far more than using one. The dashboard
 * built one per calendar cell and one per number, hundreds at each refresh: a
 * quarter of the page's whole render time (2026-12-22). The real page draws
 * its calendar and formats numbers here, with the constructors counted.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const vm = require('node:vm');
const { loadMetricsTypingPage } = require('./support/metrics-apps-page.cjs');

const page = loadMetricsTypingPage('windows');
vm.runInContext(
	`globalThis.built = { DateTimeFormat: 0, NumberFormat: 0 };
	for (const kind of Object.keys(built)) {
		Intl[kind] = new Proxy(Intl[kind], {
			construct(target, args) {
				built[kind]++;
				return new target(...args);
			}
		});
	}
	Date.prototype.toLocaleDateString = () => {
		throw new Error('a calendar cell built its own formatter');
	};
	_render_activity_calendar();
	for (let value = 0; value < 500; value++) format_number(value * 5000);`,
	page.context
);
assert.match(
	page.elements.get('activity_calendar_container').innerHTML,
	/<title>\p{L}+ \d+ \p{L}+ \d{4} — /u,
	'the calendar names its days'
);
const { DateTimeFormat, NumberFormat } = page.context.built;
assert.equal(DateTimeFormat, 1);
assert.ok(NumberFormat <= 2, `one formatter per number style, not ${NumberFormat}`);

console.log('[OK] the typing dashboard builds one date formatter and two number formatters.');
