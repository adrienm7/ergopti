// tools/test/shipped_shell/lib/linux_only.cjs

/**
 * ==============================================================================
 * MODULE: Linux Host Only
 * DESCRIPTION:
 * These cases plant links, rights and stand-ins, read /proc and lean on the GNU
 * tools, whichever system the script they run is written for. Elsewhere a test
 * says it did not run, and passes.
 * ==============================================================================
 */

'use strict';

const { reportNotExecuted } = require('../../lib/host-capabilities.cjs');

/**
 * Ends a test, saying why, on any system but Linux.
 * @param {string} label What the report calls the test.
 */
function linuxOnly(label) {
	if (process.platform === 'linux') return;
	reportNotExecuted(label, 'its cases need the GNU tools and /proc of Linux');
	process.exit(0);
}

module.exports = { linuxOnly };
