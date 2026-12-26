// tools/test/tools-codegen/m-s/slot-roles-absent.test.cjs

/**
 * ==============================================================================
 * MODULE: Slot Roles Codegen, Several Absent Roles
 * DESCRIPTION:
 * With two roles absent on Windows, the AutoHotkey reason map keeps one entry
 * per line, and the run is announced.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const { load } = require('../helpers/memory-sandbox.cjs');
const { shared } = require('../../../lib/paths.cjs');

const ROLES = shared('shortcuts', 'data', 'actions', 'slot_roles.json');

test('every role absent on Windows has its own reason entry', () => {
	const data = JSON.parse(fs.readFileSync(ROLES, 'utf8'));
	for (const name of ['zz_one', 'zz_two']) {
		data.modifier_order.push(name);
		data.roles[name] = { windows: null, macos: null, linux: null, absent_reason: `no ${name}` };
	}
	const run = load('actions/codegen-slot-roles.cjs', {
		main: true,
		files: { [ROLES]: JSON.stringify(data) }
	});
	const ahk = [...run.writes].find(([file]) => file.endsWith('.ahk'))[1];
	assert.match(ahk, /\t"zz_one", "no zz_one",\n\t+"zz_two", "no zz_two"\n/);
	assert.deepEqual(run.logs, ['[OK] Generated the neutral slot role table.']);
});
