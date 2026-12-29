// tools/test/mutation/tools/maintainer-live/lib/layout-ids.cjs

/**
 * ==============================================================================
 * MODULE: Built-In Layout Ids Of The Live Checks
 * DESCRIPTION:
 * The registry ids of the two layouts the drivers build in, found by the names
 * the products manifest gives the layout and its plus variant.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const products = require('../../../../../lib/product/products.cjs');
const repoPaths = require('../../../../../lib/repo-paths.cjs');

const { layouts } = JSON.parse(
	fs.readFileSync(repoPaths.abs('layouts.registry', 'index.json'), 'utf8')
);

/** The registry id of the layout the manifest names through `field`. */
function idOf(field) {
	const name = products.name('layout', field);
	const entry = layouts.find((layout) => layout.name === name);
	if (!entry) throw new Error(`No registry layout is named ${name}.`);
	return entry.id;
}

module.exports = Object.freeze({ ERGOPTI_ID: idOf('display'), PLUS_ID: idOf('display_plus') });
