// tests/durations.test.cjs

/**
 * ==============================================================================
 * MODULE: Durations And Lots Tests
 * DESCRIPTION:
 * Holds what the journals say of the time of a check, and how lots are cut by it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { test } = require('node:test');
const { durationsIn, durationsText, lotsOf } = require('../src/durations.cjs');
const { temporaryFolder } = require('./helpers/temporary_folder.cjs');

test('a check takes the longest time it needed to pass, to the tenth of a second', (t) => {
	const root = temporaryFolder(t, 'durations');
	const row = (check_id, duration_ms, more) =>
		JSON.stringify({ type: 'result', status: 'PASS', check_id, duration_ms, ...more });
	const journal = (folder, name, ...rows) => {
		fs.mkdirSync(path.join(root, folder), { recursive: true });
		fs.writeFileSync(path.join(root, folder, name), `${rows.join('\n')}\n`);
	};
	journal('a/deep', 'timings.ndjson', row('slow', 9000), row('short', 10), row('half', 460));
	journal('b', 'timings.ndjson', row('slow', 12340), row('half', 0.5));
	journal('b', 'other.ndjson', row('slow', 99000));
	journal('c', 'timings.ndjson', row('none', 0.9), row('slow', 7000));
	journal('d', 'timings.ndjson', row('red', 5, { status: 'FAIL' }), row('x', 5, { type: 'start' }));
	const folders = ['a', 'b', 'c', 'd'].map((folder) => path.join(root, folder));
	assert.deepEqual(durationsIn(folders), { slow: 12.3, short: 0.1, half: 0.5, none: 0.1 });
	assert.deepEqual(durationsIn([]), {});
});

test('the file has one check a line, by name', () => {
	assert.equal(durationsText({ b: 2, a: 0.1, c: 1 }), '{\n\t"a": 0.1,\n\t"b": 2,\n\t"c": 1\n}\n');
});

test('the longest goes first to the emptiest lot, whatever the order given', () => {
	const checks = Object.entries({ a: 0.1, b: 0.2, c: 5, d: 3, e: 3, f: 0.1 }).map(
		([id, seconds]) => ({ id, seconds })
	);
	const lots = [
		{ seconds: 5.4, ids: ['c', 'b', 'a', 'f'] },
		{ seconds: 6, ids: ['d', 'e'] }
	];
	assert.deepEqual(lotsOf(checks, 2), lotsOf([...checks].reverse(), 2));
	assert.deepEqual(lotsOf(checks, 2), lots);
	assert.deepEqual(lotsOf([], 1), [{ seconds: 0, ids: [] }]);
});
