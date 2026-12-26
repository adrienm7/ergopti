// packages/features/ergotype-engine/src/node/index.js

/**
 * ==============================================================================
 * MODULE: @ergopti/ergotype-engine
 * DESCRIPTION:
 * The public entry of the typing trainer's engine for Node (tests, tools):
 * the five classic scripts of engine/ (keys, drills, session, stats, board)
 * that the trainer's page loads with <script> tags, read here into one
 * context and returned as one object.
 *
 * FEATURES & RATIONALE:
 * 1. One copy of each script: the page and Node run the same files; the page
 *    reads them from the Lab tree's mount (manifest/paths.json mounts).
 * 2. Dependencies are passed in, never read here: the « Essayer » typist
 *    (LAYOUT_TRY_TYPING) for keys, the metrics engine's words per minute
 *    (METRICS_WPM) for stats.
 * 3. Fail fast: a script that defines no global throws at load.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

/** The engine's scripts, in load order, and the global each defines. */
const SCRIPTS = Object.freeze({
	keys: 'TYPING_TRAINER_KEYS',
	drills: 'TYPING_TRAINER_DRILLS',
	session: 'TYPING_TRAINER_SESSION',
	stats: 'TYPING_TRAINER_STATS',
	board: 'TYPING_TRAINER_BOARD'
});

/** The folder of the engine's scripts. */
const ENGINE_DIR = path.join(__dirname, '..', 'common', 'engine');

/**
 * Loads the engine's scripts into a fresh context.
 * @returns {{keys: object, drills: object, session: object, stats: object, board: object}}
 */
function load() {
	const context = vm.createContext({});
	const out = {};
	for (const [name, global] of Object.entries(SCRIPTS)) {
		const file = path.join(ENGINE_DIR, `${name}.js`);
		vm.runInContext(fs.readFileSync(file, 'utf8'), context, { filename: file });
		const value = vm.runInContext(`typeof ${global} === 'object' ? ${global} : null`, context);
		if (!value) throw new Error(`ergotype-engine: ${name}.js defines no ${global}`);
		out[name] = value;
	}
	return Object.freeze(out);
}

module.exports = Object.freeze({ ENGINE_DIR, SCRIPTS, load });
