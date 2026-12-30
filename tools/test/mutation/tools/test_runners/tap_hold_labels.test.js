// tools/test/mutation/tools/test_runners/tap_hold_labels.test.js

/**
 * ==============================================================================
 * MODULE: The Tap-Hold Labels The Wizard Is Held Against
 * DESCRIPTION:
 * The label of a tap and of a hold on each system, from small defaults, so that the
 * wizard's check compares the page with the shipped keys and not with itself.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import { load, tool } from '../lib/load-source.js';

const DEFAULTS = `
[tap_hold.keys.both]
tap_action = "copy"
hold_modifier = "ctrl+shift"
tap_action_2 = "cut"
[tap_hold.keys.layer]
hold_layer = "nav"
hold_modifier = "ctrl"
[tap_hold.keys.none]
[hs_tap_hold]
named = { tap = "copy", hold = "cmd_shift", tap_action_2 = "own" }
sticky = { tap = "sticky_cmd_shift", hold = "layer" }
alias = { tap = "old_copy", hold = "own" }
`;
const ACTIONS = '[karabiner_aliases]\nold_copy = "copy"\n';
const KARABINER = [
	{ id: 'own', short_label: 'Own' },
	{ id: 'cmd_shift', modifiers: ['cmd', 'shift'], short_label: 'no' },
	{ id: 'layer', hold_layer: 'nav', short_label: 'no' }
];
const EN = {
	'sg_actions.copy': 'Copy',
	'sg_actions.cut': 'Cut',
	'sg_actions.sticky_cmd_shift': 'Sticky {1}',
	'key_name.cmd': 'Cmd',
	'key_name.ctrl': 'Ctrl',
	'key_name.shift': 'Shift',
	'tap_hold.hold.nav_layer': 'Navigation',
	'tap_hold.hold.none': 'No hold',
	'tap_hold.tap.none': 'No tap'
};

const { expectedTapHold } = load(tool('test', 'lib', 'onboarding-tap-holds.cjs'), {
	fakes: {
		fs: {
			readFileSync(file, encoding) {
				assert.equal(encoding, 'utf8');
				if (file.endsWith('defaults.toml')) return DEFAULTS;
				return file.endsWith('actions.toml') ? ACTIONS : JSON.stringify(KARABINER);
			}
		}
	}
}).exports;

test('Windows and Linux name a key by the registry and the hold picker', () => {
	for (const driver of ['windows', 'linux']) {
		const of = (key) => expectedTapHold(driver, key, EN);
		assert.deepEqual(of('both'), { tap: 'Copy / ×2 Cut', hold: 'Ctrl + Shift' });
		assert.deepEqual(of('layer'), { tap: 'No tap', hold: 'Navigation' });
		assert.deepEqual(of('none'), { tap: 'No tap', hold: 'No hold' });
	}
});

test('macOS names a key by its Karabiner actions, the registry first', () => {
	const of = (key) => expectedTapHold('macos', key, EN);
	assert.deepEqual(of('named'), { tap: 'Copy / ×2 Own', hold: 'Cmd + Shift' });
	assert.deepEqual(of('sticky'), { tap: 'Sticky Cmd + Shift', hold: 'Navigation' });
	assert.deepEqual(of('alias'), { tap: 'Copy', hold: 'Own' });
});
