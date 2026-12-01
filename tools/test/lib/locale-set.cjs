// tools/test/lib/locale-set.cjs
'use strict';

/**
 * The shipped locale set, read from its one declaration (`locale_order.json`).
 * Tests that prove every locale is covered compare with this count instead of
 * a literal that must be edited, with its message, each time a language joins.
 * `test-locale-catalogue-complete.cjs` proves the file set matches this list.
 */
const fs = require('node:fs');
const path = require('node:path');

const ORDER_FILE = path.join(
	__dirname,
	'../../../static/ergopti_plus/_shared/core/i18n/data/locale_order.json'
);
const order = JSON.parse(fs.readFileSync(ORDER_FILE, 'utf8')).order;
if (!Array.isArray(order) || order.length === 0 || new Set(order).size !== order.length)
	throw new Error('locale_order.json must list each shipped locale once');

module.exports = { LOCALE_CODES: Object.freeze([...order]), LOCALE_COUNT: order.length };
