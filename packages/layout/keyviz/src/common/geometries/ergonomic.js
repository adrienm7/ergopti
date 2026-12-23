// packages/layout/keyviz/src/common/geometries/ergonomic.js

/**
 * ==============================================================================
 * MODULE: Ergonomic Geometries
 * DESCRIPTION:
 * Ortholinear, columnar and split boards: ErgoDox, Moonlander, TypeMatrix
 * 2030, Planck (4×12), Preonic (5×12), Corne (3×6+3), the 58-key split
 * columnar boards (Lily58, Sofle), Kinesis Advantage and the « ergo » board
 * Ergo-L's site draws.
 *
 * FEATURES & RATIONALE:
 * 1. Each key carries the W3C code the board's default firmware sends, so any
 *    .keylayout fills it as it would on the real board; a page that moves
 *    characters (Ergopti's own ErgoDox arrangement) does it in its
 *    customization, not here.
 * 2. Keys with no default code (the ErgoDox inner and bottom keys, layer keys)
 *    have an id and, when they have a usual role, a functional legend.
 * 3. Column stagger and thumb rotations approximate the physical boards; the
 *    drawing is a guide, not a manufacturing plan.
 * ==============================================================================
 */

import { charted, columns, freezeGeometry, rotated, row } from './build.js';

const fn = (code, legend, extra = {}) => ({ code, legend, ...extra });
const blank = (id, extra = {}) => ({ id, ...extra });

// Column stagger of a columnar half, outer column first.
const STAGGER = [0.25, 0.25, 0.125, 0, 0.125, 0.25];

// ============================
// ======= 1/ ErgoDox =========
// ============================

// The ErgoDox's own column stagger, and the keys of one unit and a half, tall,
// of its inner columns: qmk_firmware/keyboards/ergodox_ez, pinned by
// tests/common/unit/ergodox.test.js. Its thumb clusters, which that file draws
// straight, turn about the letter block's lower inner corner.
const ERGODOX_STAGGER = [0.375, 0.375, 0.125, 0, 0.125, 0.25];

