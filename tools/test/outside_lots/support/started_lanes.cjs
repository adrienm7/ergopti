// tools/test/outside_lots/support/started_lanes.cjs

/**
 * ==============================================================================
 * MODULE: Started Lanes
 * DESCRIPTION:
 * Calls a lane with doubles for the programs it starts and for its two outputs, with
 * the environment and the folder of the case.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');
const { ROOT, repo } = require('./native_run_world.cjs');

const DRIVER = path.join(ROOT, repo('{ergoptia.linux}'));

const LUA_PATH = './?.lua;./?/init.lua;../common/?.lua;../common/?/init.lua;;';

const tool = (name) => require.resolve(`../../${name}.cjs`);

/** Calls a lane with doubles for its programs and its two outputs. */
function lane(name, answer, options = {}) {
	const world = { started: [], said: [], failed: [] };
	const status = require(tool(name)).run({
		platform: 'linux',
		spawn(command, args, given) {
			const phase = { command, args, options: given };
			world.started.push(phase);
			return answer(phase, world.started.length - 1);
		},
		log: (line) => world.said.push(line),
		error: (line) => world.failed.push(line),
		...options
	});
	return { status, ...world };
}

module.exports = { DRIVER, LUA_PATH, lane, tool };
