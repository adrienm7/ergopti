// tools/test/lib/installed-macos-engine.cjs

/**
 * ==============================================================================
 * MODULE: Installed macOS Engine Path
 * DESCRIPTION:
 * The executable of the engine embedded in the installed macOS application, as
 * the hosted native receipts name it.
 *
 * FEATURES & RATIONALE:
 * 1. One declaration: the application, its engine folder and its engine
 *    executable are read from identifiers.json, which names them in the build
 *    and in the diagnostics that write the receipts
 *    ({tools}/diagnostics/macos/launch/macos_engine.py).
 * ==============================================================================
 */

'use strict';

const repoPaths = require('../../lib/repo-paths.cjs');

const { app } = require(repoPaths.abs('ergoptia.shared', 'core/text/data/identifiers.json'));

module.exports = Object.freeze({
	INSTALLED_ENGINE: `/Applications/${app.bundle}/Contents/Frameworks/${app.engine_bundle}/Contents/MacOS/${app.engine_executable}`
});
