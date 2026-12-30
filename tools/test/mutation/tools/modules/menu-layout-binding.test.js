// tools/test/mutation/tools/modules/menu-layout-binding.test.js

/**
 * ==============================================================================
 * MODULE: Native Layout Row Reader Tests
 * DESCRIPTION:
 * The refusals of menu-native-layout-binding.cjs ({tools.lib}/menu) for a second
 * owner declared beside the committed one, and for a block outside every loop.
 *
 * ROOT CAUSE ENCODED:
 * `local layout_native_choice` without a value reads like nothing, yet every
 * later call of that name in its scope reaches nil and no longer the owner.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import Layout from '../../../../lib/menu/menu-native-layout-binding.cjs';
import { driverFile, edited, MENU, refusesEach } from '../lib/driver-owners.js';

const SECTION = 'layout_native_record_choice';
const SOURCE = driverFile('ergoptia.macos', 'layouts/ui/menu/keyboard_layout.lua');
const BUILD = 'function M.build(ctx)';
const OWNER = 'local function layout_declared_row(section, commands, getters, children)';
const reader = (ownership) => (source) =>
	Layout.nativeLayoutTemplatePublication(source, SECTION, MENU[SECTION], ownership);

test('a second declaration of an owner is refused, inside the build and beside it', () => {
	const HIDDEN = ['layout_declared_row', 'layout_native_choice'];
	refusesEach(
		reader(),
		SOURCE,
		HIDDEN.map((name) => [`${name} hidden in the build`, BUILD, `${BUILD}\nlocal ${name}`])
	);
	refusesEach(
		reader('behavior'),
		SOURCE,
		HIDDEN.map((name) => [`${name} declared before`, OWNER, `local ${name}\n${OWNER}`])
	);
});

test('a block of its own is counted, whether it is closed or not', () => {
	const read = reader('behavior');
	assert.equal(read(edited(SOURCE, OWNER, `do local other = 1 end\n${OWNER}`)), true);
	assert.equal(read(edited(SOURCE, OWNER, `do local other = 1\n${OWNER}`)), false);
});

test('a row is owned only with the fields its kind may carry', () => {
	const [row] = MENU[SECTION];
	const owned = (own, ownership) =>
		Layout.nativeLayoutRowOwnership(
			SOURCE,
			'.lua',
			'hs',
			SECTION,
			own,
			[own],
			() => 'Name %s',
			ownership
		);
	assert.equal(owned(row, 'behavior'), true);
	const { checked_when: checked, ...unchecked } = row;
	assert.ok(checked.length && row.disabled_when.length);
	assert.equal(owned({ ...unchecked, type: 'command' }, 'behavior'), false, 'a grayed command');
	const label = { type: 'label', id: row.id, platforms: ['hs'], unavailable: 'hide' };
	assert.equal(owned({ ...label, i18n: 'menu.name' }, 'inert'), false, 'no inert row remains');
	assert.equal(owned({ ...label, checked_when: checked }, 'inert'), false, 'a checked label');
});