function ergodox() {
	const left = columns({
		hand: 'left',
		x0: 0,
		y0: 0,
		columns: [
			{
				dy: ERGODOX_STAGGER[0],
				w: 1.5,
				finger: 'pinky',
				keys: [
					'Backquote',
					fn('Tab', 'tab'),
					fn('CapsLock', 'caps_lock'),
					fn('ShiftLeft', 'shift'),
					null
				]
			},
			{
				dy: ERGODOX_STAGGER[1],
				finger: 'pinky',
				keys: ['Digit1', 'KeyQ', 'KeyA', 'KeyZ', blank('L_B1')]
			},
			{
				dy: ERGODOX_STAGGER[2],
				finger: 'ring',
				keys: ['Digit2', 'KeyW', 'KeyS', 'KeyX', blank('L_B2')]
			},
			{
				dy: ERGODOX_STAGGER[3],
				finger: 'middle',
				keys: ['Digit3', 'KeyE', 'KeyD', 'KeyC', blank('L_B3')]
			},
			{
				dy: ERGODOX_STAGGER[4],
				finger: 'index',
				keys: ['Digit4', 'KeyR', 'KeyF', 'KeyV', blank('L_B4')]
			},
			{ dy: ERGODOX_STAGGER[5], finger: 'index', keys: ['Digit5', 'KeyT', 'KeyG', 'KeyB', null] }
		]
	});
	left.push({ id: 'L_B0', x: 0.5, y: 4 + ERGODOX_STAGGER[0], hand: 'left', finger: 'pinky' });
	left.push(
		{ id: 'L_I0', x: 6.5, y: 0.25, hand: 'left', finger: 'index' },
		{ id: 'L_I1', x: 6.5, y: 1.25, h: 1.5, hand: 'left', finger: 'index' },
		{ id: 'L_I2', x: 6.5, y: 2.75, h: 1.5, hand: 'left', finger: 'index' }
	);
	const leftThumb = rotated(
		[
			{ id: 'L_T0', x: 7.5, y: 4.5 },
			{ id: 'L_T1', x: 8.5, y: 4.5 },
			{ id: 'L_T2', x: 8.5, y: 5.5 },
			{ id: 'L_T3', x: 6.5, y: 5.5, h: 2 },
			{ id: 'L_T4', x: 7.5, y: 5.5, h: 2 },
			{ id: 'L_T5', x: 8.5, y: 6.5 }
		].map((key) => ({ ...key, hand: 'left', finger: 'thumb' })),
		25,
		6.5,
		4.5
	);
	const right = columns({
		hand: 'right',
		x0: 12,
		y0: 0,
		columns: [
			{ dy: ERGODOX_STAGGER[5], finger: 'index', keys: ['Digit6', 'KeyY', 'KeyH', 'KeyN', null] },
			{
				dy: ERGODOX_STAGGER[4],
				finger: 'index',
				keys: ['Digit7', 'KeyU', 'KeyJ', 'KeyM', blank('R_B4')]
			},
			{
				dy: ERGODOX_STAGGER[3],
				finger: 'middle',
				keys: ['Digit8', 'KeyI', 'KeyK', 'Comma', blank('R_B3')]
			},
			{
				dy: ERGODOX_STAGGER[2],
				finger: 'ring',
				keys: ['Digit9', 'KeyO', 'KeyL', 'Period', blank('R_B2')]
			},
			{
				dy: ERGODOX_STAGGER[1],
				finger: 'pinky',
				keys: ['Digit0', 'KeyP', 'Semicolon', 'Slash', blank('R_B1')]
			},
			{
				dy: ERGODOX_STAGGER[0],
				w: 1.5,
				finger: 'pinky',
				keys: ['Minus', 'BracketLeft', 'Quote', fn('ShiftRight', 'shift'), null]
			}
		]
	});
	right.push({ id: 'R_B0', x: 17, y: 4 + ERGODOX_STAGGER[0], hand: 'right', finger: 'pinky' });
	right.push(
		{ id: 'R_I0', code: 'Equal', x: 11, y: 0.25, hand: 'right', finger: 'index' },
		{
			id: 'R_I1',
			code: 'BracketRight',
			x: 11,
			y: 1.25,
			h: 1.5,
			hand: 'right',
			finger: 'index'
		},
		{
			id: 'R_I2',
			code: 'Backslash',
			x: 11,
			y: 2.75,
			h: 1.5,
			hand: 'right',
			finger: 'index'
		}
	);
	const rightThumb = rotated(
		[
			{ id: 'R_T0', x: 10, y: 4.5 },
			{ id: 'R_T1', x: 9, y: 4.5 },
			{ id: 'R_T2', x: 9, y: 5.5 },
			{ id: 'R_T3', x: 11, y: 5.5, h: 2, code: 'Space', legend: 'space' },
			{ id: 'R_T4', x: 10, y: 5.5, h: 2, code: 'Enter', legend: 'enter' },
			{ id: 'R_T5', x: 9, y: 6.5 }
		].map((key) => ({ ...key, hand: 'right', finger: 'thumb' })),
		-25,
		12,
		4.5
	);
	return [...left, ...leftThumb, ...right, ...rightThumb];
}

export const ERGODOX = freezeGeometry({
	id: 'ergodox',
	name: 'ErgoDox',
	family: 'split_columnar',
	keys: ergodox()
});

// =============================
// ======= 2/ Moonlander =======
// =============================

