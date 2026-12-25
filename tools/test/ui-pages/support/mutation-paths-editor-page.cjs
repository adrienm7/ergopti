// tools/test/ui-pages/support/mutation-paths-editor-page.cjs

/**
 * ==============================================================================
 * MODULE: Mutation Harness Of The Folder Editor
 * DESCRIPTION:
 * Loads the folder editor over the shared mutation DOM, optionally without
 * some of its elements.
 * ==============================================================================
 */

'use strict';

const { loadScript, makeDocument } = require('./mutation-layout-manager-page.cjs');

/**
 * Loads the page.
 * @param {string[]} [missing] Ids the document does not have.
 * @returns {object} loadScript()'s result.
 */
function loadPathsEditor(missing = []) {
	const document = makeDocument('paths_editor');
	// The listeners are wired at load, so the elements leave only after it.
	const page = loadScript('paths_editor', { bridge: 'hsPaths', document });
	for (const id of missing) document.byId.delete(id);
	return page;
}

module.exports = { loadPathsEditor };
