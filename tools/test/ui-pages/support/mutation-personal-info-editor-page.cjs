// tools/test/ui-pages/support/mutation-personal-info-editor-page.cjs

/**
 * ==============================================================================
 * MODULE: Mutation Harness Of The Personal Information Editor
 * DESCRIPTION:
 * Loads the editor over the shared mutation DOM.
 * ==============================================================================
 */

'use strict';

const { loadScript } = require('./mutation-layout-manager-page.cjs');

/**
 * Loads the page.
 * @param {object} [globals] More globals, set before the script runs.
 * @returns {object} loadScript()'s result.
 */
function loadPersonalInfoEditor(globals = {}) {
	return loadScript('personal_info_editor', { bridge: 'hsPersonalInfo', globals });
}

module.exports = { loadPersonalInfoEditor };
