// tools/test/test-mutation-shared-data-s-pac-clock.cjs

/**
 * ==============================================================================
 * MODULE: PAC Calendar Readings at the Edges
 * DESCRIPTION:
 * timeRange reads the seconds of the asked time zone, and dateRange tells a
 * year from a day of the month at the first year it accepts.
 *
 * FEATURES & RATIONALE:
 * 1. Monrovia ran 44 min 30 s behind GMT until 1972: the only way local and GMT
 *    seconds differ is a zone whose offset has seconds.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');

const { loadPac } = require('./lib/mutation-shared-data-pac.cjs');

const { pac, at } = loadPac();
// Set after the sandbox, which fixes its own zone when loaded.
process.env.TZ = 'Africa/Monrovia';

// 10:30:15 GMT is 09:45:45 locally.
at('1971-06-01T10:30:15Z');
assert.equal(new Date(Date.parse('1971-06-01T10:30:15Z')).getSeconds(), 45, 'the zone applies');
assert.equal(pac.timeRange(9, 45, 45, 9, 45, 45), true, 'local seconds');
assert.equal(pac.timeRange(9, 45, 15, 9, 45, 15), false);
assert.equal(pac.timeRange(10, 30, 15, 10, 30, 15, 'GMT'), true, 'GMT seconds');
assert.equal(pac.timeRange(10, 30, 45, 10, 30, 45, 'GMT'), false);

// From 32 up a number is a year.
at('0032-06-15T12:00:00Z');
assert.equal(pac.dateRange(32, 32, 'GMT'), true);
assert.equal(pac.dateRange(32, 'GMT'), true);

console.log('PASS PAC calendar readings at the edges');