function moonlander() {
	const half = (hand, x0, order) =>
		columns({
			hand,
			x0,
			y0: 0,
			columns: order
		});
	const left = half('left', 0, [
		{
			dy: 0.25,
			finger: 'pinky',
			keys: [
				'Backquote',
				fn('Tab', 'tab'),
				fn('CapsLock', 'caps_lock'),
				fn('ShiftLeft', 'shift'),
				blank('L_B0')
			]
		},
		{ dy: 0.25, finger: 'pinky', keys: ['Digit1', 'KeyQ', 'KeyA', 'KeyZ', blank('L_B1')] },
		{ dy: 0.125, finger: 'ring', keys: ['Digit2', 'KeyW', 'KeyS', 'KeyX', blank('L_B2')] },
		{ dy: 0, finger: 'middle', keys: ['Digit3', 'KeyE', 'KeyD', 'KeyC', blank('L_B3')] },
		{ dy: 0.125, finger: 'index', keys: ['Digit4', 'KeyR', 'KeyF', 'KeyV', blank('L_B4')] },
		{ dy: 0.25, finger: 'index', keys: ['Digit5', 'KeyT', 'KeyG', 'KeyB', null] },
		{ dy: 0.25, finger: 'index', keys: [blank('L_I0'), blank('L_I1'), blank('L_I2'), null, null] }
	]);
	const right = half('right', 10, [
		{ dy: 0.25, finger: 'index', keys: [fn('Equal'), 'BracketRight', 'Backslash', null, null] },
		{ dy: 0.25, finger: 'index', keys: ['Digit6', 'KeyY', 'KeyH', 'KeyN', null] },
		{ dy: 0.125, finger: 'index', keys: ['Digit7', 'KeyU', 'KeyJ', 'KeyM', blank('R_B4')] },
		{ dy: 0, finger: 'middle', keys: ['Digit8', 'KeyI', 'KeyK', 'Comma', blank('R_B3')] },
		{ dy: 0.125, finger: 'ring', keys: ['Digit9', 'KeyO', 'KeyL', 'Period', blank('R_B2')] },
		{ dy: 0.25, finger: 'pinky', keys: ['Digit0', 'KeyP', 'Semicolon', 'Slash', blank('R_B1')] },
		{
			dy: 0.25,
			finger: 'pinky',
			keys: ['Minus', 'BracketLeft', 'Quote', fn('ShiftRight', 'shift'), blank('R_B0')]
		}
	]);
	const thumbs = (hand, keys, r, rx, ry) =>
		rotated(
			keys.map((key) => ({ ...key, hand, finger: 'thumb' })),
			r,
			rx,
			ry
		);
	return [
		...left,
		{ id: 'L_R', x: 6, y: 4.25, hand: 'left', finger: 'thumb' },
		...thumbs(
			'left',
			[
				blank('L_T0', { x: 4.5, y: 5.5, code: 'Space', legend: 'space' }),
				blank('L_T1', { x: 5.5, y: 5.5 }),
				blank('L_T2', { x: 6.5, y: 5.5 })
			],
			20,
			4.5,
			5.5
		),
		...right,
		{ id: 'R_R', x: 10, y: 4.25, hand: 'right', finger: 'thumb' },
		...thumbs(
			'right',
			[
				blank('R_T2', { x: 9.5, y: 5.5 }),
				blank('R_T1', { x: 10.5, y: 5.5 }),
				blank('R_T0', { x: 11.5, y: 5.5, code: 'Enter', legend: 'enter' })
			],
			-20,
			12.5,
			5.5
		)
	];
}

export const MOONLANDER = freezeGeometry({
	id: 'moonlander',
	name: 'Moonlander',
	family: 'split_columnar',
	keys: moonlander()
});

// ==================================
// ======= 3/ TypeMatrix 2030 =======
// ==================================

const centre = (key) => ({ ...key, hand: 'right', finger: 'index' });

export const TYPEMATRIX_2030 = freezeGeometry({
	id: 'typematrix_2030',
	name: 'TypeMatrix 2030',
	family: 'ortholinear',
	keys: [
		...row(0, 0, ['Backquote', 'Digit1', 'Digit2', 'Digit3', 'Digit4', 'Digit5']),
		centre({ id: 'Delete', code: 'Delete', legend: 'delete', x: 6, y: 0 }),
		...row(0, 7, ['Digit6', 'Digit7', 'Digit8', 'Digit9', 'Digit0', 'Minus', 'Equal']),
		...row(1, 0, [fn('Tab', 'tab'), 'KeyQ', 'KeyW', 'KeyE', 'KeyR', 'KeyT']),
		centre({ id: 'Backspace', code: 'Backspace', legend: 'backspace', x: 6, y: 1, h: 2 }),
		...row(1, 7, ['KeyY', 'KeyU', 'KeyI', 'KeyO', 'KeyP', 'BracketLeft', 'BracketRight']),
		charted({ code: 'ShiftLeft', legend: 'shift', x: 0, y: 2, h: 2 }),
		...row(2, 1, ['KeyA', 'KeyS', 'KeyD', 'KeyF', 'KeyG']),
		...row(2, 7, ['KeyH', 'KeyJ', 'KeyK', 'KeyL', 'Semicolon', 'Quote', 'Backslash']),
		...row(3, 1, ['KeyZ', 'KeyX', 'KeyC', 'KeyV', 'KeyB']),
		centre({ id: 'Enter', code: 'Enter', legend: 'enter', x: 6, y: 3 }),
		...row(3, 7, ['KeyN', 'KeyM', 'Comma', 'Period', 'Slash', fn('ShiftRight', 'shift', { w: 2 })]),
		...row(4, 0, [
			fn('ControlLeft', 'control', { w: 1.5 }),
			fn('MetaLeft', 'meta'),
			fn('AltLeft', 'alt'),
			fn('Space', 'space', { w: 6 }),
			fn('AltRight', 'alt_graph'),
			fn('ContextMenu', 'menu'),
			fn('ControlRight', 'control', { w: 1.5 })
		])
	]
});

