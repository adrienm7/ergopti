// tools/lib/text/locale-set.cjs

/**
 * ==============================================================================
 * MODULE: Shipped Locale Set
 * DESCRIPTION:
 * The shipped locales, read from their one declaration (`locale_order.json`),
 * for the generators and the tests that must cover every one of them.
 *
 * FEATURES & RATIONALE:
 * 1. A generator or a test compares with this count instead of a literal that
 *    each new language would break.
 * 2. test-locale-catalogue-complete.cjs proves the locale files match the list.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const repoPaths = require('../repo-paths.cjs');

const ORDER_FILE = repoPaths.abs('i18n', 'data', 'locale_order.json');
const order = JSON.parse(fs.readFileSync(ORDER_FILE, 'utf8')).order;
if (!Array.isArray(order) || order.length === 0 || new Set(order).size !== order.length)
	throw new Error('locale_order.json must list each shipped locale once');

module.exports = { LOCALE_CODES: Object.freeze([...order]), LOCALE_COUNT: order.length };
