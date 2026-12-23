// tools/test/browser/app-windows-fixtures/keyboard.cjs

/**
 * ==============================================================================
 * MODULE: App Windows Fixtures — My Keyboard
 * DESCRIPTION:
 * « My keyboard » (../app-windows-fixtures.cjs), filled with one setting of
 * every family, a setting switched off and a conflict, in every view.
 * ==============================================================================
 */

'use strict';

const row = (family, keys, rest) => ({ family, keys, on: true, ...rest });
const ROWS = [
	row('tap_hold', ['caps_lock'], { action: 'enter' }),
	row('tap_hold', ['caps_lock'], { action: 'hold:ctrl', hold: true }),
	row('tap_hold', ['caps_lock'], { action: 'caps_word', taps: 2 }),
	row('tap_hold', ['left_alt'], { opens: 'nav', hold: true }),
	row('tap_hold', ['tab'], { action: 'copy', on: false }),
	row('key', ['Backquote'], { action: 'copy' }),
	row('pair', ['left_alt', 'caps_lock'], { action: 'caps_word' }),
	row('chord', ['left_shift', 'space'], { action: 'enter' }),
	row('script', ['alt_gr', 'backspace'], { action: 'script_reload' }),
	row('shortcut', ['char:s'], { action: 'copy', modifiers: ['win'] }),
	row('shortcut', ['F5'], { action: 'enter', modifiers: ['ctrl', 'shift'] }),
	row('taps', undefined, { steps: [{ modifiers: ['shift'] }], taps: 2, action: 'caps_word' }),
	row('sequence', undefined, {
		steps: [{ modifiers: ['ctrl'], key: 'char:s' }, { key: 'char:d' }],
		scope: 'only',
		apps: ['code'],
		action: 'copy'
	}),
	row('sequence', undefined, {
		where: 'seq-nonsense',
		refused: true,
		action: 'copy',
		on: false
	}),
	row('gesture', [], { action: 'copy', where: 'Three fingers up' }),
	...Object.entries({
		KeyE: 'arrow_up',
		KeyS: 'arrow_left',
		KeyW: 'doc_start',
		CapsLock: 'backspace'
	}).map(([code, binding]) =>
		row('layer', [code], { layer: 'nav', binding, ref: { family: 'layer' } })
	)
];
const LETTERS = { KeyQ: 'q', KeyW: 'w', KeyE: 'e', KeyA: 'a', KeyS: 's', KeyD: 'd', Digit1: '1' };
const SNAPSHOT = {
	schema: 1,
	os: 'windows',
	paused: false,
	layout: 'Ergopti',
	levels: {
		base: { ...LETTERS, BracketLeft: { dead: '^' } },
		shift: Object.fromEntries(
			Object.entries(LETTERS).map(([code, text]) => [code, text.toUpperCase()])
		)
	},
	labels: {
		enter: 'Enter',
		'hold:ctrl': 'Ctrl held',
		caps_word: 'CapsWord',
		copy: 'Copy',
		script_reload: 'Reload the app'
	},
	rows: ROWS
};

const view = (name) => ({
	name,
	enter: (page) => page.click(`#view label[for="view-${name}"]`)
});

module.exports = require('../../lib/app-window-host.cjs').bindHostGlobals({ SNAPSHOT }, [
	{
		id: 'keyboard_map',
		bridge: 'keyboard_map_bridge',
		host: function (message) {
			if (message === 'ready') window.receiveKeyboardMap(SNAPSHOT);
		},
		ready: '#entries li',
		states: [
			view('presses'),
			view('layers'),
			view('combinations'),
			view('shortcuts'),
			{
				name: 'chosen-key',
				enter: async (page) => {
					await page.check('#function-row');
					await page.check('#off');
					await page.click('#board [data-key-id="CapsLock"]');
				}
			},
			{ name: 'searched', enter: (page) => page.fill('#search', 'copy') },
			{ name: 'no-match', enter: (page) => page.fill('#search', 'zzz') },
			{
				name: 'paused',
				enter: (page) =>
					page.evaluate((snapshot) => window.receiveKeyboardMap(snapshot), {
						...SNAPSHOT,
						paused: true
					})
			},
			{
				name: 'refused',
				enter: (page) => page.evaluate(() => window.receiveKeyboardMap({}))
			}
		]
	}
]);
