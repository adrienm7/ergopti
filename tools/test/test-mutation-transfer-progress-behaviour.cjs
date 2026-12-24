// tools/test/test-mutation-transfer-progress-behaviour.cjs

/**
 * ==============================================================================
 * MODULE: Transfer Progress Behaviour
 * DESCRIPTION:
 * Exact behaviour of _shared/ui/transfer_progress.js: the unit, precision and
 * language asked of Intl, the duration words and the sliding speed window.
 *
 * FEATURES & RATIONALE:
 * 1. Intl and Date are recorders, so what is asked is exact and no ICU data or
 *    clock decides the result.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const { shared } = require('../lib/paths.cjs');
const { withMutant } = require('./support/mutant-sandbox.cjs');

const SOURCE = path.join(shared('ui'), 'transfer_progress.js');
const CODE = fs.readFileSync(SOURCE, 'utf8');
const NOW = 123456;

const tests = [];
const test = (name, fn) => tests.push([name, fn]);
const plain = (value) => JSON.parse(JSON.stringify(value));

/** Loads the meter; `formats` records each Intl request. */
function load(globals = {}) {
	const formats = [];
	const sandbox = {
		Intl: {
			NumberFormat: function (locale, options) {
				return {
					format: (value) => {
						formats.push({ locale, options: plain(options), value });
						return `${value} ${options.unit}`;
					}
				};
			}
		},
		Date: { now: () => NOW },
		...globals
	};
	const context = vm.createContext(withMutant(sandbox));
	vm.runInContext(CODE, context, { filename: SOURCE });
	return { context, formats };
}

const page = load({ document: { documentElement: { lang: 'fr' } } });
const P = page.context.TransferProgress;

test('the meter is published on the window when there is one, else globally', () => {
	const window = {};
	const { context } = load({ window });
	assert.deepEqual(Object.keys(window.TransferProgress).sort(), [
		'create',
		'formatBytes',
		'formatDuration'
	]);
	assert.equal(context.TransferProgress, undefined);
	assert.equal(typeof P.create, 'function');
});

test('the locale is the page language, else English', () => {
	const localeOf = (globals) => {
		const { context, formats } = load(globals);
		context.TransferProgress.formatBytes(1);
		return formats[0].locale;
	};
	assert.equal(localeOf({ document: { documentElement: { lang: 'de' } } }), 'de');
	assert.equal(localeOf({ document: { documentElement: { lang: '' } } }), 'en');
	assert.equal(localeOf({ document: { documentElement: { lang: 5 } } }), 'en');
	assert.equal(localeOf({ document: { documentElement: null } }), 'en');
	assert.equal(localeOf({}), 'en');
});

test('bytes take a decimal unit, one decimal under ten', () => {
	for (const [bytes, unit, value, digits] of [
		[0, 'kilobyte', 0, 1],
		[9999, 'kilobyte', 9.999, 1],
		[10000, 'kilobyte', 10, 0],
		[999999, 'kilobyte', 999.999, 0],
		[1e6, 'megabyte', 1, 1],
		[1e7, 'megabyte', 10, 0],
		[999999999, 'megabyte', 999.999999, 0],
		[1e9, 'gigabyte', 1, 1],
		[25e9, 'gigabyte', 25, 0]
	]) {
		page.formats.length = 0;
		assert.equal(P.formatBytes(bytes), `${value} ${unit}`);
		assert.deepEqual(page.formats, [
			{
				locale: 'fr',
				options: {
					style: 'unit',
					unit,
					unitDisplay: 'short',
					maximumFractionDigits: digits
				},
				value
			}
		]);
	}
	assert.equal(P.formatBytes(2000, '-per-second'), '2 kilobyte-per-second');
});

test('an invalid count has no words', () => {
	for (const bytes of [-1, NaN, Infinity, '5', null, undefined])
		assert.equal(P.formatBytes(bytes), null, String(bytes));
});

test('a duration reads as hours, minutes or seconds', () => {
	for (const [seconds, text] of [
		[0.2, '1s'],
		[1.9, '1s'],
		[2, '2s'],
		[59.9, '59s'],
		[60, '1m 00s'],
		[69.9, '1m 09s'],
		[70, '1m 10s'],
		[3599, '59m 59s'],
		[3600, '1h 00m'],
		[4199, '1h 09m'],
		[4200, '1h 10m'],
		[7325, '2h 02m']
	])
		assert.equal(P.formatDuration(seconds), text, String(seconds));
	for (const seconds of [0, -5, NaN, Infinity, '5', null])
		assert.equal(P.formatDuration(seconds), null, String(seconds));
});

