// tools/build/gen-metrics-web-recorder-timings.cjs

/**
 * ==============================================================================
 * MODULE: Web Recorder Timings Generator
 * DESCRIPTION:
 * Writes {packages}/services/metrics/_generated/web/recorder_timings.js: the
 * [keystats] timings of _shared/core/timing/data/constants.toml that the web
 * typing recorder (recorder.js) reads, as an ES module a browser
 * imports. A page cannot read TOML cheaply, and copying the values into the
 * recorder would let the web simulation drift from the drivers.
 *
 * USAGE:
 *     node {tools.build}/gen-metrics-web-recorder-timings.cjs
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');
const toml = require('smol-toml');
const repoPaths = require('../lib/repo-paths.cjs');
const { shared, sharedRel } = require('../lib/paths.cjs');

// The source the drivers read, and the projection the recorder imports.
const SOURCE = shared('core', 'timing', 'data', 'constants.toml');
const SOURCE_REL = sharedRel('core', 'timing', 'data', 'constants.toml');
const OUT = repoPaths.abs('metrics', '_generated', 'web', 'recorder_timings.js');
const OUT_REL = repoPaths.rel('metrics', '_generated', 'web', 'recorder_timings.js');
/** This generator, as the header of its output names it. */
const SCRIPT = repoPaths.rel('tools.build', path.basename(__filename));

// The [keystats] keys of the recorder (recorder.js REQUIRED_TIMINGS).
const KEYS = Object.freeze([
	'wpm_window_ms',
	'wpm_min_duration_ms',
	'wpm_idle_reset_ms',
	'micro_idle_timeout_ms',
	'session_timeout_ms',
	'max_keystroke_delay_ms'
]);

/**
 * Reads the recorder's timings from the shared canon.
 * @param {string} [text] - The TOML text; the shared file when absent.
 * @returns {Record<string, number>} key → milliseconds, in KEYS order.
 * @throws {Error} When a key is missing or not a positive number.
 */
function collect(text) {
	const table = toml.parse(text ?? fs.readFileSync(SOURCE, 'utf8')).keystats;
	if (!table || typeof table !== 'object') throw new Error(`${SOURCE_REL} has no [keystats] table`);
	const out = {};
	for (const key of KEYS) {
		const value = table[key];
		if (typeof value !== 'number' || !(value > 0))
			throw new Error(`${SOURCE_REL} [keystats] ${key} must be a positive number`);
		out[key] = value;
	}
	return out;
}

/**
 * Renders the module text.
 * @param {Record<string, number>} timings - From collect().
 * @returns {string} The module, LF terminated.
 */
function render(timings) {
	const lines = KEYS.map((key) => `\t${key}: ${timings[key]}`).join(',\n');
	return (
		`// ${OUT_REL}\n\n` +
		'// ==========================================\n' +
		'// AUTO-GENERATED — do not edit manually\n' +
		`// Source: ${SOURCE_REL} [keystats]\n` +
		`// Run: node ${SCRIPT}\n` +
		'// ==========================================\n\n' +
		'// The typing timings the web recorder shares with the drivers, in milliseconds.\n' +
		'export const RECORDER_TIMINGS = Object.freeze({\n' +
		lines +
		'\n});\n'
	);
}

module.exports = { KEYS, OUT, collect, render };

if (require.main === module) {
	fs.mkdirSync(path.dirname(OUT), { recursive: true });
	fs.writeFileSync(OUT, render(collect()), 'utf8');
	console.log(`[gen] ${KEYS.length} recorder timing(s) → ${OUT_REL}`);
}
