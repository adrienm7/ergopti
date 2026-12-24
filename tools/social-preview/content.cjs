// tools/social-preview/content.cjs

/**
 * ==============================================================================
 * MODULE: Social Preview Content
 * DESCRIPTION:
 * What the social preview picture says and shows: its title, its three cards,
 * its colors and its keyboard. This is the file to edit; the drawing is in
 * page.cjs, board.cjs and preview.css.
 *
 * FEATURES & RATIONALE:
 * 1. The names of the products come from manifest/products.json, and the
 *    letters of the keyboard from the layout's registry file (board.cjs), so a
 *    rename or a new version of the layout shows here with the next render.
 * 2. The finger colors are the picture's own: the website's board tints a
 *    translucent face with softer hues, which read as gray under this light.
 * ==============================================================================
 */

'use strict';

const paths = require('#paths');
const products = require('#products');
const site = require(paths.abs('tools', 'site-seo', 'seo.config.json'));

const BRAND = products.name('layout', 'display');

/** The title: the word between start and end leans, under a blue glow. */
const TITLE = { start: 'Type like ', magic: 'magic', end: '.' };

/** The picture's colors, each one a CSS variable of preview.css. */
const COLORS = {
	night: '#07060f',
	panel: '#0a0912',
	ink: '#ffffff',
	shade: '#000000',
	star: '#f4c025',
	wrong: '#ff5a5f',
	right: '#3fd673',
	dot: '#ff2447',
	'bubble-ink': '#1a1030',
	'bubble-key': '#7b3be0',
	'ai-badge': '#a63dff',
	board: '#0d0b16',
	footer: '#b9b9c9',
	site: '#5fd8ff',
	'other-layout': '#b9bccb',
	'other-heat': '#d5d7e6',
	'other-bar': '#8d91a8'
};

/** The glows behind the title, and behind its word alone: [color, place in percent]. */
const GRADIENTS = {
	glow: [
		['#ff1f3d', 10],
		['#ff2c6e', 40],
		['#ff6fae', 52],
		['#4fb4ff', 58],
		['#2f9bff', 100]
	],
	'magic-glow': [
		['transparent', 55],
		['#1e9bff', 59]
	]
};

/** The sparkles around the word: place of the left edge and of the top, size, color. */
const SPARKLES = [
	[920.5, 122.5, 27, '#bfe6ff'],
	[951, 147, 14, '#ffffff'],
	[907.5, 112.5, 11, '#ffb3dd'],
	[957.5, 119.5, 9, '#ffffff'],
	[829.5, 124.5, 17, '#ffffff'],
	[811.5, 115.5, 9, '#ffb3dd'],
	[853, 113, 10, '#bfe6ff']
];

/** One color per finger, from the left little finger to the right one. */
const FINGERS = {
	leftLittle: '#14a83a',
	leftRing: '#e0a800',
	leftMiddle: '#ee6c12',
	leftIndex: '#e5302f',
	rightIndex: '#d62f86',
	rightMiddle: '#8b3be0',
	rightRing: '#0a84d6',
	rightLittle: '#0a9c92'
};

/** The same fingers, brighter, on the small keyboard and the heat map of the cards. */
const BRIGHT_FINGERS = {
	leftLittle: '#22d05a',
	leftRing: '#ffcb1f',
	leftMiddle: '#ff8b24',
	leftIndex: '#ff4d4a',
	rightIndex: '#ff4fae',
	rightMiddle: '#a866ff',
	rightRing: '#36a6ff',
	rightLittle: '#1ccfc0'
};

/** The finger of each column of letters, from the left. */
const COLUMNS = [
	...['leftLittle', 'leftRing', 'leftMiddle', 'leftIndex', 'leftIndex'],
	...['rightIndex', 'rightIndex', 'rightMiddle', 'rightRing'],
	...['rightLittle', 'rightLittle', 'rightLittle']
];

/** The keys no letter finger types, and the light they give. */
const OTHER_KEYS = '#5a6279';
const OTHER_LIGHT = '#7d869f';

/**
 * The rows drawn, from the digits to the space bar: physical keys (keyviz
 * codes) between keys with a drawn label. The Enter key (board.cjs) closes the
 * rows without a last key.
 */
const ROWS = [
	{
		first: { code: 'IntlBackslash', width: 1, finger: 'leftLittle' },
		codes: [
			...['Digit1', 'Digit2', 'Digit3', 'Digit4', 'Digit5', 'Digit6'],
			...['Digit7', 'Digit8', 'Digit9', 'Digit0', 'Minus', 'Equal']
		],
		last: { label: '⌫', width: 2 }
	},
	{
		first: { label: '⇥', width: 1.5 },
		codes: [
			...['KeyQ', 'KeyW', 'KeyE', 'KeyR', 'KeyT', 'KeyY'],
			...['KeyU', 'KeyI', 'KeyO', 'KeyP', 'BracketLeft', 'BracketRight']
		]
	},
	{
		first: { label: '⇪', width: 1.75 },
		codes: [
			...['KeyA', 'KeyS', 'KeyD', 'KeyF', 'KeyG', 'KeyH'],
			...['KeyJ', 'KeyK', 'KeyL', 'Semicolon', 'Quote', 'Backslash']
		]
	},
	{
		first: { label: '⇧', width: 1.25 },
		codes: [
			...['Backquote', 'KeyZ', 'KeyX', 'KeyC', 'KeyV', 'KeyB'],
			...['KeyN', 'KeyM', 'Comma', 'Period', 'Slash']
		],
		last: { label: '⇧', width: 2.75 }
	}
];

