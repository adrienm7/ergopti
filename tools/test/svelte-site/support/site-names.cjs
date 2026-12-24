// tools/test/svelte-site/support/site-names.cjs

/**
 * ==============================================================================
 * MODULE: Site Names For Tests
 * DESCRIPTION:
 * The product names the site's tests meet in pages, addresses and stored keys,
 * read from the products manifest so a rename needs no edit of a test.
 * ==============================================================================
 */

'use strict';

const { manifest, name } = require('../../../lib/products.cjs');

// The site kept its browser keys and its drivers' folder under the former names.
const former = manifest.products.app.former.find((entry) => !entry.folder_only);
if (!former) throw new Error('The products manifest holds no former application name.');

module.exports = Object.freeze({
	/** The application's address on the site, also its folder under the routes. */
	APP_ROUTE: name('app', 'route'),
	/** The name of the application's package. */
	APP_PACKAGE: name('app', 'cask'),
	FORMER_SLUG: former.slug,
	FORMER_FOLDER: former.folder,
	LAB_NAME: name('lab', 'display')
});
