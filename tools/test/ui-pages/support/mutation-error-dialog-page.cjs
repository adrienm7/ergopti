// tools/test/ui-pages/support/mutation-error-dialog-page.cjs

/**
 * ==============================================================================
 * MODULE: Mutation Harness Of The Error Window Page
 * DESCRIPTION:
 * Loads the error window over the shared mutation DOM, with translations that
 * show their placeholders' values.
 * ==============================================================================
 */

'use strict';

const { loadScript } = require('./mutation-layout-manager-page.cjs');

const STRINGS = {
	'common.loading': 'Loading',
	'error_dialog.heading': 'Heading',
	'error_dialog.intro': 'Intro',
	'error_dialog.logged_in': 'logged in %s',
	'error_dialog.open_log': 'Open the log',
	'error_dialog.more': '%s more',
	'error_dialog.disable_hint': 'turn off: %s > %s',
	'menu.debug.title': 'Debug',
	'menu.debug.show_error_dialog': 'Show errors',
	'healthcheck.status.missing': 'missing',
	'healthcheck.status.failed': 'failed',
	'healthcheck.status.copied': 'copied',
	'notify.report_bug_body': 'reported'
};

/**
 * Loads the page.
 * @param {object} [globals] More globals, set before the script runs.
 * @returns {object} loadScript()'s result.
 */
function loadErrorDialog(globals = {}) {
	return loadScript('error_dialog', {
		bridge: 'error_dialog',
		globals: { _i18n_strings: STRINGS, ...globals }
	});
}

module.exports = { STRINGS, loadErrorDialog };
