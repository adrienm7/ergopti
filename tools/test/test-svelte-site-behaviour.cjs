// tools/test/test-svelte-site-behaviour.cjs

/**
 * ==============================================================================
 * MODULE: Website And Film Behaviour
 * DESCRIPTION:
 * The behaviour tests of the website's components and logic and the promo film,
 * every file of the svelte-site folder.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');
const { runFolder } = require('./support/run-test-folder.cjs');

runFolder(path.join(__dirname, 'svelte-site'));
