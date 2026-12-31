// tools/test/test-tools-behaviour.cjs

/**
 * ==============================================================================
 * MODULE: Node Tools Behaviour Suite
 * DESCRIPTION:
 * Runs the behavioural test files of the build, release, developer, site,
 * benchmark and diagnostics scripts under Node's test runner, so the gates run
 * them.
 * ==============================================================================
 */

'use strict';

const { runFolders } = require('./lib/behaviour-folders.cjs');
const repoPaths = require('../lib/repo-paths.cjs');

runFolders([
	{ glob: `${repoPaths.rel('tools.test')}/mutation/tools/**/*.test.{js,cjs}`, atLeast: 150 }
]);
