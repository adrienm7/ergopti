// tools/build/site/gen-metrics-web-recorder-timings.cjs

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
 *     node {tools.build}/site/gen-metrics-web-recorder-timings.cjs
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');
const toml = require('smol-toml');
const repoPaths = require('../../lib/repo-paths.cjs');
const { shared, sharedRel } = require('../../lib/paths.cjs');

// The source the drivers read, and the projection the recorder imports.
const SOURCE = shared('core', 'timing', 'data', 'constants.toml');
const SOURCE_REL = sharedRel('core', 'timing', 'data', 'constants.toml');
const OUT = repoPaths.abs('metrics', '_generated', 'web', 'recorder_timings.js');
const OUT_REL = repoPaths.rel('metrics', '_generated', 'web', 'recorder_timings.js');
// The words-per-minute canon is a classic script of the app's pages; the package's
// modules read the same text with an export.
const WPM_SOURCE = repoPaths.abs('metrics', 'src', 'web', 'metrics_wpm.js');
const WPM_OUT = repoPaths.abs('metrics', '_generated', 'web', 'wpm.js');
const WPM_BANNER = /^[\s\S]*?\n \*\/\n/;
/** This generator, as the header of its output names it. */
const SCRIPT = repoPaths.rel('tools.build', 'site', path.basename(__filename));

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

/** The header of an output. */
function header(out, source) {
	return (
		`// ${out}\n\n` +
		'// ==========================================\n' +
		'// AUTO-GENERATED — do not edit manually\n' +
		`// Source: ${source}\n` +
		`// Run: node ${SCRIPT}\n` +
		'// ==========================================\n\n'
	);
}

/**
 * Renders the words-per-minute canon as an ES module.
 * @returns {string} The module, LF terminated.
 * @throws {Error} When the script defines no METRICS_WPM.
 */
function renderWpm() {
	const code = fs.readFileSync(WPM_SOURCE, 'utf8').replace(WPM_BANNER, '').trim();
	if (!code.includes('var METRICS_WPM = ')) throw new Error(`${WPM_SOURCE} defines no METRICS_WPM`);
	const rel = (file) => repoPaths.rel('metrics', path.relative(repoPaths.abs('metrics'), file));
	const posix = (file) => rel(file).split(path.sep).join('/');
	return `${header(posix(WPM_OUT), posix(WPM_SOURCE))}${code}\n\nexport { METRICS_WPM };\n`;
}

/**
 * Renders the module text.
 * @param {Record<string, number>} timings - From collect().
 * @returns {string} The module, LF terminated.
 */
function render(timings) {
	const lines = KEYS.map((key) => `\t${key}: ${timings[key]}`).join(',\n');
	return (
		header(OUT_REL, `${SOURCE_REL} [keystats]`) +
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
	fs.writeFileSync(WPM_OUT, renderWpm(), 'utf8');
	console.log(`[gen] ${KEYS.length} recorder timing(s) → ${OUT_REL}`);
}
