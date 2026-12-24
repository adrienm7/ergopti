// tools/test/test-editor-mutation-target.cjs

/**
 * ==============================================================================
 * MODULE: Layout Source Target Compiler Behaviour Tests
 * DESCRIPTION:
 * Drives LayoutTargetCompiler on small sources and checks which modifier gets
 * XKB's fifth level and the KLC Kana, Roya and Loya bits, why the others are
 * left out, and what each target is given. Expected key names are the evdev
 * keycodes, the bits and virtual keys those of kbd.h.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const vm = require('node:vm');
const { loadEditorPackage } = require('./lib/layout-editor-package.cjs');

loadEditorPackage();
const T = vm.runInThisContext('LayoutTargetCompiler');
const TABLES = vm.runInThisContext('LAYOUT_SOURCE_TABLES');

const layer = (id, required, keys = {}, more = {}) => ({
	id,
	required,
	optional: [],
	keys,
	...more
});
/** A source of the given layers above the two plain ones. */
function source(extra = [], more = {}) {
	return {
		format: 'ergopti-layout',
		version: 1,
		layout: { id: 'probe', name: 'Probe' },
		physical: { base: 'iso' },
		layers: [
			layer('base', [], { KeyA: { text: 'a' } }),
			layer('shift', ['shift'], { KeyA: { text: 'A' } }),
			...extra
		],
		...more
	};
}
const held = (id, keys, mode = 'held') => ({ id, mode, keys });
const usedBy = (...ids) => ids.map((id) => layer(`layer_${id}`, [id], { KeyA: { text: 'x' } }));
const clone = (value) => JSON.parse(JSON.stringify(value));

// ==============================
// ======= 1/ XKB plan ==========
// ==============================

const FOLDED = {
	shift: 'shift',
	alt: 'option',
	alt_right: 'option',
	control: 'control',
	meta: 'command',
	caps_lock: 'caps'
};

// A source with no layer at all has the folded tokens and Kana on AltGr.
{
	const plan = T.xkbPlan({});
	assert.deepEqual(plan.tokens, { ...FOLDED, kana: 'option' });
	assert.equal(plan.level5, null);
	assert.equal(plan.refused.size, 0);
	assert.deepEqual(plan.omitted, []);
}
// Alt selecting a layer of its own takes the level Kana would use.
assert.equal(T.xkbPlan(source(usedBy('alt'))).tokens.kana, null);
assert.equal(T.xkbPlan(source()).tokens.kana, 'option');

// Each sided modifier holds the fifth level with its own evdev key.
for (const [id, key, xkb] of [
	['shift_left', 'ShiftLeft', 'LFSH'],
	['shift_right', 'ShiftRight', 'RTSH'],
	['control_left', 'ControlLeft', 'LCTL'],
	['control_right', 'ControlRight', 'RCTL'],
	['alt_left', 'AltLeft', 'LALT'],
	['meta_left', 'MetaLeft', 'LWIN'],
	['meta_right', 'MetaRight', 'RWIN']
]) {
	const plan = T.xkbPlan(source(usedBy(id)));
	assert.deepEqual(plan.level5, {
		modifier: id,
		mode: 'held',
		keys: [{ key, xkb, keysym: 'ISO_Level5_Shift' }]
	});
	assert.equal(plan.tokens[id], 'level5');
	assert.equal(plan.refused.size, 0, id);
	assert.deepEqual(plan.omitted, []);
}

// A locked custom modifier locks the level; its keys that cannot are listed.
{
	const plan = T.xkbPlan(
		source(usedBy('sym'), {
			modifiers: [held('other', ['F1']), held('sym', ['ContextMenu', 'KeyA', 'CapsLock'], 'locked')]
		})
	);
	assert.deepEqual(plan.level5, {
		modifier: 'sym',
		mode: 'locked',
		keys: [
			{ key: 'ContextMenu', xkb: 'MENU', keysym: 'ISO_Level5_Lock' },
			{ key: 'CapsLock', xkb: 'CAPS', keysym: 'ISO_Level5_Lock' }
		]
	});
	assert.deepEqual(plan.omitted, [
		{ path: 'modifiers.sym.keys.KeyA', reason: 'modifier_key_cannot_hold_xkb_level5' }
	]);
}