// ======================================
// ======= 4/ Planck and Preonic ========
// ======================================

const ORTHO_HOME = [
	fn('Escape', 'escape'),
	'KeyA',
	'KeyS',
	'KeyD',
	'KeyF',
	'KeyG',
	'KeyH',
	'KeyJ',
	'KeyK',
	'KeyL',
	'Semicolon',
	'Quote'
];
const ORTHO_BOTTOM = [
	fn('ShiftLeft', 'shift'),
	'KeyZ',
	'KeyX',
	'KeyC',
	'KeyV',
	'KeyB',
	'KeyN',
	'KeyM',
	'Comma',
	'Period',
	'Slash',
	fn('Enter', 'enter')
];
const ORTHO_MODS = [
	fn('ControlLeft', 'control'),
	fn('Fn', 'fn'),
	fn('MetaLeft', 'meta'),
	fn('AltLeft', 'alt'),
	{ id: 'Lower', legend: 'layer_lower', hand: 'left', finger: 'thumb' },
	fn('Space', 'space', { w: 2 }),
	{ id: 'Raise', legend: 'layer_raise', hand: 'right', finger: 'thumb' },
	fn('ArrowLeft', 'arrow_left'),
	fn('ArrowDown', 'arrow_down'),
	fn('ArrowUp', 'arrow_up'),
	fn('ArrowRight', 'arrow_right')
];
const TOP_LETTERS = [
	'KeyQ',
	'KeyW',
	'KeyE',
	'KeyR',
	'KeyT',
	'KeyY',
	'KeyU',
	'KeyI',
	'KeyO',
	'KeyP'
];

export const PLANCK = freezeGeometry({
	id: 'ortho_4x12',
	name: 'Ortholinear 4×12 (Planck)',
	family: 'ortholinear',
	keys: [
		...row(0, 0, [fn('Tab', 'tab'), ...TOP_LETTERS, fn('Backspace', 'backspace')]),
		...row(1, 0, ORTHO_HOME),
		...row(2, 0, ORTHO_BOTTOM),
		...row(3, 0, ORTHO_MODS)
	]
});

export const PREONIC = freezeGeometry({
	id: 'ortho_5x12',
	name: 'Ortholinear 5×12 (Preonic)',
	family: 'ortholinear',
	keys: [
		...row(0, 0, [
			'Backquote',
			'Digit1',
			'Digit2',
			'Digit3',
			'Digit4',
			'Digit5',
			'Digit6',
			'Digit7',
			'Digit8',
			'Digit9',
			'Digit0',
			fn('Backspace', 'backspace')
		]),
		...row(1, 0, [fn('Tab', 'tab'), ...TOP_LETTERS, fn('Delete', 'delete')]),
		...row(2, 0, ORTHO_HOME),
		...row(3, 0, ORTHO_BOTTOM),
		...row(4, 0, ORTHO_MODS)
	]
});

// ===================================
// ======= 5/ Split columnar =========
// ===================================

const LEFT_FINGERS = ['pinky', 'pinky', 'ring', 'middle', 'index', 'index'];

/** A split half whose columns run from the outer one inwards (left) or the reverse (right). */
function splitHalf(hand, x0, columnKeys) {
	const order = hand === 'left' ? [0, 1, 2, 3, 4, 5] : [5, 4, 3, 2, 1, 0];
	return columns({
		hand,
		x0,
		y0: 0,
		columns: order.map((index) => ({
			dy: STAGGER[index] + 0.125,
			finger: LEFT_FINGERS[index],
			keys: columnKeys[index]
		}))
	});
}

const thumbKeys = (hand, keys) =>
	keys.map((key) => ({ id: key.code, ...key, hand, finger: 'thumb' }));

