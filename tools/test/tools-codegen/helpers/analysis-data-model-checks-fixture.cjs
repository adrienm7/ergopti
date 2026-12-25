// tools/test/tools-codegen/helpers/analysis-data-model-checks-fixture.cjs

/**
 * ==============================================================================
 * MODULE: Layout Analysis Data Codegen, Model Checks
 * DESCRIPTION:
 * codegen-layout-analysis-data-js.cjs refuses a model, a board set or analyser
 * constants the engine could not measure with. Each refusal is exercised on a
 * small fixture, with the neighbouring value it must accept.
 * ==============================================================================
 */

'use strict';

const { load } = require('./memory-sandbox.cjs');
const repoPaths = require('../../../lib/repo-paths.cjs');
const { shared } = require('../../../lib/paths.cjs');
const KeyboardForms = require('../../../lib/layouts/keyboard-forms.cjs');

const catalog = (name) => repoPaths.abs('analyzer', 'catalog', 'common', name);

const PHYSICAL = shared('layouts', 'data', 'keycodes', 'physical_keys.json');

const EXPOSED = [
	'fingeredCodes',
	'buildGeometry',
	'buildScancodes',
	'buildBoards',
	'checkKeyboardFormats',
	'checkRequiredCharacters',
	'checkSimilarMarkGap',
	'checkChangePenalty',
	'checkThumbKeys',
	'checkBoardOnlyKeys',
	'checkIdealLoad',
	'checkAnalysers',
	'buildAnalysers',
	'keycraftReferenceLayouts'
];

/** The generator's functions, reading the given fixtures. */
function codegen(fixtures = {}, derivedForms = null) {
	const files = {};
	for (const [file, value] of Object.entries(fixtures)) files[file] = JSON.stringify(value);
	const modules = {};
	// The real reader, fed the fixture boards instead of keyboard_forms.json.
	if (derivedForms)
		modules['../../lib/layouts/keyboard-forms.cjs'] = {
			...KeyboardForms,
			readForms: (registryData) => KeyboardForms.readForms(registryData, derivedForms)
		};
	return load('layouts/codegen-layout-analysis-data-js.cjs', { files, modules, expose: EXPOSED })
		.internals;
}

// =================================
// =================================
// ======= 1/ Keys and Boards ======
// =================================
// =================================

const keyboardsModel = () => ({
	fingerings: { standard: { KeyA: 'lp', Enter: 'rp' } },
	keyboards: {
		iso: { geometry: 'iso' },
		grid: { geometry: 'ortho' },
		plain: {},
		jis: { geometry: 'jis', extra_fingers: { IntlYen: 'rp', KeyA: 'lp' } }
	}
});

const registry = () => ({
	forms: ['ansi', 'iso'],
	keys: {
		KeyA: {
			ahk: 'SC01E',
			geometry: {
				iso: { row: 2, col: 1.75, width: 1 },
				ansi: { row: 2, col: 1.5, width: 1 }
			}
		},
		Enter: {
			ahk: 'SC01C',
			geometry: {
				iso: { row: 1, col: 13.5, width: 1.5, height: 2, bottom_col: 13.75, bottom_width: 1.25 },
				ansi: { row: 2, col: 12.75, width: 2.25, height: 1 }
			}
		},
		IntlYen: { ahk: 'SC07D', geometry: { iso: { row: 0, col: 13, width: 1 } } }
	}
});

const forms = () => ({
	schema_version: 1,
	forms: {
		jis: { base: 'ansi', absent: ['KeyA'], keys: { IntlYen: { row: 0, col: 14, width: 1 } } }
	}
});

const boardSet = () => ({
	boards: {
		split: {
			keys: {
				A: { x: 0, y: 0, row: 1, w: 1 },
				B: { x: 1, y: 0, row: 1, w: 1 },
				Shift: { x: 2, y: 0, row: 2, w: 1 }
			},
			fingers: { A: 'lt', B: 'rp', Shift: 'lt' },
			home_keys: { lt: 'A', rp: 'B' },
			outer_keys: ['B'],
			left_thumb_typing_keys: ['A']
		}
	}
});

const boardModel = () => ({
	keyboards: { split: { board: 'split' }, iso: {} },
	fingers: ['lt', 'rp'],
	modifier_keys: { shift: 'Shift' }
});

// ==================================
// ==================================
// ======= 2/ Model Settings ========
// ==================================
// ==================================

const formatModel = () => ({
	keyboard_blocks: { numpad: ['KeyA'], arrows: ['Enter'] },
	keyboard_formats: [
		{ id: 'full', hides: [] },
		{ id: 'tkl', hides: ['numpad'] }
	],
	default_keyboard_format: 'tkl'
});

const ALPHABET = 'abcdefghijklmnopqrstuvwxyz';

const REQUIRED = ` ${ALPHABET}${ALPHABET.toUpperCase()}`;

const penalty = () => ({
	presets: { free: 0, strict: 10 },
	default_preset: 'strict',
	max_weight: 10,
	default_limit: 0
});

const thumbModel = () => ({
	thumb_keys: ['Space', 'LT1'],
	thumb_rest_keys: ['Space'],
	mod_tap_thumb_keys: ['LT1'],
	board_only_keys: ['LT1'],
	fingerings: { standard: { KeyA: 'lp' } },
	keyboards: { split: { board: 'split' }, jis: { extra_fingers: { Space: 'rt' } }, iso: {} }
});

const thumbFixtures = (fingers = { LT1: 'lt', KeyA: 'lp' }) => ({
	[PHYSICAL]: { keys: { Space: {}, KeyA: {} } },
	[catalog('board_geometries.json')]: { boards: { split: { fingers } } }
});

const boardOnlyModel = () => ({
	board_only_keys: ['LT1', 'LT2', 'K1'],
	thumb_keys: ['LT1'],
	idle_thumb_keys: ['LT2'],
	fingerings: { standard: { KeyA: 'lp' } },
	keyboards: { jis: { extra_fingers: { IntlYen: 'rp' } } }
});

const boardOnlyFixtures = (fingers = { LT1: 'lt', LT2: 'lt', K1: 'lp' }, more = {}) => ({
	[PHYSICAL]: { keys: { KeyA: {} } },
	[catalog('board_geometries.json')]: {
		boards: { split: { fingers }, other: { fingers: more } }
	}
});

const LOAD = {
	lp: 7.9,
	lr: 10,
	lm: 16,
	li: 16.1,
	rp: 5,
	rr: 15,
	rm: 15,
	ri: 15
};

// =============================
// =============================
// ======= 3/ Analysers ========
// =============================
// =============================

const analyser = () => ({
	name: 'n',
	url: 'u',
	revision: 'r',
	licence: 'l',
	fidelity: { tables: 'close', text: 'exact' },
	better: 'lower',
	unit: '%',
	model: {}
});

const keys42 = 'é'.repeat(42);

const references = (count) =>
	Array.from({ length: count }, (_, i) => ({
		name: `L${i}`,
		type: 't',
		keys: keys42,
		ignored: true
	}));

module.exports = {
	catalog,
	PHYSICAL,
	codegen,
	keyboardsModel,
	registry,
	forms,
	boardSet,
	boardModel,
	formatModel,
	REQUIRED,
	penalty,
	thumbModel,
	thumbFixtures,
	boardOnlyModel,
	boardOnlyFixtures,
	LOAD,
	analyser,
	keys42,
	references
};
