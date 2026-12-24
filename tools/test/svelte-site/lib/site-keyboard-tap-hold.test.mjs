// tools/test/svelte-site/lib/site-keyboard-tap-hold.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Keyboard — Tap-Hold Legends
 * DESCRIPTION:
 * The legends tapHoldLegends.js derives from a defaults.toml written here: where
 * each key sits, what each action is called, and every refusal.
 *
 * FEATURES & RATIONALE:
 * 1. Every key, tap and hold of both tables is read once, so no row of the
 *    site's tables can change unseen.
 * 2. A refusal is pinned with its whole message, which names the key at fault.
 * ==============================================================================
 */

import assert from 'node:assert/strict';

import { load, run, test } from '../support/site-lib-loader.mjs';

const { tapHoldKeys } = await load('keyboard/tapHoldLegends.js');

/**
 * A defaults.toml with one row per key of each table.
 * @param {{mac?: Object<string, string>, pc?: Object<string, string>}} rows - The inline
 *   table of each key, by key id.
 * @returns {string}
 */
function defaults({
	mac = { tab: 'tap = "cut", hold = "none"' },
	pc = { tab: 'tap_action = "cut"' }
}) {
	const lines = (rows) => Object.entries(rows).map(([id, row]) => `${id} = { ${row} }`);
	return ['[hs_tap_hold]', ...lines(mac), '[tap_hold.keys]', ...lines(pc)].join('\n');
}

const macKeys = (mac) => tapHoldKeys(defaults({ mac })).apple_iso;
const pcKeys = (pc) => tapHoldKeys(defaults({ pc })).ergodox;

test('each macOS key sits on its own key of the site board, except Escape', () => {
	const places = {
		tab: 'Tab',
		caps_lock: 'CapsLock',
		left_shift: 'ShiftLeft',
		fn: 'Fn',
		left_control: 'ControlLeft',
		left_option: 'AltLeft',
		left_command: 'MetaLeft',
		spacebar: 'Space',
		right_command: 'MetaRight',
		right_option: 'AltRight',
		right_shift: 'ShiftRight',
		return_or_enter: 'Enter',
		delete_or_backspace: 'Backspace'
	};
	const row = 'tap = "copy", hold = "ctrl"';
	const rows = Object.fromEntries(['escape', ...Object.keys(places)].map((id) => [id, row]));
	assert.deepEqual(
		macKeys(rows),
		Object.fromEntries(Object.values(places).map((id) => [id, { hold: 'control', tap: 'copy' }]))
	);
});

test('each Windows and Linux key sits on the ErgoDox, except the ones its arrangement reuses', () => {
	const places = {
		left_ctrl: 'L_T0',
		left_alt: 'L_T1',
		right_ctrl: 'R_T0',
		alt_gr: 'R_T4',
		tab: 'R_T3'
	};
	const row = 'tap_action = "copy", hold_modifier = "ctrl"';
	const ids = ['caps_lock', 'left_shift', ...Object.keys(places)];
	assert.deepEqual(
		pcKeys(Object.fromEntries(ids.map((id) => [id, row]))),
		Object.fromEntries(Object.values(places).map((id) => [id, { hold: 'control', tap: 'copy' }]))
	);
});

test('each tap action has its legend, on both tables', () => {
	const taps = {
		enter: 'enter',
		copy: 'copy',
		paste: 'paste',
		backspace: 'backspace',
		tab: 'tab',
		one_shot_shift: 'one_shot',
		alt_tab_monitor: 'alt_tab',
		return: 'enter',
		cut: 'cut',
		delete_fwd: 'delete',
		sticky_shift: 'one_shot'
	};
	for (const [action, legend] of Object.entries(taps)) {
		assert.deepEqual(macKeys({ tab: `tap = "${action}", hold = "none"` }), {
			Tab: { tap: legend }
		});
		assert.deepEqual(pcKeys({ tab: `tap_action = "${action}"` }), { R_T3: { tap: legend } });
	}
});