// One modifier takes the level, named once even when two layers use it; the
// others say why. Alternatives and optional ids count as use.
{
	const plan = T.xkbPlan(
		source(
			[
				layer('one', ['nav'], {}, { alternatives: [{ required: [], optional: ['lock'] }] }),
				layer('two', ['nav']),
				...usedBy('nokey', 'num_lock', 'shift_right')
			],
			{
				modifiers: [
					held('nav', ['CapsLock']),
					held('lock', ['ShiftLeft']),
					held('nokey', ['Space'])
				]
			}
		)
	);
	assert.equal(plan.level5.modifier, 'nav');
	assert.deepEqual(
		[...plan.refused],
		[
			['lock', 'xkb_level5_taken'],
			['nokey', 'modifier_key_cannot_hold_xkb_level5'],
			['num_lock', 'modifier_without_key_not_in_xkb'],
			['shift_right', 'xkb_level5_taken']
		]
	);
	assert.equal(plan.tokens.lock, undefined);
}

// Kana: on Right Alt it is AltGr's level, on another key it can take the fifth.
{
	const usesBoth = usedBy('alt', 'kana');
	for (const more of [{}, { windows: {} }, { windows: { kana_key: 'AltRight' } }]) {
		const plan = T.xkbPlan(source(usesBoth, more));
		assert.equal(plan.refused.get('kana'), 'kana_level_taken_by_alt');
		assert.equal(plan.level5, null);
	}
	const moved = T.xkbPlan(source(usesBoth, { windows: { kana_key: 'CapsLock' } }));
	assert.equal(moved.tokens.kana, 'level5');
	assert.deepEqual(moved.level5.keys, [
		{ key: 'CapsLock', xkb: 'CAPS', keysym: 'ISO_Level5_Shift' }
	]);
	// Another modifier on Right Alt alone is not Kana: its key cannot hold the level.
	const custom = T.xkbPlan(source(usedBy('nav'), { modifiers: [held('nav', ['AltRight'])] }));
	assert.equal(custom.refused.get('nav'), 'modifier_key_cannot_hold_xkb_level5');
}

// ==============================
// ======= 2/ KLC plan ==========
// ==============================

assert.deepEqual(T.KLC_BITS, {
	kana: { shift_state: 8, vk: 'KANA' },
	roya: { shift_state: 16, vk: 'OEM_FJ_ROYA' },
	loya: { shift_state: 32, vk: 'OEM_FJ_LOYA' }
});
assert.equal(T.XKB_LEVEL5_KEYS.ContextMenu, 'MENU');

{
	const plan = T.klcPlan({}, TABLES);
	assert.deepEqual(plan.tokens, { ...FOLDED, kana: 'option' });
	assert.deepEqual([plan.bits, plan.omitted, plan.shortcutKeys], [[], [], []]);
	assert.equal(plan.refused.size, 0);
}

/** KLC bits by modifier, for custom modifiers each on the given keys. */
function klc(ids, modifiers, more = {}, tables = TABLES) {
	return T.klcPlan(source(usedBy(...ids), { modifiers, ...more }), tables);
}
const assigned = (plan) => plan.bits.map((bit) => `${bit.modifier}:${bit.bit}`);

// Each custom modifier takes the next spare bit, Kana's own last.
{
	const keys = ['CapsLock', 'ShiftRight', 'ControlLeft', 'F12'];
	const plan = klc(
		['m1', 'm2', 'm3', 'm4'],
		keys.map((key, i) => held(`m${i + 1}`, [key]))
	);
	assert.deepEqual(assigned(plan), ['m1:roya', 'm2:loya', 'm3:kana']);
	assert.deepEqual(plan.bits[0], {
		modifier: 'm1',
		bit: 'roya',
		shift_state: 16,
		key: 'CapsLock',
		scan_code: 0x3a,
		vk: 'OEM_FJ_ROYA'
	});
	assert.deepEqual(plan.bits[1], {
		modifier: 'm2',
		bit: 'loya',
		shift_state: 32,
		key: 'ShiftRight',
		scan_code: 0x36,
		vk: 'OEM_FJ_LOYA'
	});
	assert.equal(plan.bits[2].vk, 'KANA');
	assert.equal(plan.tokens.m1, 'roya');
	assert.equal(plan.tokens.m3, 'kana');
	assert.deepEqual([...plan.refused], [['m4', 'klc_modifier_bits_taken']]);
}
// A modifier named after a bit takes that bit, wherever it is declared.
{
	const mods = [held('nav', ['CapsLock']), held('roya', ['F12']), held('sym', ['F11'])];
	for (const ids of [
		['nav', 'roya', 'sym'],
		['roya', 'nav', 'sym']
	]) {
		const plan = klc(ids, mods);
		assert.deepEqual(assigned(plan), ['roya:roya', 'nav:loya', 'sym:kana'], ids.join());
	}
	const plan = klc(['nav', 'loya'], [mods[0], held('loya', ['F12'])]);
	assert.deepEqual(assigned(plan), ['loya:loya', 'nav:roya']);
}

