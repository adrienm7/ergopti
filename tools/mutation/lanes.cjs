// tools/mutation/lanes.cjs

/**
 * ==============================================================================
 * MODULE: Mutation Lanes
 * DESCRIPTION:
 * Names, for each language the mutation command covers, what lists the mutants
 * of a file and what runs their tests. A new language adds its lines here.
 * ==============================================================================
 */

'use strict';

const { openCLane } = require('./c_lane.cjs');
const { listCMutants } = require('./c_mutants.cjs');
const { listGoMutants, openGoLane } = require('./go-lane.cjs');
const { openLuaLane } = require('./lua-lane.cjs');
const { listMutants } = require('./mutants.cjs');
const { openNodeLane } = require('./node-lane.cjs');
const { listNodeMutants } = require('./node-mutants.cjs');
const { openPowerShellLane } = require('./powershell_lane.cjs');
const { listPowerShellMutants } = require('./powershell_mutants.cjs');
const { openPythonLane } = require('./python-lane.cjs');
const { openShellLane } = require('./shell-lane.cjs');
const { listShellMutants } = require('./shell-mutants.cjs');

const LISTERS = {
	'.lua': (source) => listMutants(source, 'lua'),
	'.ahk': (source) => listMutants(source, 'ahk'),
	'.py': (source) => listMutants(source, 'python'),
	'.go': (_source, file) => listGoMutants(file),
	'.sh': listShellMutants,
	'.ps1': listPowerShellMutants,
	'.c': listCMutants,
	'.h': listCMutants,
	'.cjs': listNodeMutants,
	'.mjs': listNodeMutants,
	'.js': listNodeMutants
};
const OPENERS = {
	// Wine is asked for only by a module that mutates AutoHotkey.
	windows: (options) => require('./ahk-lane.cjs').openAhkLane(options),
	python: openPythonLane,
	go: openGoLane,
	node: openNodeLane,
	shell: openShellLane,
	powershell: openPowerShellLane,
	c: openCLane
};

/**
 * Opens the lane that runs one language's tests.
 * @param {{driver: string}} options The lane's name and what it needs.
 */
function openLane(options) {
	return (OPENERS[options.driver] || openLuaLane)(options);
}

module.exports = { LISTERS, openLane };