test('each hold has its legend, a chord on macOS giving both', () => {
	const macHolds = {
		alt: 'option',
		altgr: 'alt_graph',
		cmd: 'command',
		cmd_shift: ['command', 'shift'],
		ctrl: 'control',
		layer: 'layer',
		shift: 'shift'
	};
	for (const [hold, legend] of Object.entries(macHolds))
		assert.deepEqual(macKeys({ fn: `tap = "none", hold = "${hold}"` }), { Fn: { hold: legend } });
	const modifiers = {
		ctrl: 'control',
		shift: 'shift',
		alt: 'alt',
		alt_gr: 'alt_graph',
		win: 'meta'
	};
	for (const [hold, legend] of Object.entries(modifiers))
		assert.deepEqual(pcKeys({ tab: `hold_modifier = "${hold}"` }), { R_T3: { hold: legend } });
	assert.deepEqual(pcKeys({ tab: 'hold_layer = "nav"' }), { R_T3: { hold: 'layer' } });
});

test('a modifier wins over a layer, and only a text names an action', () => {
	assert.deepEqual(pcKeys({ tab: 'hold_modifier = "win", hold_layer = "nav"' }), {
		R_T3: { hold: 'meta' }
	});
	assert.deepEqual(pcKeys({ tab: 'hold_modifier = 1, hold_layer = 2, tap_action = "tab"' }), {
		R_T3: { tap: 'tab' }
	});
	assert.deepEqual(pcKeys({ tab: 'hold_layer = "nav", tap_action = 3' }), {
		R_T3: { hold: 'layer' }
	});
});

test('a macOS key that keeps its own tap and hold is not drawn', () => {
	assert.deepEqual(
		macKeys({ fn: 'tap = "none", hold = "none"', tab: 'tap = "cut", hold = "none"' }),
		{ Tab: { tap: 'cut' } }
	);
});

test('a key the site cannot place is refused, on the geometry that lacks it', () => {
	assert.throws(() => macKeys({ left_ctrl: 'tap = "none", hold = "none"' }), {
		message: 'The site does not place the tap-hold key left_ctrl on apple_iso'
	});
	assert.throws(() => pcKeys({ escape: 'tap_action = "copy"' }), {
		message: 'The site does not place the tap-hold key escape on ergodox'
	});
});

test('an action or a hold the site cannot name is refused, placed or not', () => {
	const unnamed = (keyId, what, value) => ({
		message: `The tap-hold key ${keyId} has a ${what} ${value} the site cannot name`
	});
	assert.throws(
		() => macKeys({ escape: 'tap = "leap", hold = "none"' }),
		unnamed('escape', 'tap', 'leap')
	);
	assert.throws(() => macKeys({ fn: 'tap = "none", hold = "win"' }), unnamed('fn', 'hold', 'win'));
	assert.throws(() => pcKeys({ tab: 'tap_action = "leap"' }), unnamed('tab', 'tap', 'leap'));
	assert.throws(
		() => pcKeys({ caps_lock: 'hold_modifier = "cmd"' }),
		unnamed('caps_lock', 'hold', 'cmd')
	);
	assert.throws(() => pcKeys({ tab: 'hold_layer = "ctrl"' }), unnamed('tab', 'hold layer', 'ctrl'));
});

test('a Windows and Linux key without a tap or a hold is refused', () => {
	assert.throws(() => pcKeys({ tab: 'tap_action_2 = "cut"' }), {
		message: 'The tap-hold key tab has neither a tap nor a hold'
	});
});

test('a missing, empty or mistyped table is refused by its name', () => {
	const mac = { message: 'defaults.toml has no [hs_tap_hold] table' };
	const pc = { message: 'defaults.toml has no [tap_hold.keys.*] table' };
	const macTable = '[hs_tap_hold]\ntab = { tap = "cut", hold = "none" }\n';
	assert.throws(() => tapHoldKeys(''), mac);
	assert.throws(() => tapHoldKeys('[hs_tap_hold]'), mac);
	assert.throws(() => tapHoldKeys('hs_tap_hold = "tab"'), mac);
	assert.throws(() => tapHoldKeys(macTable), pc);
	assert.throws(() => tapHoldKeys(`${macTable}[tap_hold]`), pc);
	assert.throws(() => tapHoldKeys(`${macTable}[tap_hold.keys]`), pc);
	assert.throws(() => tapHoldKeys(`${macTable}[tap_hold]\nkeys = "tab"`), pc);
});

await run('site keyboard tap-hold legends');