// What a KLC cannot place says why.
{
	const plan = klc(
		['num_lock', 'locked', 'e0', 'typed', 'second'],
		[
			held('locked', ['CapsLock'], 'locked'),
			held('e0', ['ControlRight']),
			held('typed', ['KeyA']),
			held('second', ['KeyA', 'ContextMenu', 'F12'])
		]
	);
	assert.deepEqual(
		[...plan.refused],
		[
			['num_lock', 'modifier_without_key_not_in_klc'],
			['locked', 'locked_modifier_not_in_klc'],
			['e0', 'modifier_key_not_in_klc'],
			['typed', 'modifier_key_not_in_klc']
		]
	);
	// The first key that can move is used, a character key never.
	assert.deepEqual(
		plan.bits.map((bit) => [bit.modifier, bit.key, bit.scan_code]),
		[['second', 'F12', 0x58]]
	);
	assert.equal(plan.tokens.locked, undefined);
}

// Only a one-byte "SCxxx" scan code can be named by a KLC row.
{
	const tables = {
		macKeycodes: { keys: [] },
		physicalKeys: {
			keys: {
				Max: { ahk: 'SC07F' },
				Over: { ahk: 'SC080' },
				Prefixed: { ahk: 'xSC01D' },
				Suffixed: { ahk: 'SC01Dx' },
				Unnamed: {}
			}
		}
	};
	const plan = klc(
		['max', 'over', 'prefixed', 'suffixed', 'unnamed', 'unknown'],
		['Max', 'Over', 'Prefixed', 'Suffixed', 'Unnamed', 'Missing'].map((key, i) =>
			held(['max', 'over', 'prefixed', 'suffixed', 'unnamed', 'unknown'][i], [key])
		),
		{},
		tables
	);
	assert.deepEqual(
		plan.bits.map((bit) => [bit.modifier, bit.scan_code]),
		[['max', 127]]
	);
	assert.equal(plan.refused.size, 5);
}

// Kana gets its bit first when its key can move, and only when a layer uses it.
{
	const custom = [held('nav', ['CapsLock'])];
	const moved = klc(['nav', 'kana'], custom, { windows: { kana_key: 'F12' } });
	assert.deepEqual(assigned(moved), ['kana:kana', 'nav:roya']);
	assert.equal(moved.bits[0].key, 'F12');
	assert.equal(moved.tokens.kana, 'kana');
	// Unused: the key stays what it is.
	const unused = klc(['nav'], custom, { windows: { kana_key: 'F12' } });
	assert.deepEqual(assigned(unused), ['nav:roya']);
	assert.equal(unused.tokens.kana, 'option');
	// On Right Alt it stays on AltGr, unless Alt has a layer of its own.
	const shared = klc(['kana'], []);
	assert.equal(shared.tokens.kana, 'option');
	assert.equal(shared.refused.size, 0);
	assert.deepEqual(shared.bits, []);
	const taken = klc(['alt', 'kana'], []);
	assert.deepEqual([...taken.refused], [['kana', 'kana_level_taken_by_alt']]);
	assert.equal(taken.tokens.kana, null);
	assert.deepEqual(taken.bits, []);
}

// Refusals are listed in layer order, bit-named modifiers included.
assert.deepEqual(
	[
		...klc(
			['roya', 'loya'],
			[held('roya', ['F12'], 'locked'), held('loya', ['F11'], 'locked')]
		).refused.keys()
	],
	['roya', 'loya']
);

// The keys' shortcut_key pairs are passed on, the others not.
assert.deepEqual(
	klc([], [], {
		keys: { KeyA: { shortcut_key: 'KeyQ' }, KeyB: { name: 'b' } }
	}).shortcutKeys,
	[{ key: 'KeyA', shortcut_key: 'KeyQ' }]
);

// ==============================
// ======= 3/ Compilation =======
// ==============================

const nav = held('nav', ['CapsLock']);
const sym = held('sym', ['ContextMenu'], 'locked');
const two = source(usedBy('nav', 'sym'), {
	modifiers: [nav, sym],
	keys: { KeyA: { shortcut_key: 'KeyB' } }
});

