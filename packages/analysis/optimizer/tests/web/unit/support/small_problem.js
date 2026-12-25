// packages/analysis/optimizer/tests/web/unit/support/small_problem.js

/**
 * ==============================================================================
 * MODULE: Small Problems
 * DESCRIPTION:
 * Layouts of a few keys for the optimizer's tests, on the page's real engine,
 * small enough to follow every arrangement by hand.
 * ==============================================================================
 */

'use strict';

const { openPage } = require('./optimizer_page.js');

const { E, O, clock } = openPage({ mount: false });

/** A layout of a few keys: code → its base character (Shift gives its capital). */
const layout = (keys, extra) => ({
	id: 'small',
	rows: Object.fromEntries(
		Object.entries(keys).map(([code, char]) => [code, [char, char.toUpperCase(), null, null]])
	),
	...extra
});

/** The base characters of a layout, key by key. */
const typed = ({ rows }) =>
	Object.fromEntries(Object.entries(rows).map(([code, row]) => [code, row[0]]));

/** The unit whose base character is `char`. */
const unitOf = (p, char) => p.units.findIndex((unit) => unit.cells[0] === char);

/** An arrangement once the units of two characters have traded places. */
function traded(p, assignment, a, b) {
	const out = assignment.slice();
	const [ua, ub] = [unitOf(p, a), unitOf(p, b)];
	out[assignment.indexOf(ua)] = ub;
	out[assignment.indexOf(ub)] = ua;
	return out;
}

module.exports = { E, O, clock, layout, traded, typed, unitOf };