test('received bytes must be a count', () => {
	const meter = P.create();
	for (const done of [-1, NaN, Infinity, '5', null, undefined])
		assert.throws(() => meter.sample(done, 100, 0), {
			name: 'TypeError',
			message: 'TransferProgress: the received bytes must be a count'
		});
	assert.equal(meter.sample(0, 100, 0).percent, 0);
});

test('without a total there is a size but no percentage or time left', () => {
	const meter = P.create();
	for (const total of [null, undefined, 0, -5, Infinity, '100']) {
		assert.deepEqual(plain(meter.sample(2000, total, 0)), {
			percent: null,
			size: '2 kilobyte',
			speed: null,
			eta: null
		});
	}
	assert.deepEqual(plain(meter.sample(4000, null, 1000)), {
		percent: null,
		size: '4 kilobyte',
		speed: '2 kilobyte-per-second',
		eta: null
	});
});

test('an announced total is kept and caps the bytes shown', () => {
	const meter = P.create();
	assert.deepEqual(plain(meter.sample(999, 3000, 0)), {
		percent: 33,
		size: '0.999 kilobyte / 3 kilobyte',
		speed: null,
		eta: null
	});
	for (const total of [null, 0, -1, Infinity, '9'])
		assert.equal(meter.sample(1500, total, 0).percent, 50, String(total));
	assert.equal(meter.sample(5000, null, 0).size, '3 kilobyte / 3 kilobyte');
	assert.equal(meter.sample(5000, null, 0).percent, 100);
});

test('a late frame never lowers the bytes shown', () => {
	const meter = P.create();
	meter.sample(5000, null, 0);
	assert.equal(meter.sample(1000, null, 0).size, '5 kilobyte');
});

test('speed and time left start after one second', () => {
	const meter = P.create();
	meter.sample(1000, 100000, 0);
	const early = meter.sample(3000, null, 999);
	assert.equal(early.speed, null);
	assert.equal(early.eta, null);
	const ready = meter.sample(3000, null, 1000);
	assert.equal(ready.speed, '2 kilobyte-per-second');
	assert.equal(ready.eta, '48s');
});

test('a stalled transfer has a zero speed and no time left', () => {
	const meter = P.create();
	meter.sample(1000, 2000, 0);
	const stalled = meter.sample(1000, null, 2000);
	assert.equal(stalled.speed, '0 kilobyte-per-second');
	assert.equal(stalled.eta, null);
});

test('the speed is measured from the last sample at least five seconds old', () => {
	const speedAt = (time) => {
		const meter = P.create();
		meter.sample(0, null, 0);
		meter.sample(100000, null, 1000);
		return meter.sample(110000, null, time).speed;
	};
	// Just under the window, the first sample still counts.
	assert.equal(speedAt(5999), `${(110000 * 1000) / 5999 / 1000} kilobyte-per-second`);
	// At the window, the speed starts from the second one.
	assert.equal(speedAt(6000), '2 kilobyte-per-second');
});

test('several expired samples leave the window at once', () => {
	const meter = P.create();
	meter.sample(0, null, 0);
	meter.sample(50000, null, 1000);
	meter.sample(90000, null, 2000);
	meter.sample(100000, null, 3000);
	assert.equal(meter.sample(108000, null, 8000).speed, '1.6 kilobyte-per-second');
});

test('without a time the clock is read', () => {
	const meter = P.create();
	meter.sample(0, null, NOW - 2000);
	assert.equal(meter.sample(4000, null).speed, '2 kilobyte-per-second');
});

let failed = 0;
for (const [name, fn] of tests) {
	try {
		fn();
		console.log(`ok - ${name}`);
	} catch (error) {
		failed += 1;
		console.error(`not ok - ${name}\n${error.stack}`);
	}
}
if (failed) {
	console.error(`FAIL test-mutation-transfer-progress-behaviour (${failed} of ${tests.length})`);
	process.exit(1);
}
console.log(`PASS test-mutation-transfer-progress-behaviour (${tests.length} tests)`);
