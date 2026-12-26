// tools/test/svelte-site/support/video-fixtures.cjs

/**
 * ==============================================================================
 * MODULE: Video Scene Fixtures
 * DESCRIPTION:
 * Fixed driver data and the stand-ins for the drawing components, so a scene
 * test sees exactly what the scene passes to each of them.
 * ==============================================================================
 */

'use strict';

const repoPaths = require('../../../lib/repo-paths.cjs');
const products = require('../../../lib/product/products.cjs');
const { load, host, specifier } = require('./video-harness.cjs');

/** The folder of public/ and of the site media that the video scripts spell. */
const PUBLISHED_FOLDER = products.manifest.products.app.former[0].folder;

const facts = () => ({
	actions: { windows: 173, macos: 150 },
	aiModels: 110,
	aiModelProviders: 12,
	apiProviders: 7,
	locales: 21,
	gestureSlots: 26,
	llm: { numPredictions: 3, debounceMs: 500 }
});

const tooltip = () => ({
	layout: { corner_radius: 8, pad_x: 10, pad_y: 6, line_spacing: 4 },
	colors: {
		bg_hex: '#101010',
		border_alpha_ahk: 0.2,
		dim_hex: '#111111',
		sep_alpha_ahk: 0.3,
		label_hex: '#222222'
	},
	tint: { saturation: 0.5, lightness: 0.25 },
	llm_colors: {
		unsel_gray_hex: '#333333',
		cursor_hex: '#444444',
		corr_sel_hex: '#555555',
		nw_sel_hex: '#666666'
	},
	llm_ui: { active_prefix: '> ' },
	positioning: { caret_offset_x: 6, caret_offset_y: 4 },
	accent_colors: { hotstring_personal: { red: 0.2, green: 0.5, blue: 1 } }
});

const shortcuts = () =>
	['teleport_mouse', 'select_line', 'uppercase_selection', 'pick_color', 'copy_selected_path'].map(
		(action, i) => ({
			action,
			label: `S:${action} [x]`,
			windows: `Win + ${i}`,
			macos: action === 'select_line' ? null : { keys: `Ctrl + ${i}`, label: `M${i}` }
		})
	);

const hotstrings = () => ({
	chatgpt: { output: 'ChatGPT', category: 'c', color: '#aa0000' },
	youtube: { output: 'YouTube', category: 'c', color: '#aa0000' },
	'ecq★': { output: 'est-ce que', category: 'm', color: '#e53935' },
	'(for all)★': { output: '∀', category: 'm', color: '#e53935' },
	'< = >★': { output: '⇔', category: 'm', color: '#e53935' },
	'pex★': { output: 'par exemple', category: 'm', color: '#e53935' }
});

/** A small driver-data.json, in the shape prepare.mjs writes. */
const driverData = () => ({
	facts: facts(),
	tooltip: tooltip(),
	webviews: [
		{ id: 'editor', width: 400, height: 300 },
		{ id: 'other', width: 10, height: 20 }
	],
	tapHolds: [],
	windowsActions: Array.from({ length: 90 }, (_, i) => ({
		id: `a${i}`,
		label: `Action ${i}`
	})).concat(
		[
			'llm_tone_more_formal',
			'llm_translate_selection',
			'llm_tone_more_familiar',
			'llm_screen_region',
			'llm_screen_error',
			'llm_agent_command'
		].map((id) => ({ id, label: `L:${id} [configurable]` }))
	),
	tapHoldCatalog: [
		'space',
		'lctrl',
		'cmd_left',
		'command',
		'option',
		'alt_right',
		'win',
		'shift',
		'tab'
	].map((id) => ({ id, name: `N:${id}` })),
	tapHoldOptions: { taps: ['t0', 't1', 't2', 't3', 't4'], holds: ['h0', 'h1', 'h2'] },
	wrapSymbols: {
		label: 'Wrap label',
		groups: Array.from({ length: 6 }, (_, g) => ({
			label: `G${g}`,
			pairs: Array.from({ length: 7 }, (_, p) => ({ left: ` <${g}${p} `, right: ` ${g}${p}>` }))
		}))
	},
	menu: [],
	product: { name: 'Prod', route: 'prod-route' },
	bestOf: [],
	navLayer: [],
	shortcuts: shortcuts(),
	hotstrings: hotstrings()
});

const timeline = () => ({
	fps: 30,
	transitionFrames: 15,
	scenes: [
		{ id: 'hook', seconds: 2 },
		{ id: 'menu', seconds: 3.01, film: false },
		{ id: 'real', seconds: 10 },
		{ id: 'outro', seconds: 4.02, film: true },
		{ id: 'private', seconds: 1 }
	]
});

const clips = () => ({
	system: 'Windows 11',
	aspect: '16 / 9',
	clips: [
		{
			file: 'a.mp4',
			caption: 'First',
			segments: [
				[1, 2.01],
				[3, 5]
			]
		},
		{ file: 'b.mp4', caption: 'Second', segments: [[0.5, 1.02]] }
	]
});

/** lib/data.ts and lib/motion.ts over fixed data. */
function libraries(data = driverData(), line = timeline()) {
	const stubs = {
		[specifier('lib/data.ts', repoPaths.rel('video', '_generated/driver-data.json'))]: data,
		[specifier('lib/data.ts', repoPaths.rel('video', 'catalog/common/timeline.json'))]: line
	};
	return { data: load('lib/data.ts', { stubs }), motion: load('lib/motion.ts') };
}

/**
 * The imports of a scene: real lib/ and typing engine, every drawing component
 * replaced by a node carrying its props.
 */
function sceneStubs(data, line) {
	const lib = libraries(data, line);
	const typewriter = load('components/Typewriter.tsx', {
		stubs: { '../lib/data': lib.data, '../styles': styles, './Tooltips': {} }
	});
	const named = (...names) => Object.fromEntries(names.map((n) => [n, host(n)]));
	return {
		'../lib/data': lib.data,
		'../lib/motion': lib.motion,
		'../styles': styles,
		'../components/Caption': named('Caption'),
		'../components/Cursor': named('Cursor'),
		'../components/DriverWindow': named('DriverWindow'),
		'../components/Keycap': named('Keycap', 'Pill'),
		'../components/KeyvizBoard': named('KeyvizBoard'),
		'../components/OsWindow': named('OsWindow'),
		'../components/Sound': named('Sfx', 'KeySounds', 'Soundtrack'),
		'../components/Tooltips': named('PredictionTooltip', 'DriverTooltip'),
		'../components/Typewriter': { ...typewriter, TypedText: host('TypedText') }
	};
}

const styles = {
	SANS: 'sans',
	MONO: 'mono',
	BG_CLASS: 'bg',
	TOKENS_CLASS: 'tokens',
	NAME_GRADIENT_CLASS: 'gradient'
};

module.exports = {
	PUBLISHED_FOLDER,
	driverData,
	timeline,
	clips,
	libraries,
	sceneStubs,
	styles
};
