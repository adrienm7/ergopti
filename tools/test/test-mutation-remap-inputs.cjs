// tools/test/test-mutation-remap-inputs.cjs

/**
 * ==============================================================================
 * MODULE: Remap Import Unusual Input Check
 * DESCRIPTION:
 * What the report shows for a remap file that is valid but unusual, or half
 * written: an entry is still listed with what it can say, and a definition
 * already read is not lost.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { Remap, catalog, same, source } = require('./support/mutation-import-plan.cjs');

/** The items one file gives. */
const read = (name, text, format) => Remap.parse(source({ [name]: text }), catalog, format).items;

/** The only item one file gives. */
function only(name, text, format) {
	const items = read(name, text, format);
	assert.equal(items.length, 1, text);
	return items[0];
}

/** The items of a Karabiner profile holding these modifications. */
const karabiner = (profile) => read('k.json', JSON.stringify({ profiles: [profile] }), 'karabiner');

/** The only item of one basic manipulator. */
const manipulator = (body) =>
	karabiner({ complex_modifications: { rules: [{ manipulators: [body] }] } })[0];

// ====================================
// ======= 1/ AutoHotkey ==============
// ====================================

// A side mark with no modifier after it makes no shortcut.
for (const mark of ['<', '>']) {
	const item = only('a.ahk', `${mark}a::b`, 'autohotkey_remaps');
	same([item.kind, item.key, item.tap], ['remap', 'a', 'b'], mark);
}

// ====================================
// ======= 2/ Kanata ==================
// ====================================

{
	// A tap-hold written without its hold action is listed, not a crash.
	const item = only(
		'k.kbd',
		'(defcfg)(defsrc caps)(deflayer base (tap-hold 200 200 esc))',
		'kanata'
	);
	same([item.key, item.maps, item.reason], ['caps_lock', false, 'hold_not_available']);
}
{
	// An alias name left without an action keeps the action it already has.
	const item = only(
		'k.kbd',
		'(defcfg)(defalias cap esc)(defalias cap)(defsrc caps)(deflayer base @cap)',
		'kanata'
	);
	same([item.key, item.tap, item.maps], ['caps_lock', 'escape', true]);
}

// ====================================
// ======= 3/ Karabiner ===============
// ====================================

{
	// A modification with a missing side is listed with no key, not a crash.
	for (const modification of [{}, { to: [] }, { from: {}, to: [{}] }]) {
		const [item] = karabiner({ simple_modifications: [modification] });
		same(
			[item.key, item.tap, item.reason],
			[null, null, 'key_not_in_catalog'],
			JSON.stringify(modification)
		);
	}
	const [media] = karabiner({
		simple_modifications: [{ from: { consumer_key_code: 'mute' }, to: [{ key_code: 'escape' }] }]
	});
	same([media.key, media.tap], [null, 'escape']);
}
{
	// A key that only does something when held carries no tap at all.
	const item = manipulator({
		from: { key_code: 'caps_lock' },
		to_if_held_down: [{ key_code: 'left_control' }]
	});
	assert.equal(item.tap, undefined);
	same(item.setting, { hold_modifier: 'ctrl' });
}
{
	// A held side-less shift counts along with the modifiers it is sent with.
	const item = manipulator({
		from: { key_code: 'caps_lock' },
		to: [{ key_code: 'shift', modifiers: ['left_control'] }],
		to_if_alone: [{ key_code: 'escape' }]
	});
	same(item.setting.hold_modifier.split('+').sort(), ['ctrl', 'shift']);
}

// ====================================
// ======= 4/ keyd and xremap =========
// ====================================

// A section name holding an equals sign is still a section, not a remap.
same(read('k.conf', '[ids]\n*\n[main]\n[nav = x]', 'keyd'), []);

{
	// A modmap target written as a list sends its first key.
	const item = only('c.yml', 'modmap:\n  - remap:\n      capslock: [esc, a]', 'xremap');
	same([item.kind, item.key, item.tap, item.maps], ['remap', 'caps_lock', 'escape', true]);
}

// ====================================
// ======= 5/ QMK =====================
// ====================================

{
	// A mod-tap spelled in a way the app cannot hold is listed, not dropped.
	for (const cell of ['MOD_LCTL_T(KC_ESC)', 'MT(MOD_MOD_LCTL, KC_ESC)']) {
		const item = only('keymap.c', `keymaps[][1] = { [0] = LAYOUT(${cell}) };`, 'qmk');
		same([item.key, item.maps, item.reason], ['escape', false, 'hold_not_available'], cell);
	}
}

console.log('remap import unusual inputs: OK');
