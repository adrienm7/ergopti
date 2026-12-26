// tools/test/lib/manifest-fixture.cjs

/**
 * ==============================================================================
 * MODULE: Manifest Fixture Dependencies
 * DESCRIPTION:
 * The files every module that reads manifest/paths.json or
 * manifest/products.json needs at run time: the two manifests and their two
 * resolvers. A test that copies production modules into a scratch tree spreads
 * MANIFEST_DEPENDENCIES into its copy list, so a module that starts reading the
 * manifests (`require('#paths')` or the shared-tree helper) cannot break the fixture,
 * and a resolver that gains a dependency is added here once.
 * ==============================================================================
 */

'use strict';

const repoPaths = require('../../lib/repo-paths.cjs');
const products = require('../../lib/product/products.cjs');

/** Repository-relative files a manifest reader needs beside it. */
const MANIFEST_DEPENDENCIES = Object.freeze([
	repoPaths.MANIFEST_REL,
	products.MANIFEST_REL,
	repoPaths.rel('tools.lib', 'repo-paths.cjs'),
	repoPaths.rel('tools.lib', 'product/products.cjs')
]);

module.exports = { MANIFEST_DEPENDENCIES };
