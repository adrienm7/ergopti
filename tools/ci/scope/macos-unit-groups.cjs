// tools/ci/scope/macos-unit-groups.cjs
'use strict';

/** Names the Lua module groups of the macOS suite, each of which is one cell of the lane. */
const assert = require('node:assert/strict');
const fs = require('node:fs');
const repoPaths = require('../../lib/repo-paths.cjs');

const MODULE_GROUPS = repoPaths.abs('ergoptia.macos', 'tests/support/module_groups.lua');
let unitGroupNames;
// The module group the Integration stage runs instead of a Unit cell.
const INTEGRATION_GROUP = 'integration';

/**
 * The Lua runner's domain groups, in order, read from their one owner
 * (run.lua --module=<group>). Each names one Unit cell, except the integration
 * group, which the Integration cell runs; the groups partition the suite, so
 * the Unit cells and the Integration cell together run every test module once.
 */
function unitGroups() {
	if (unitGroupNames) return unitGroupNames.slice();
	const source = fs.readFileSync(MODULE_GROUPS, 'utf8').replace(/\r\n/g, '\n');
	const table = /^M\.GROUPS = \{\n([\s\S]*?)\n\}\n/m.exec(source);
	assert.ok(table, 'module_groups.lua must declare M.GROUPS');
	const entries = table[1].split('\n').filter((line) => /^\t\{ name = /.test(line));
	const names = entries.map(
		(line) => /^\t\{ name = "([a-z][a-z0-9_]*)", prefixes = /.exec(line)?.[1]
	);
	// The integration group alone would leave the lane without a Unit cell.
	assert.ok(names.length > 1, 'module_groups.lua declares no Unit group');
	assert.ok(names.every(Boolean), 'Every module group needs a one-line literal name');
	assert.equal(new Set(names).size, names.length, 'Duplicate module group');
	assert.match(
		entries[entries.length - 1],
		/prefixes = \{\} \},?$/,
		'The last group must be the catch-all'
	);
	assert.equal(names[0], INTEGRATION_GROUP, 'The integration group must claim its files first');
	unitGroupNames = names.slice(1);
	return unitGroupNames.slice();
}

module.exports = { INTEGRATION_GROUP, unitGroups };
