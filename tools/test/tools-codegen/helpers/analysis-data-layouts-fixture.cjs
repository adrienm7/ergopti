// tools/test/tools-codegen/helpers/analysis-data-layouts-fixture.cjs

/**
 * ==============================================================================
 * MODULE: Layout Analysis Data Codegen, Layout Library
 * DESCRIPTION:
 * How codegen-layout-analysis-data-js.cjs turns registry layouts, alphabetic
 * blocks and whole layouts into library entries: which cell every character
 * ends on, how dead keys compose, who is credited, and what is refused.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');
const { load } = require('./memory-sandbox.cjs');
const repoPaths = require('../../../lib/repo-paths.cjs');

const catalog = (name) => repoPaths.abs('analyzer', 'catalog', 'common', name);

const EXPOSED = [
	'fromComposer',
	'fromAlphaBlock',
	'fromWholeRows',
	'loadFormats',
	'checkNotImported',
	'licenceCheck',
	'creditFrom',
	'credit',
	'buildLibrary'
];

/** The generator's functions, reading the given fixtures. */
function codegen(files = {}, modules = {}) {
	return load('layouts/codegen-layout-analysis-data-js.cjs', { files, modules, expose: EXPOSED })
		.internals;
}

/** Values built inside the engine's sandbox, as plain objects of this realm. */
const { Composer } = require('../../lib/editor-mutation-composer.cjs');

const plain = (value) => JSON.parse(JSON.stringify(value));

// ====================================
// ====================================
// ======= 1/ Alphabetic Blocks =======
// ====================================
// ====================================

const QWERTY = {
	Backquote: ['`', '~'],
	Digit1: ['1', '!'],
	Digit2: ['2', '@'],
	Digit3: ['3', '#'],
	Digit4: ['4', '$'],
	Digit5: ['5', '%'],
	Digit6: ['6', '^'],
	Digit7: ['7', '&'],
	Digit8: ['8', '*'],
	Digit9: ['9', '('],
	Digit0: ['0', ')'],
	Minus: ['-', '_'],
	Equal: ['=', '+'],
	KeyQ: ['q', 'Q'],
	KeyW: ['w', 'W'],
	KeyE: ['e', 'E'],
	Slash: ['/', '?'],
	Quote: ["'", '"'],
	BracketLeft: ['[', '{']
};

const block = (keys) => ({
	id: 'b',
	name: 'Block',
	language: 'en',
	fingering: 'angle',
	source: 'src',
	keys
});

// ================================
// ================================
// ======= 2/ Whole Layouts =======
// ================================
// ================================

const CODES = ['KeyA', 'KeyB', 'KeyC'];

const whole = (rows, more = {}) => ({
	id: 'w',
	name: 'Whole',
	language: 'de',
	fingering: 'f',
	source: 's',
	rows,
	...more
});

/** Runs a whole-layout entry through the generator with the real accent table. */
function fromRows(entry) {
	const api = codegen();
	return api.fromWholeRows(entry, CODES, api.loadFormats());
}

// ===============================
// ===============================
// ======= 3/ Attribution ========
// ===============================
// ===============================

const libraryMeta = () => ({
	licences: { mit: {} },
	sources: {
		col: { name: 'Collection', licence_id: 'mit', reencoded: false },
		none: { name: 'Other', licence_id: null, reencoded: true }
	},
	not_imported: [{ source: 'col', source_path: 'p', reason: 'r', same_as: 'b' }]
});

// ================================
// ================================
// ======= 4/ Whole Library =======
// ================================
// ================================

const REGISTRY = path.join(repoPaths.REPO_ROOT, 'fixture-registry');

/** A composer source that types one letter, and a dead key on the other. */
const composerSource = (id) => ({
	id,
	name: id,
	cells: {
		KeyA: { base: { text: 'a' }, shift: { text: 'A' }, command: { text: 'a' } },
		KeyB: {
			base: { dead: { action: 'hat' } },
			command: { text: 'z' }
		}
	},
	actions: { hat: { none: { next: 'circ' } } },
	compositions: { circ: { a: { output: 'â' } } },
	terminators: { circ: '^' }
});

const model = {
	fingerings: { standard: { KeyA: 'lp', KeyB: 'lr', ShiftLeft: 'lp' } },
	modifier_keys: { shift: 'ShiftLeft' },
	thumb_keys: [],
	board_only_keys: [],
	keyboards: { jis: { extra_fingers: { IntlRo: 'rp' } } }
};

const composer = () => ({
	Composer,
	INDEX: {
		layouts: [
			{ id: 'reg', name: 'Registry', family: 'fam', geometry: 'iso' },
			{ id: 'flat', name: 'Flat', family: 'other' },
			{ id: 'dl', name: 'Download only', distribution: 'download' }
		]
	},
	SOURCES: Object.fromEntries(
		['reg', 'flat', 'qwerty', 'azerty'].map((id) => [id, composerSource(id)])
	),
	REFERENCE: {
		qwerty: { name: 'QWERTY', rows: QWERTY },
		azerty: { name: 'AZERTY', rows: {} }
	}
});

const library = () => ({
	licences: { mit: {} },
	sources: { col: { name: 'Collection', licence_id: 'mit', reencoded: false } },
	layouts: [
		{ ...block({ KeyQ: 'z' }), id: 'blk', source: 'col', fingering: undefined },
		{ ...whole({ IntlRo: ['r', null, null, null] }), id: 'rows', source: 'col' }
	],
	not_imported: []
});

function build(libraryData, credits = {}, metas = {}) {
	const files = {
		[catalog('layout_library.json')]: JSON.stringify(libraryData),
		[catalog('layout_credits.json')]: JSON.stringify({ credits }),
		[path.join(REGISTRY, 'reg', 'meta.toml')]:
			metas.reg || 'author = "Ann"\nhomepage = "https://x"\nlicence = "mit"\n',
		[path.join(REGISTRY, 'flat', 'meta.toml')]: metas.flat || 'author = "Bo"\n'
	};
	const api = codegen(files, {
		'../../lib/layouts/layout-composer.cjs': { loadComposer: composer, REGISTRY_DIR: REGISTRY }
	});
	return plain(api.buildLibrary(model));
}

module.exports = {
	codegen,
	plain,
	QWERTY,
	block,
	whole,
	fromRows,
	libraryMeta,
	library,
	build
};
