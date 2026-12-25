// tools/test/ui-pages/support/mutation-config-cleanup-page.cjs

/**
 * ==============================================================================
 * MODULE: Mutation Harness Of The Configuration Cleanup Page
 * DESCRIPTION:
 * Loads the cleanup window over the shared mutation DOM, with translations
 * that show their placeholders' values.
 * ==============================================================================
 */

'use strict';

const { loadScript } = require('./mutation-layout-manager-page.cjs');

const STRINGS = {
	'common.loading': 'Loading',
	'config_cleanup.count': 'count={1}',
	'config_cleanup.changed': 'changed',
	'dialog.unused_keys.none': 'none in {1}',
	'dialog.unused_keys.done': 'removed {1} to {2}',
	'dialog.unused_keys.failed': 'failed: {1}',
	'reason.locked': 'file is locked'
};

/**
 * Loads the page.
 * @param {object} [globals] More globals, set before the script runs.
 * @returns {object} loadScript()'s result.
 */
function loadConfigCleanup(globals = {}) {
	return loadScript('config_cleanup', {
		bridge: 'config_cleanup_bridge',
		globals: { _i18n_strings: STRINGS, ...globals }
	});
}

module.exports = { STRINGS, loadConfigCleanup };
