// tools/test/test-mutation-metrics-figures-numbers.cjs

/**
 * ==============================================================================
 * MODULE: Numbers, Percentages And Durations Of The Metrics Windows
 * DESCRIPTION:
 * The real metrics_numbers.js writes them as the interface language does, with
 * the decimals asked for, and says a duration with the units it needs.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { shared } = require('../lib/paths.cjs');

const source = fs.readFileSync(shared('ui', 'metrics_numbers.js'), 'utf8');
const plain = (text) => text.replace(/[\u00A0\u202F]/g, ' ');

/** The module in a fresh realm, whose built formatters are counted. */
function load(globals) {
	const built = [];
	const counted = (Kind) =>
		class extends Kind {
			constructor(...parts) {
				super(...parts);
				built.push(parts);
			}
		};
	const context = vm.createContext({
		Intl: {
			NumberFormat: counted(Intl.NumberFormat),
			DateTimeFormat: counted(Intl.DateTimeFormat)
		},
		...globals
	});
	vm.runInContext(source, context);
	return { context, built };
}

const window = { _i18n_locale: 'fr' };
const { context, built } = load({ window });
const number = (...parts) => plain(context.number_text(...parts));
const percent = (...parts) => plain(context.percent_text(...parts));
const duration = (ms) => plain(context.duration_text(ms));

assert.equal(number(1234567.5), '1 234 568', 'no decimal unless asked for');
assert.equal(number(1234.5, 2), '1 234,50');
assert.equal(percent(12.34), '12,3 %', 'one decimal unless asked for');
assert.equal(percent(100, 0), '100 %');
assert.equal(percent(5, 2), '5,00 %');
assert.equal(built.length, 5, 'one formatter of each kind is built');
number(7);
percent(7);
assert.equal(built.length, 5, 'and it is kept for the next value');

// The interface language changes: the next value follows it.
window._i18n_locale = 'en';
assert.equal(number(1234.5, 2), '1,234.50');
assert.equal(percent(12.34), '12.3%');
assert.equal(context.number_locale(), 'en');

// Before the host seeds a language, or outside a window, the browser's applies.
window._i18n_locale = '';
assert.equal(context.number_locale(), undefined);
assert.equal(load({ window: {} }).context.number_locale(), undefined);
assert.equal(load({}).context.number_locale(), undefined);

window._i18n_locale = 'fr';
for (const [ms, words] of [
	[0, '0 ms'],
	[349.6, '350 ms'],
	[999, '999 ms'],
	[1000, '1 s'],
	[59_499, '59 s'],
	[59_500, '1 min'],
	[276_000, '4 min 36 s'],
	[3_599_000, '59 min 59 s'],
	[3_600_000, '1 h 00'],
	[3_659_000, '1 h 00'],
	[7_680_000, '2 h 08'],
	[4_500_000_000, '1 250 h 00']
])
	assert.equal(duration(ms), words, `${ms} ms`);
assert.equal(context.duration_text(7_680_000), '2\u00A0h\u00A008', 'a duration never wraps');

console.log('PASS numbers, percentages and durations of the metrics windows');
