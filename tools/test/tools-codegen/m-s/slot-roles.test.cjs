// tools/test/tools-codegen/m-s/slot-roles.test.cjs

/**
 * ==============================================================================
 * MODULE: Slot Role Table Generator Tests
 * DESCRIPTION:
 * Runs a copy of codegen-slot-roles.cjs on a fixture slot grammar: the table
 * the Lua drivers load, the Windows projection with its own keys and labels,
 * and every grammar the generator refuses before writing.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { makeTree, loadLua } = require('../helpers/script-tree-site.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/actions/codegen-slot-roles.cjs`;
const SHARED = repoPath('{ergoptia.shared}');
const ROLES = `${SHARED}/shortcuts/data/actions/slot_roles.json`;
const CHORDS = `${SHARED}/shortcuts/data/actions/modifier_chords.json`;
const LUA = `${repoPath('{shortcuts}')}/_generated/common/slot_roles_data.lua`;
const AHK = `${repoPath('{ergoptia.windows}')}/_generated/slot_roles.ahk`;

// ==========================
// ==========================
// ======= 1/ Fixture =======
// ==========================
// ==========================

function fixture() {
	return {
		roles: {
			modifier_order: ['command', 'alt', 'shift'],
			roles: {
				command: { windows: 'ctrl', macos: 'cmd', linux: 'ctrl' },
				alt: { windows: null, macos: 'opt', linux: 'alt', absent_reason: 'taken `by` "AltGr"' },
				shift: { windows: 'shift', macos: 'shift', linux: null, absent_reason: 'no shift' }
			},
			families: { windows: [['command'], ['command', 'shift']], macos: [['command', 'alt']] },
			extra_keys: {
				windows: [{ id: 'menu', label: 'Menu "key"', chord_key: 'AppsKey' }],
				linux: [{ id: 'sysrq', label: 'SysRq', chord_key: 'Print' }]
			}
		},
		chords: {
			platforms: {
				windows: {
					modifiers: [
						{ id: 'shift', label: 'Maj' },
						{ id: 'ctrl', label: 'Ctrl`' }
					]
				}
			},
			keys: [
				{ id: 'a', label: 'A' },
				{ id: 'enter', label: 'Entrée', chord_key: 'Return' }
			]
		}
	};
}

function tree(t, edit = () => {}) {
	const f = fixture();
	edit(f);
	const repo = makeTree(
		t,
		[SCRIPT, `${repoPath('{tools.lib}')}/repo-paths.cjs`, `${repoPath('{tools.lib}')}/paths.cjs`],
		{
			[ROLES]: f.roles,
			[CHORDS]: f.chords
		}
	);
	for (const file of [LUA, AHK]) fs.mkdirSync(path.dirname(repo.at(file)), { recursive: true });
	return repo;
}

function generate(t, edit) {
	const repo = tree(t, edit);
	repo.ok(SCRIPT);
	return repo;
}

// ==============================
// ==============================
// ======= 2/ Projections =======
// ==============================
// ==============================

test('the Lua table holds roles, reasons, families and extra keys', (t) => {
	assert.deepEqual(loadLua(generate(t).at(LUA)), {
		modifier_order: ['command', 'alt', 'shift'],
		roles: {
			command: { windows: 'ctrl', macos: 'cmd', linux: 'ctrl' },
			alt: { macos: 'opt', linux: 'alt' },
			shift: { windows: 'shift', macos: 'shift' }
		},
		absent_reason: { alt: 'taken `by` "AltGr"', shift: 'no shift' },
		families: [
			{ driver: 'windows', prefix: 'command_', roles: ['command'] },
			{ driver: 'windows', prefix: 'command_shift_', roles: ['command', 'shift'] },
			{ driver: 'macos', prefix: 'command_alt_', roles: ['command', 'alt'] }
		],
		extra_keys: [
			{ driver: 'windows', id: 'menu', label: 'Menu "key"', chord_key: 'AppsKey' },
			{ driver: 'linux', id: 'sysrq', label: 'SysRq', chord_key: 'Print' }
		]
	});
});

test('the Windows projection holds that driver only, escaped for AutoHotkey', (t) => {
	const ahk = generate(t).read(AHK);
	assert.equal(ahk.charCodeAt(0), 0xfeff);
	assert.equal(
		ahk.slice(ahk.indexOf('SlotRolesData() {')),
		[
			'SlotRolesData() {',
			'\tstatic Data := Map(',
			'\t\t"modifier_order", ["command", "alt", "shift"],',
			'\t\t"native", Map(',
			'\t\t\t"command", "ctrl",',
			'\t\t\t"shift", "shift"',
			'\t\t),',
			'\t\t"native_labels", Map(',
			'\t\t\t"ctrl", "Ctrl``",',
			'\t\t\t"shift", "Maj"',
			'\t\t),',
			'\t\t"absent_reason", Map(',
			'\t\t\t"alt", "taken ``by`` `"AltGr`""',
			'\t\t),',
			'\t\t"families", [',
			'\t\t\t["command"],',
			'\t\t\t["command", "shift"]',
			'\t\t],',
			'\t\t"keys", [',
			'\t\t\tMap("id", "a", "chord_key", "a", "label", "A"),',
			'\t\t\tMap("id", "enter", "chord_key", "Return", "label", "Entrée"),',
			'\t\t\tMap("id", "menu", "chord_key", "AppsKey", "label", "Menu `"key`"")',
			'\t\t]',
			'\t)',
			'\treturn Data',
			'}',
			''
		].join('\n')
	);
});

test('a driver without families or extra keys is valid', (t) => {
	const repo = generate(t, (f) => {
		delete f.roles.families.macos;
		delete f.roles.extra_keys.windows;
		delete f.roles.extra_keys.linux;
	});
	const lua = loadLua(repo.at(LUA));
	assert.deepEqual(
		lua.families.map((x) => x.driver),
		['windows', 'windows']
	);
	assert.deepEqual(lua.extra_keys, {});
	assert.ok(repo.read(AHK).includes('"label", "Entrée")\n\t\t]'));
});

// ===========================
// ===========================
// ======= 3/ Refusals =======
// ===========================
// ===========================

test('an incoherent grammar is refused and nothing is written', async (t) => {
	const cases = [
		['repeated role', (r) => r.modifier_order.push('alt'), /modifier_order repeats a role/],
		[
			'ordered role undefined',
			(r) => r.modifier_order.push('super'),
			/role "super" is in modifier_order but not in roles/
		],
		[
			'role without order',
			(r) => (r.roles.super = { windows: 'w', macos: 'm', linux: 'l' }),
			/roles holds a role missing from modifier_order/
		],
		...['windows', 'macos', 'linux'].map((driver) => [
			`silent on ${driver}`,
			(r) => delete r.roles.command[driver],
			new RegExp(`role "command" does not answer for ${driver}`)
		]),
		[
			'absent without reason',
			(r) => (r.roles.command.macos = null),
			/role "command" is absent on macos without an absent_reason/
		],
		[
			'family with unknown role',
			(r) => r.families.macos.push(['command', 'super']),
			/macos family names an unknown role/
		],
		[
			'family out of order',
			(r) => r.families.windows.push(['shift', 'command']),
			/windows family shift,command is misordered/
		],
		[
			'family repeating a role',
			(r) => r.families.windows.push(['command', 'command']),
			/windows family command,command is misordered/
		],
		[
			'family using an absent role',
			(r) => (r.families.linux = [['command', 'shift']]),
			/linux family uses shift, absent there/
		]
	];
	for (const [name, edit, pattern] of cases)
		await t.test(name, (st) => {
			const repo = tree(st, (f) => edit(f.roles));
			repo.refuses(SCRIPT, pattern);
			assert.equal(repo.exists(LUA), false);
			assert.equal(repo.exists(AHK), false);
		});
});
