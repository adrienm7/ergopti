// tools/test/test-ergotype-behaviour.cjs

/**
 * ==============================================================================
 * MODULE: Trainer And Shared Page Behaviour Suite
 * DESCRIPTION:
 * Runs the behavioural test files of the typing trainer (engine and page) and
 * of the diagnostics, versions and first-run pages under Node's test runner, so
 * the gates run them.
 * ==============================================================================
 */

'use strict';

const { runFolders } = require('./lib/behaviour-folders.cjs');
const repoPaths = require('../lib/repo-paths.cjs');

runFolders([
	{ glob: `${repoPaths.rel('ergotype.engine')}/tests/common/unit/*.mutation.test.js`, atLeast: 6 },
	{ glob: `${repoPaths.rel('ergotype')}/tests/web/unit/*.test.js`, atLeast: 7 },
	{ glob: `${repoPaths.rel('tools.test')}/mutation/*.test.js`, atLeast: 29 }
]);
