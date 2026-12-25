// tools/test/test-ui-pages-behaviour.cjs

/**
 * ==============================================================================
 * MODULE: UI Pages Behaviour
 * DESCRIPTION:
 * The behaviour tests of the shared pages, page scripts and page strings,
 * every file of the ui-pages folder.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');
const { runFolder } = require('./support/run-test-folder.cjs');

runFolder(path.join(__dirname, 'ui-pages'));
