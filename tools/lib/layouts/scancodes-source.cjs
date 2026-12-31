// tools/lib/layouts/scancodes-source.cjs

/**
 * ==============================================================================
 * MODULE: Scan Codes Script
 * DESCRIPTION:
 * Writes the script that holds the key of each scan code, beside the data of
 * the layout analysis (codegen-layout-analysis-data-js.cjs).
 * ==============================================================================
 */

'use strict';

/** The script's name. */
const SCANCODES_FILE = 'scancodes.js';

/**
 * The scan codes alone, for a page that reads a KLC without the analysis (the phone page of the Lab).
 * @param {object} data - buildData() output.
 * @param {string} folder - The analyzer's folder, from the repository root.
 * @returns {string} JS source with LF line ends and a final newline.
 */
function scancodesSource(data, folder) {
	return [
		`// ${folder}/_generated/${SCANCODES_FILE}`,
		'',
		'// ==========================================',
		'// AUTO-GENERATED — do not edit manually',
		'// Source: the physical keys of the shared layouts',
		'// Run: npm run codegen:layout-analysis-data:js',
		'// ==========================================',
		'',
		'// The key of each scan code, as LAYOUT_ANALYSIS_DATA.scancodes holds them.',
		'// eslint-disable-next-line no-unused-vars',
		`var LAYOUT_SCANCODES = ${JSON.stringify(data.scancodes)};`,
		''
	].join('\n');
}

module.exports = { SCANCODES_FILE, scancodesSource };