/** The widths of the row of the space bar. */
const BOTTOM_ROW = [1.25, 1.25, 1.25, 6.25, 1.25, 1.25, 1.25, 1.25];

/** The home keys: the row of ROWS, their columns, and the two that have a mark to feel. */
const HOME = { row: 2, columns: [0, 1, 2, 3, 6, 7, 8, 9], marks: [3, 6] };

/** A card's hue, and the deeper one of its light. */
const HUES = {
	layout: { hue: '#ffcf0d', light: '#ffcf0d' },
	app: { hue: '#dba6ff', light: '#b244ff' },
	lab: { hue: '#5fd8ff', light: '#0ab0ff' }
};

/**
 * The cards. look is the card's own rules in preview.css; demo.kind is one of
 * page.cjs's DEMOS; a group is one titled column of [icon, words], where « & »
 * wears the card's hue. The AI works offline and online: say what it does for
 * typing, not where it runs. No count of hotstrings either, it changes over
 * time.
 */
const CARDS = [
	{
		look: 'layout',
		name: BRAND,
		icon: 'keyboard',
		promise: 'French & English layout',
		...HUES.layout,
		demo: { kind: 'keyboard' },
		groups: [
			{
				title: 'Comfort',
				features: [
					['alternate', 'Hand alternation'],
					['rolls', 'Max rolls'],
					['travel', 'Minimal travel'],
					['finger', 'Almost no same-finger bigrams']
				]
			},
			{
				title: 'Code',
				features: [
					['digits', 'Direct digits'],
					['code', 'AltGr symbols'],
					['leftHand', 'Ctrl+ZXCV on left']
				]
			}
		]
	},
	{
		look: 'app',
		name: products.name('app', 'display'),
		icon: 'app',
		promise: 'Type less, in any app, with any layout',
		// A curve without a figure: nobody's speed is promised.
		curve: 'Your speed',
		...HUES.app,
		demo: {
			kind: 'typing',
			hotstring: { typed: 'btw', replaced: 'by the way' },
			correction: { typed: 'recieve', wrong: 'ie', corrected: 'receive' },
			prediction: {
				typed: 'See you',
				offered: 'tomorrow at noon',
				by: 'AI',
				key: 'Tab',
				does: 'to accept'
			}
		},
		groups: [
			{
				title: 'Write',
				features: [
					['text', 'Hotstrings'],
					['correct', 'Autocorrection'],
					['ai', 'AI predictions'],
					['form', 'Form filling']
				]
			},
			{
				title: 'Control',
				features: [
					['hold', 'Tap-holds'],
					['layers', 'Layers'],
					['shortcut', 'Shortcuts'],
					['trackpad', 'Gestures']
				]
			},
			{
				title: 'Track',
				features: [
					['speed', 'Typing speed'],
					['words', 'Words you type'],
					['progress', 'Daily progress'],
					['time', 'Time per app']
				]
			}
		]
	},
	{
		// What the Lab is for, in the maintainer's words, not its product name.
		name: 'Layout Lab',
		look: 'lab',
		icon: 'flask',
		promise: 'Build your own layout',
		...HUES.lab,
		demo: {
			kind: 'heatMaps',
			layouts: [
				{ words: 'My layout', share: 0.92, own: true },
				{ words: 'QWERTY', share: 0.42, rows: ['QWERTYUIOP', 'ASDFGHJKL;', 'ZXCVBNM,./'] }
			]
		},
		groups: [
			{
				title: 'Design & learn',
				features: [
					['edit', 'Create & modify'],
					['compare', 'Analyze & compare'],
					['optimize', 'Optimize'],
					['practice', 'Practice']
				]
			}
		]
	}
];

/** The line under the cards: what it is, where it runs, where to find it. */
const FOOTER = {
	promise: 'Free, open source, no telemetry',
	systems: ['Windows', 'macOS', 'Linux'],
	address: new URL(site.origin).hostname
};

/** Each character's share of a common English text, in percent: how bright its key is. */
const LETTER_SHARES = {
	E: 12.7,
	T: 9.06,
	A: 8.17,
	O: 7.51,
	I: 6.97,
	N: 6.75,
	S: 6.33,
	H: 6.09,
	R: 5.99,
	D: 4.25,
	L: 4.03,
	C: 2.78,
	U: 2.76,
	M: 2.41,
	W: 2.36,
	F: 2.23,
	G: 2.02,
	Y: 1.97,
	P: 1.93,
	B: 1.49,
	V: 0.98,
	K: 0.77,
	J: 0.15,
	X: 0.15,
	Q: 0.095,
	Z: 0.074,
	'.': 0.63,
	',': 0.63
};

module.exports = {
	BRAND,
	TITLE,
	COLORS,
	GRADIENTS,
	SPARKLES,
	FINGERS,
	BRIGHT_FINGERS,
	COLUMNS,
	OTHER_KEYS,
	OTHER_LIGHT,
	ROWS,
	BOTTOM_ROW,
	HOME,
	LETTER_SHARES,
	CARDS,
	FOOTER
};
