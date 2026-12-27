// tools/test/test-mutation-remap-firmware.cjs

/**
 * ==============================================================================
 * MODULE: QMK and ZMK Remap Import Check
 * DESCRIPTION:
 * What a QMK keymap or a ZMK keymap shows in the import: each mod-tap,
 * layer-tap and layer key of its first layer and each combo, never something
 * left in a comment.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { Remap, catalog, plain, same, source } = require('./support/mutation-import-plan.cjs');

const read = (name, text, format) => Remap.parse(source({ [name]: text }), catalog, format).items;
const qmk = (cells, extra = '') =>
	read('keymap.c', `keymaps[][3] = { [0] = LAYOUT_60(${cells}) };\n${extra}`, 'qmk');
const zmk = (bindings, extra = '') =>
	read(
		'a.keymap',
		`/ { keymap { compatible = "zmk,keymap"; base { bindings = <${bindings}>; }; }; ${extra} };`,
		'zmk'
	);
const fields = (item) => plain([item.key, item.hold ?? null, item.kind, item.where]);
const score = (name, text) =>
	plain(Remap.detect(source({ [name]: text })).map((found) => [found.id, found.score]));

// ====================================
// ======= 1/ QMK =====================
// ====================================

{
	const modifiers = {
		LCTL: 'ctrl',
		RCTL: 'ctrl',
		CTL: 'ctrl',
		LSFT: 'shift',
		RSFT: 'shift',
		SFT: 'shift',
		LALT: 'alt',
		ALT: 'alt',
		RALT: 'alt_gr',
		LGUI: 'win',
		RGUI: 'win',
		GUI: 'win',
		LOPT: 'alt',
		ROPT: 'alt_gr',
		LCMD: 'win',
		RCMD: 'win'
	};
	const names = Object.keys(modifiers);
	for (const cells of [
		names.map((name) => `${name}_T(KC_SPC)`),
		names.map((name) => `MT(MOD_${name}, KC_SPC)`)
	])
		same(
			qmk(cells.join(', ')).map((item) => item.hold.modifiers),
			Object.values(modifiers).map((modifier) => [modifier])
		);
}
{
	const items = qmk(
		'KC_A, /* MT(MOD_LSFT, KC_A) */ LT(2, KC_TAB), // LT(3, KC_B),\n  MO(1), TG(2), TO(1), ' +
			'OSL(1), TT(1), DF(1), KC_MO(1), XT_T(KC_B), LT(_FN , KC_ENT)'
	);
	same(items.map(fields), [
		['tab', { layer: '2' }, 'tap_hold', 'keymap.c#2'],
		['MO(1)', null, 'layer_key', 'keymap.c#3'],
		['TG(2)', null, 'layer_key', 'keymap.c#4'],
		['TO(1)', null, 'layer_key', 'keymap.c#5'],
		['OSL(1)', null, 'layer_key', 'keymap.c#6'],
		['TT(1)', null, 'layer_key', 'keymap.c#7'],
		['DF(1)', null, 'layer_key', 'keymap.c#8'],
		['enter', { layer: '_FN' }, 'tap_hold', 'keymap.c#11']
	]);
	assert.equal(items[0].tap, 'tab');
	assert.equal(items[1].reason, 'layer_not_available');
}
{
	// Only the first layout is read, to its own closing bracket.
	const items = qmk('LT(1, KC_A)', '[1] = LAYOUT(LT(1, KC_B))');
	same(
		items.map((item) => item.key),
		['a']
	);
	same(qmk(''), []);
}
{
	const items = qmk(
		'KC_A',
		'// COMBO(old, KC_X)\n/* COMBO(gone, KC_Y) */\nCOMBO(jk_esc, KC_ESC), COMBO (df, KC_A)'
	);
	same(
		items.map((item) => [item.key, item.kind, item.where]),
		[
			['jk_esc', 'combo', 'keymap.c:combo'],
			['df', 'combo', 'keymap.c:combo']
		]
	);
}
{
	// A file without a numbered layout has nothing to read.
	same(read('keymap.c', 'keymaps[][1] = { LAYOUT(MO(1)) };', 'qmk'), []);
	same(score('keymap.c', 'keymaps [ ] [1] LAYOUT ('), [['qmk', 0.95]]);
	same(score('keymap.c', 'keymaps[][1]'), []);
	same(score('keymap.c', 'LAYOUT('), []);
}

// ====================================
// ======= 2/ ZMK =====================
// ====================================

{
	const modifiers = {
		LCTRL: 'ctrl',
		RCTRL: 'ctrl',
		LSHFT: 'shift',
		RSHFT: 'shift',
		LALT: 'alt',
		RALT: 'alt_gr',
		LGUI: 'win',
		RGUI: 'win'
	};
	same(
		zmk(
			Object.keys(modifiers)
				.map((name) => `&mt ${name} SPACE`)
				.join(' ')
		).map((item) => item.hold.modifiers),
		Object.values(modifiers).map((modifier) => [modifier])
	);
}
{
	const items = zmk(
		'&kp A &mt HYPER B &lt 2 C &mo 1 &tog 2 &to 3 &sl 4 &trans &xx LCTRL D &mt LSHFT E'
	);
	same(items.map(fields), [
		['c', { layer: '2' }, 'tap_hold', 'a.keymap#3'],
		['&mo 1', null, 'layer_key', 'a.keymap#4'],
		['&tog 2', null, 'layer_key', 'a.keymap#5'],
		['&to 3', null, 'layer_key', 'a.keymap#6'],
		['&sl 4', null, 'layer_key', 'a.keymap#7'],
		['e', { modifiers: ['shift'] }, 'tap_hold', 'a.keymap#10']
	]);
	assert.equal(items[1].reason, 'layer_not_available');
}
{
	const combos = `combos {
	compatible = "zmk,combos";
	combo_esc { timeout-ms = <50>; key-positions = <0 1>; bindings = <&kp ESC>; };
	combo_tab { key-positions = <2 3>; };
	};`;
	const items = zmk('&kp A', combos);
	same(
		items.map((item) => [item.key, item.kind, item.where]),
		[
			['combo_esc', 'combo', 'a.keymap:combos'],
			['combo_tab', 'combo', 'a.keymap:combos']
		]
	);
	same(read('a.keymap', 'compatible = "zmk,keymap";', 'zmk'), []);
	same(score('a.keymap', 'compatible="zmk,keymap"'), [['zmk', 0.99]]);
	same(score('a.keymap', 'compatible = "zmk,combos"'), []);
}

console.log('remap import QMK and ZMK: OK');