{
	const linux = T.compile(two, TABLES, 'linux');
	assert.equal(linux.convention, 'iso');
	assert.equal(linux.plan.level5.modifier, 'nav');
	assert.deepEqual(Object.keys(linux.plan), ['level5']);
	// The layer of the modifier that lost the level carries its reason, in XKB's name.
	assert.deepEqual(
		linux.omitted.filter((entry) => entry.path === 'layers.layer_sym'),
		[{ path: 'layers.layer_sym', reason: 'xkb_level5_taken' }]
	);
	assert(linux.omitted.some((entry) => entry.reason === 'custom_modifier_not_in_xkb'));
	// The level5 selector is in the canonical form.
	assert(linux.canonical.selects.some((s) => s.modifiers[0].required.includes('level5')));
}
{
	const windows = T.compile(two, TABLES, 'windows');
	assert.deepEqual(windows.plan.modifier_bits, T.klcPlan(two, TABLES).bits);
	assert.deepEqual(windows.plan.shortcut_keys, [{ key: 'KeyA', shortcut_key: 'KeyB' }]);
	assert(
		windows.omitted.some(
			(e) => e.path === 'layers.layer_sym' && e.reason === 'locked_modifier_not_in_klc'
		)
	);
	assert(windows.omitted.some((e) => e.reason === 'custom_modifier_not_in_klc'));
}
// The XKB plan's own omissions come first.
{
	const linux = T.compile(
		source(usedBy('nav'), { modifiers: [held('nav', ['CapsLock', 'F1'])] }),
		TABLES,
		'linux'
	);
	assert.deepEqual(linux.omitted[0], {
		path: 'modifiers.nav.keys.F1',
		reason: 'modifier_key_cannot_hold_xkb_level5'
	});
}
for (const platform of ['macos', 'constructor', 'toString', undefined])
	assert.throws(
		() => T.compile(source(), TABLES, platform),
		(error) => error.code === 'source_platform' && error.path === String(platform)
	);

// A Kana layer left to AltGr's owner says so on both targets.
for (const platform of ['linux', 'windows']) {
	const result = T.compile(source(usedBy('alt', 'kana')), TABLES, platform);
	assert.deepEqual(
		result.omitted.filter((entry) => entry.path === 'layers.layer_kana'),
		[{ path: 'layers.layer_kana', reason: 'kana_level_taken_by_alt' }],
		platform
	);
}

// A rule with neither output nor next state: the exports refuse it, an install reads it.
const emptyRule = source([], {
	dead_keys: [{ id: 'mark', terminator: '^', rules: [{ input: 'a', text: '' }] }]
});
emptyRule.layers[0].keys.KeyB = { dead_key: 'mark' };
assert.throws(
	() => T.compile(emptyRule, TABLES, 'linux'),
	(e) => e.code === 'source_empty_transition'
);
assert.throws(
	() => T.target(emptyRule, TABLES, 'linux'),
	(e) => e.code === 'source_empty_transition'
);
assert(T.target(emptyRule, TABLES, 'linux', false).canonical);
assert(T.hostTarget(emptyRule, TABLES).canonical);

assert.throws(
	() => T.target({ ...source(), version: 2 }, TABLES, 'linux'),
	(e) => e.code === 'source_version'
);

// A preserved import is its own XML.
const xml = [
	'<?xml version="1.1" encoding="UTF-8"?>',
	'<keyboard group="126" id="-1" name="Kept" maxout="1">',
	'<layouts><layout first="0" last="0" mapSet="s" modifiers="m"/></layouts>',
	'<modifierMap id="m" defaultIndex="0"><keyMapSelect mapIndex="0"><modifier keys=""/></keyMapSelect></modifierMap>',
	'<keyMapSet id="s"><keyMap index="0"><key code="0" output="q"/></keyMap></keyMapSet>',
	'</keyboard>'
].join('\n');
const imported = vm.runInThisContext('LayoutSource').importKeylayout(xml, 'kept', 'iso');
{
	const given = T.target(imported, TABLES, 'linux');
	assert.deepEqual(given, { text: xml, convention: 'iso', omitted: [] });
	assert.throws(
		() => T.hostTarget(imported, TABLES),
		(error) => error.code === 'source_imported_preserved' && error.path === 'imported_keylayout'
	);
}

// The host's install request.
{
	const host = T.hostTarget(source(), TABLES);
	assert.deepEqual(Object.keys(host), ['format', 'version', 'layout', 'platform', 'canonical']);
	assert.equal(host.format, 'ergopti-layout-target');
	assert.equal(host.version, 1);
	assert.equal(host.layout, 'probe');
	assert.equal(host.platform, 'linux');
	assert.deepEqual(host.canonical, T.compile(source(), TABLES, 'linux', false).canonical);
	const five = T.hostTarget(two, TABLES);
	assert.deepEqual(clone(five.level5), {
		keys: [{ xkb: 'CAPS', keysym: 'ISO_Level5_Shift' }]
	});
}

console.log('[OK] editor mutation: target compiler');