export const CORNE = freezeGeometry({
	id: 'split_3x6_3',
	name: 'Split 3×6+3 (Corne)',
	family: 'split_columnar',
	keys: [
		...splitHalf('left', 0, [
			[fn('Tab', 'tab'), fn('ControlLeft', 'control'), fn('ShiftLeft', 'shift')],
			['KeyQ', 'KeyA', 'KeyZ'],
			['KeyW', 'KeyS', 'KeyX'],
			['KeyE', 'KeyD', 'KeyC'],
			['KeyR', 'KeyF', 'KeyV'],
			['KeyT', 'KeyG', 'KeyB']
		]),
		...thumbKeys('left', [
			fn('MetaLeft', 'meta', { x: 3.5, y: 3.625 }),
			{ id: 'L_Lower', legend: 'layer_lower', x: 4.5, y: 3.625 }
		]),
		...rotated(thumbKeys('left', [fn('Space', 'space', { x: 5.6, y: 3.625 })]), 15, 5.6, 3.625),
		...splitHalf('right', 8.5, [
			[fn('Backspace', 'backspace'), 'Quote', fn('Escape', 'escape')],
			['KeyP', 'Semicolon', 'Slash'],
			['KeyO', 'KeyL', 'Period'],
			['KeyI', 'KeyK', 'Comma'],
			['KeyU', 'KeyJ', 'KeyM'],
			['KeyY', 'KeyH', 'KeyN']
		]),
		...rotated(thumbKeys('right', [fn('Enter', 'enter', { x: 7.9, y: 3.625 })]), -15, 8.9, 3.625),
		...thumbKeys('right', [
			{ id: 'R_Raise', legend: 'layer_raise', x: 9, y: 3.625 },
			fn('AltRight', 'alt_graph', { x: 10, y: 3.625 })
		])
	]
});

export const LILY58 = freezeGeometry({
	id: 'split_4x6_5',
	name: 'Split 4×6+5 (Lily58, Sofle)',
	family: 'split_columnar',
	keys: [
		...splitHalf('left', 0, [
			['Backquote', fn('Tab', 'tab'), fn('ControlLeft', 'control'), fn('ShiftLeft', 'shift')],
			['Digit1', 'KeyQ', 'KeyA', 'KeyZ'],
			['Digit2', 'KeyW', 'KeyS', 'KeyX'],
			['Digit3', 'KeyE', 'KeyD', 'KeyC'],
			['Digit4', 'KeyR', 'KeyF', 'KeyV'],
			['Digit5', 'KeyT', 'KeyG', 'KeyB']
		]),
		{ id: 'BracketLeft', code: 'BracketLeft', x: 6, y: 3.5, hand: 'left', finger: 'index' },
		...thumbKeys('left', [
			fn('AltLeft', 'alt', { x: 2.5, y: 4.625 }),
			fn('MetaLeft', 'meta', { x: 3.5, y: 4.625 }),
			{ id: 'L_Lower', legend: 'layer_lower', x: 4.5, y: 4.625 }
		]),
		...rotated(thumbKeys('left', [fn('Space', 'space', { x: 5.6, y: 4.625 })]), 15, 5.6, 4.625),
		{ id: 'BracketRight', code: 'BracketRight', x: 8, y: 3.5, hand: 'right', finger: 'index' },
		...splitHalf('right', 9, [
			['Minus', 'Backslash', 'Quote', fn('ShiftRight', 'shift')],
			['Digit0', 'KeyP', 'Semicolon', 'Slash'],
			['Digit9', 'KeyO', 'KeyL', 'Period'],
			['Digit8', 'KeyI', 'KeyK', 'Comma'],
			['Digit7', 'KeyU', 'KeyJ', 'KeyM'],
			['Digit6', 'KeyY', 'KeyH', 'KeyN']
		]),
		...rotated(thumbKeys('right', [fn('Enter', 'enter', { x: 8.4, y: 4.625 })]), -15, 9.4, 4.625),
		...thumbKeys('right', [
			{ id: 'R_Raise', legend: 'layer_raise', x: 9.5, y: 4.625 },
			fn('Backspace', 'backspace', { x: 10.5, y: 4.625 }),
			fn('MetaRight', 'meta', { x: 11.5, y: 4.625 })
		])
	]
});

// ======================================
// ======= 6/ Kinesis Advantage =========
// ======================================

const KINESIS_STAGGER = [0.5, 0.5, 0.25, 0, 0.25, 0.375];

function kinesisHalf(hand, x0, columnKeys) {
	const order = hand === 'left' ? [0, 1, 2, 3, 4, 5] : [5, 4, 3, 2, 1, 0];
	return columns({
		hand,
		x0,
		y0: 0,
		columns: order.map((index) => ({
			dy: KINESIS_STAGGER[index],
			w: index === 0 ? 1.25 : 1,
			finger: LEFT_FINGERS[index],
			keys: columnKeys[index]
		}))
	});
}

