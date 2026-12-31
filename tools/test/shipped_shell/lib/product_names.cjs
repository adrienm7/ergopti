// tools/test/shipped_shell/lib/product_names.cjs

/**
 * ==============================================================================
 * MODULE: Product Names
 * DESCRIPTION:
 * The names the shipped scripts write, from the one manifest that defines them.
 * ==============================================================================
 */

'use strict';

const products = require('../../../lib/product/products.cjs');

/** The command, the service and the folders of the application. */
const SLUG = products.name('app', 'slug');
/** What the user reads, and the program of the macOS bundle. */
const DISPLAY = products.name('app', 'display');
const REVERSE_DNS = products.manifest.reverse_dns.current;
/** The layout with its extra signs: what the user reads, and its option. */
const LAYOUT_PLUS = products.name('layout', 'display_plus');
const PLUS = `${products.name('layout', 'slug')}_plus`;

module.exports = { DISPLAY, LAYOUT_PLUS, PLUS, REVERSE_DNS, SLUG };
