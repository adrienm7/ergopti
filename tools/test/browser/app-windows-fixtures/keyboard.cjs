// tools/test/browser/app-windows-fixtures/keyboard.cjs

/**
 * ==============================================================================
 * MODULE: App Windows Fixtures — My Keyboard
 * DESCRIPTION:
 * « My keyboard » (../app-windows-fixtures.cjs), filled with one setting of
 * every family, a setting switched off and a conflict, in every view; the keys of
 * one keyboard; and the home row modifiers, tried and set.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const { parse } = require('smol-toml');
const { shared } = require('../../../lib/paths.cjs');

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

// What the keyboards editor's host answers: a pad with a setting of every kind.
const KEYBOARDS = {
	session: 'keyboards-1',
	platform: 'linux',
	layout: 'Ergopti',
	levels: { base: LETTERS },
	connected: [{ id: '1a2b_3c4d', name: 'Spare keyboard' }],
	holds: [
		{ kind: 'modifier', id: 'ctrl', label: 'Ctrl' },
		{ kind: 'layer', id: 'nav', label: 'Navigation' }
	],
	keyboards: [
		{
			id: '046d_c31c',
			name: 'Left pad',
			connected: true,
			keys: [
				{
					code: 'KeyA',
					native: false,
					tap: 'copy',
					label: 'Copy',
					hold: { kind: 'modifier', id: 'ctrl' }
				},
				{ code: 'KeyS', native: true, tap: '', label: '' },
				{ code: 'F13', native: false, tap: 'paste', label: 'Paste' }
			],
			chords: [{ name: 'ctrl_shift_KeyA', action: 'cut', label: 'Cut' }]
		},
		{ id: 'built_in', name: 'AT keyboard', connected: false, keys: [], chords: [] }
	]
};

// What the home row window's host answers: Linux, the shared order, all on.
const BOARD = parse(fs.readFileSync(shared('tap_hold', 'data', 'home_row.toml'), 'utf8'));
const TYPED = Object.fromEntries(
	[...BOARD.hands.left, ...BOARD.hands.right]
		.filter((code) => code.startsWith('Key'))
		.map((code) => [code, code.slice('Key'.length).toLowerCase()])
);
const HOME_ROW = {
	session: 'home-row-1',
	platform: 'linux',
	layout: 'Ergopti',
	levels: { base: { ...TYPED, Semicolon: ';' } },
	board: BOARD,
	fingering: JSON.stringify({ version: 2, profiles: { iso: { fingers: { KeyB: 'r2' } } } }),
	settings: {
		...BOARD.defaults,
		enabled: true,
		layer_one_shots: true,
		preset: 'gacs',
		keys: Object.fromEntries(
			['left', 'right'].flatMap((hand) =>
				BOARD.fingers[hand].map((code, finger) => [code, BOARD.presets.gacs[finger]])
			)
		),
		hands: Object.fromEntries(
			['left', 'right'].flatMap((hand) => BOARD.hands[hand].map((code) => [code, hand]))
		)
	}
};
const HEARD = [
	{ code: 'KeyA', became: 'letter', why: 'typing', waited: 0, modifier: 'super' },
	{ code: 'KeyF', became: 'modifier', why: 'nested', waited: 92, modifier: 'shift' },
	{ code: 'KeyJ', became: 'modifier', why: 'delay', waited: 250, modifier: 'shift' }
];

/** A state of the home row window that differs from HOME_ROW. */
const homeRow = (name, changes) => ({
	name,
	enter: (page) =>
		page.evaluate((state) => window.receiveHomeRow(state), { ...HOME_ROW, ...changes })
});

module.exports = require('../../lib/app-window-host.cjs').bindHostGlobals(
	{ SNAPSHOT, KEYBOARDS, HOME_ROW },
	[
		{
			id: 'home_row',
			bridge: 'home_row_bridge',
			host: function (message) {
				if (message === 'ready') window.receiveHomeRow(HOME_ROW);
			},
			state: HOME_ROW,
			ready: '#board [data-key-id="KeyA"]',
			states: [
				{ name: 'chosen-key', enter: (page) => page.click('#board [data-key-id="KeyF"]') },
				{ name: 'chosen-hand', enter: (page) => page.click('#board [data-key-id="KeyB"]') },
				{
					name: 'tried',
					enter: (page) =>
						page.evaluate(
							({ session, heard }) =>
								heard.forEach((decision) => window.receiveHomeRow({ session, decision })),
							{ session: HOME_ROW.session, heard: HEARD }
						)
				},
				homeRow('mac', { platform: 'macos', reason: 'home_row.off_reason' }),
				homeRow('to-restart', { platform: 'windows', needs_restart: true, notice: 'saved' }),
				homeRow('own-order', {
					settings: {
						...HOME_ROW.settings,
						layer_one_shots: false,
						preset: undefined,
						keys: { KeyA: 'ctrl' }
					}
				})
			]
		},
		{
			id: 'keyboards_editor',
			bridge: 'keyboards_editor_bridge',
			host: function (message) {
				if (message === 'ready') window.receiveKeyboards(KEYBOARDS);
			},
			state: KEYBOARDS,
			ready: '#list tr',
			states: [
				{ name: 'chosen-key', enter: (page) => page.click('#board [data-key-id="KeyA"]') },
				{
					name: 'listening',
					enter: (page) => page.click('#press')
				},
				{ name: 'nothing-set', enter: (page) => page.selectOption('#keyboard', 'built_in') },
				{
					name: 'no-keyboard',
					enter: (page) =>
						page.evaluate((state) => window.receiveKeyboards(state), {
							...KEYBOARDS,
							keyboards: [],
							connected: []
						})
				}
			]
		},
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
	]
);