export const KINESIS_ADVANTAGE = freezeGeometry({
	id: 'kinesis_advantage',
	name: 'Kinesis Advantage',
	family: 'split_columnar',
	keys: [
		...kinesisHalf('left', 0, [
			['Equal', fn('Tab', 'tab'), fn('CapsLock', 'caps_lock'), fn('ShiftLeft', 'shift'), null],
			['Digit1', 'KeyQ', 'KeyA', 'KeyZ', 'Backquote'],
			['Digit2', 'KeyW', 'KeyS', 'KeyX', 'IntlBackslash'],
			['Digit3', 'KeyE', 'KeyD', 'KeyC', fn('ArrowLeft', 'arrow_left')],
			['Digit4', 'KeyR', 'KeyF', 'KeyV', fn('ArrowRight', 'arrow_right')],
			['Digit5', 'KeyT', 'KeyG', 'KeyB', null]
		]),
		...thumbKeys('left', [
			fn('ControlLeft', 'control', { x: 7.25, y: 5 }),
			fn('AltLeft', 'alt', { x: 8.25, y: 5 }),
			fn('Backspace', 'backspace', { x: 6.25, y: 6, h: 2 }),
			fn('Delete', 'delete', { x: 7.25, y: 6, h: 2 }),
			fn('Home', 'home', { x: 8.25, y: 6 }),
			fn('End', 'end', { x: 8.25, y: 7 })
		]),
		...thumbKeys('right', [
			fn('MetaRight', 'meta', { x: 11.75, y: 5 }),
			fn('ControlRight', 'control', { x: 12.75, y: 5 }),
			fn('PageUp', 'page_up', { x: 11.75, y: 6 }),
			fn('PageDown', 'page_down', { x: 11.75, y: 7 }),
			fn('Enter', 'enter', { x: 12.75, y: 6, h: 2 }),
			fn('Space', 'space', { x: 13.75, y: 6, h: 2 })
		]),
		...kinesisHalf('right', 14.75, [
			['Minus', 'Backslash', 'Quote', fn('ShiftRight', 'shift'), null],
			['Digit0', 'KeyP', 'Semicolon', 'Slash', 'BracketRight'],
			['Digit9', 'KeyO', 'KeyL', 'Period', 'BracketLeft'],
			['Digit8', 'KeyI', 'KeyK', 'Comma', fn('ArrowDown', 'arrow_down')],
			['Digit7', 'KeyU', 'KeyJ', 'KeyM', fn('ArrowUp', 'arrow_up')],
			['Digit6', 'KeyY', 'KeyH', 'KeyN', null]
		])
	]
});

// =========================================
// ======= 7/ Ergo-L's « ergo » board =======
// =========================================

// Columns aligned, the halves a column apart, the thumbs on the space row:
// the ortholinear board Ergo-L's site draws next to ISO and ANSI.
export const ERGO = freezeGeometry({
	id: 'ergo',
	name: 'Ergo (ortholinear, Ergo-L)',
	family: 'ortholinear',
	keys: [
		...row(0, 0, ['Backquote', 'Digit1', 'Digit2', 'Digit3', 'Digit4', 'Digit5']),
		...row(0, 7, ['Digit6', 'Digit7', 'Digit8', 'Digit9', 'Digit0', 'Minus']),
		...row(1, 0, [fn('Tab', 'tab'), 'KeyQ', 'KeyW', 'KeyE', 'KeyR', 'KeyT']),
		...row(1, 7, ['KeyY', 'KeyU', 'KeyI', 'KeyO', 'KeyP', 'BracketLeft']),
		...row(2, 1, ['KeyA', 'KeyS', 'KeyD', 'KeyF', 'KeyG']),
		...row(2, 7, ['KeyH', 'KeyJ', 'KeyK', 'KeyL', 'Semicolon', 'Quote']),
		...row(3, 0, ['IntlBackslash', 'KeyZ', 'KeyX', 'KeyC', 'KeyV', 'KeyB']),
		...row(3, 7, ['KeyN', 'KeyM', 'Comma', 'Period', 'Slash', 'BracketRight']),
		...row(4, 2.5, [
			fn('MetaLeft', 'meta'),
			fn('AltLeft', 'alt'),
			fn('Space', 'space', { w: 1.5 })
		]),
		...row(4, 7, [fn('AltRight', 'alt_graph', { w: 1.5 }), fn('ShiftRight', 'shift')])
	]
});
