// tools/test/ui-pages/support/mutation-ui-script.cjs

/**
 * ==============================================================================
 * MODULE: Shared Window Script Loader
 * DESCRIPTION:
 * Runs one script of _shared/ui that publishes on window, with the active mutant
 * carried into its context.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { shared } = require('../../../lib/paths.cjs');
const { withMutant } = require('../../support/mutant-sandbox.cjs');

/**
 * @param {string} file A script of _shared/ui.
 * @returns {object} The window after the script ran.
 */
function loadWindowScript(file) {
	const filename = path.join(shared('ui'), file);
	const sandbox = withMutant({ window: {} });
	vm.runInContext(fs.readFileSync(filename, 'utf8'), vm.createContext(sandbox), { filename });
	return sandbox.window;
}

module.exports = { loadWindowScript };
