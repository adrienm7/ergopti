// tools/test/tools-codegen/a-g/analysis-data-model-checks.test.cjs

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

const test = require('node:test');
const assert = require('node:assert/strict');
const {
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
} = require('../helpers/analysis-data-model-checks-fixture.cjs');

test('the measured keys are the standard fingering plus each keyboard’s own, once', () => {
	assert.deepEqual(codegen().fingeredCodes(keyboardsModel()), ['KeyA', 'Enter', 'IntlYen']);
});

test('a key gets one geometry per measured form, a two-row key by its lower part', () => {
	const geometry = codegen({ [PHYSICAL]: registry() }, forms()).buildGeometry(keyboardsModel());
	assert.deepEqual(geometry, {
		KeyA: {
			iso: { row: 2, col: 1.75, width: 1 },
			ansi: { row: 2, col: 1.5, width: 1 }
		},
		Enter: {
			iso: { row: 2, col: 13.75, width: 1.25 },
			ansi: { row: 2, col: 12.75, width: 2.25 },
			jis: { row: 2, col: 12.75, width: 2.25 }
		},
		IntlYen: {
			iso: { row: 0, col: 13, width: 1 },
			jis: { row: 0, col: 14, width: 1 }
		}
	});
});

test('only a two-row key that states a lower part is moved to it', () => {
	const data = registry();
	// Two rows of one width (a numeric-pad key), and a one-row key that names a lower column.
	data.keys.Enter.geometry.ansi = { row: 2, col: 12.75, width: 1, height: 2 };
	data.keys.KeyA.geometry.ansi = { row: 2, col: 1.5, width: 1, bottom_col: 9, bottom_width: 9 };
	const geometry = codegen({ [PHYSICAL]: data }, forms()).buildGeometry(keyboardsModel());
	assert.deepEqual(geometry.Enter.ansi, { row: 2, col: 12.75, width: 1 });
	assert.deepEqual(geometry.KeyA.ansi, { row: 2, col: 1.5, width: 1 });
});

test('two keyboards of one board are measured on it once', () => {
	const model = keyboardsModel();
	model.keyboards.other = structuredClone(model.keyboards.jis);
	const geometry = (keyboards) =>
		codegen({ [PHYSICAL]: registry() }, forms()).buildGeometry(keyboards);
	assert.deepEqual(geometry(model), geometry(keyboardsModel()));
});

test('a keyboard naming an unknown board, or a key no board draws, is refused', () => {
	const unknown = keyboardsModel();
	unknown.keyboards.jis.geometry = 'abnt';
	const fixtures = { [PHYSICAL]: registry() };
	assert.throws(
		() => codegen(fixtures, forms()).buildGeometry(unknown),
		/keyboard jis: no board abnt/
	);
	const undrawn = registry();
	delete undrawn.keys.IntlYen.geometry;
	const bare = { schema_version: 1, forms: { jis: { base: 'ansi', absent: [], keys: {} } } };
	assert.throws(
		() => codegen({ [PHYSICAL]: undrawn }, bare).buildGeometry(keyboardsModel()),
		/IntlYen has no geometry in physical_keys\.json/
	);
});

test('scan codes are keyed by two lower-case hex digits', () => {
	const scancodes = codegen({ [PHYSICAL]: registry() }).buildScancodes(keyboardsModel());
	assert.deepEqual(scancodes, { '1e': 'KeyA', '1c': 'Enter', '7d': 'IntlYen' });
	const low = registry();
	low.keys.KeyA.ahk = 'SC002';
	assert.equal(codegen({ [PHYSICAL]: low }).buildScancodes(keyboardsModel())['02'], 'KeyA');
});

test('a key without a three-digit scan code is refused', () => {
	for (const ahk of ['vk41', 'SC1E', 'SC01EX', 'xSC01E']) {
		const bad = registry();
		bad.keys.KeyA.ahk = ahk;
		assert.throws(
			() => codegen({ [PHYSICAL]: bad }).buildScancodes(keyboardsModel()),
			/KeyA has no scan code/,
			ahk
		);
	}
});

test('a complete board is returned as written', () => {
	const boards = codegen({ [catalog('board_geometries.json')]: boardSet() }).buildBoards(
		boardModel()
	);
	assert.deepEqual(boards, boardSet().boards);
	const bare = boardSet();
	delete bare.boards.split.outer_keys;
	delete bare.boards.split.left_thumb_typing_keys;
	assert.deepEqual(
		codegen({ [catalog('board_geometries.json')]: bare }).buildBoards(boardModel()),
		bare.boards
	);
});

test('a board the engine could not measure is refused', () => {
	const cases = [
		[(b, m) => (m.keyboards.split.board = 'ghost'), /keyboard split: no board ghost/],
		[(b) => delete b.keys.A.x, /board split: A has no position/],
		[(b) => (b.keys.A.y = '0'), /A has no position/],
		[(b) => delete b.keys.B.row, /B has no position/],
		[(b) => delete b.keys.B.w, /B has no position/],
		[(b) => (b.fingers.B = 'thumb'), /board split: B has no finger/],
		[(b) => delete b.home_keys.rp, /board split: no home key for rp/],
		[(b) => (b.home_keys.rp = 'C'), /no home key for rp/],
		[(b, m) => (m.modifier_keys.ctrl = 'Ctrl'), /board split: no Ctrl/],
		[(b) => (b.outer_keys = ['Z']), /outer key Z is not on it/],
		[(b) => (b.left_thumb_typing_keys = ['B']), /left thumb typing key B is not/]
	];
	for (const [breakIt, message] of cases) {
		const set = boardSet();
		const model = boardModel();
		breakIt(set.boards.split, model);
		assert.throws(
			() => codegen({ [catalog('board_geometries.json')]: set }).buildBoards(model),
			message
		);
	}
});

test('keyboard formats are accepted when every block and default exists', () => {
	const api = codegen({ [PHYSICAL]: registry() });
	assert.doesNotThrow(() => api.checkKeyboardFormats(formatModel()));
});

test('a model without blocks may still have its full-size format', () => {
	const model = { ...formatModel(), keyboard_formats: [{ id: 'full', hides: [] }] };
	delete model.keyboard_blocks;
	model.default_keyboard_format = 'full';
	const api = codegen({ [PHYSICAL]: registry() });
	assert.doesNotThrow(() => api.checkKeyboardFormats(model));
});

test('each broken keyboard format is named', () => {
	const api = codegen({ [PHYSICAL]: registry() });
	const cases = [
		[(m) => (m.keyboard_blocks.numpad = []), /keyboard_blocks\.numpad: no keys/],
		[(m) => (m.keyboard_blocks.numpad = 'KeyA'), /keyboard_blocks\.numpad: no keys/],
		[(m) => (m.keyboard_blocks.arrows = ['Nope']), /keyboard_blocks\.arrows: unknown key Nope/],
		[(m) => (m.keyboard_formats = []), /keyboard_formats: none/],
		[(m) => delete m.keyboard_formats, /keyboard_formats: none/],
		[(m) => (m.keyboard_formats[1].id = 'full'), /missing or repeated id full/],
		[(m) => delete m.keyboard_formats[1].id, /missing or repeated id undefined/],
		[(m) => (m.keyboard_formats[1].hides = ['fn']), /keyboard_formats\.tkl: unknown block fn/],
		[(m) => (m.keyboard_formats[0].hides = ['numpad']), /the first must hide nothing/],
		[(m) => (m.default_keyboard_format = 'iso'), /default_keyboard_format iso is not a format/]
	];
	for (const [breakIt, message] of cases) {
		const model = formatModel();
		breakIt(model);
		assert.throws(() => api.checkKeyboardFormats(model), message);
	}
});

test('the required characters hold the space and both cases, each once', () => {
	const api = codegen();
	const check = (required_characters) => api.checkRequiredCharacters({ required_characters });
	assert.doesNotThrow(() => check(REQUIRED));
	assert.doesNotThrow(() => check(`${REQUIRED}é,`));
	assert.throws(() => check(''), /required_characters: none/);
	assert.throws(() => check(undefined), /required_characters: none/);
	assert.throws(() => check(['a']), /required_characters: none/);
	assert.throws(() => check(`${REQUIRED}a`), /a repeated character/);
	for (const missing of [' ', 'a', 'z', 'A', 'Z'])
		assert.throws(
			() => check(REQUIRED.replace(missing, '')),
			(error) => error.message === `required_characters: no ${JSON.stringify(missing)}`
		);
});

test('the similar mark gap is a finite number from 0', () => {
	const api = codegen();
	for (const gap of [0, 0.5, 12])
		assert.doesNotThrow(() => api.checkSimilarMarkGap({ similar_mark_gap: gap }));
	for (const gap of [-0.1, Infinity, NaN, '1', undefined, null])
		assert.throws(
			() => api.checkSimilarMarkGap({ similar_mark_gap: gap }),
			/similar_mark_gap: .* is not a number/,
			String(gap)
		);
});

test('a change penalty within the slider is accepted', () => {
	const api = codegen();
	assert.doesNotThrow(() => api.checkChangePenalty(penalty()));
	assert.doesNotThrow(() => api.checkChangePenalty({ ...penalty(), default_limit: 3 }));
});

test('each broken change penalty is named', () => {
	const api = codegen();
	assert.throws(() => api.checkChangePenalty(undefined), /change_penalty: missing/);
	assert.throws(() => api.checkChangePenalty(3), /change_penalty: missing/);
	const cases = [
		[{ max_weight: 0 }, /max_weight: 0 is not a number > 0/],
		[{ max_weight: '10' }, /max_weight: "10" is not/],
		[{ max_weight: Infinity }, /max_weight/],
		[{ presets: {} }, /presets: none/],
		[{ presets: null }, /presets: none/],
		[{ presets: { free: 0, strict: 11 } }, /presets\.strict: 11 is not in \[0, 10\]/],
		[{ presets: { free: 0, strict: -1 } }, /presets\.strict: -1 is not in/],
		[{ presets: { free: 0, strict: '5' } }, /presets\.strict: "5" is not in/],
		[{ presets: { free: 0, strict: NaN } }, /presets\.strict/],
		[{ presets: { free: 1, strict: 5 } }, /presets\.free: must be 0/],
		[{ default_limit: -1 }, /default_limit: -1 is not an integer/],
		[{ default_limit: 1.5 }, /default_limit: 1\.5 is not an integer/],
		[{ default_preset: 'toString' }, /default_preset: "toString" is no preset/]
	];
	for (const [change, message] of cases)
		assert.throws(() => api.checkChangePenalty({ ...penalty(), ...change }), message);
});

test('thumb keys pressed by thumbs are accepted', () => {
	const api = codegen(thumbFixtures());
	assert.doesNotThrow(() => api.checkThumbKeys(thumbModel()));
});

test('each broken thumb key is named', () => {
	const cases = [
		[(m) => (m.thumb_keys = []), /thumb_keys: none/],
		[(m) => (m.thumb_keys = 'Space'), /thumb_keys: none/],
		[(m) => m.thumb_keys.push('Nope'), /thumb_keys: unknown key Nope/],
		[(m) => m.thumb_keys.push('KeyA'), /thumb_keys: KeyA is on ISO and ANSI/],
		[(m) => (m.thumb_rest_keys = ['KeyA']), /thumb_rest_keys: KeyA is no thumb key/],
		[(m) => delete m.mod_tap_thumb_keys, /mod_tap_thumb_keys: not a list/],
		[(m) => (m.mod_tap_thumb_keys = ['Space']), /Space is no board-only thumb key/],
		[(m) => (m.mod_tap_thumb_keys = ['KeyA']), /KeyA is no board-only thumb key/],
		[
			(m) => (m.keyboards.jis.extra_fingers.Space = 'rp'),
			/thumb_keys: Space is pressed by rp, not a thumb/
		]
	];
	for (const [breakIt, message] of cases) {
		const model = thumbModel();
		breakIt(model);
		assert.throws(() => codegen(thumbFixtures()).checkThumbKeys(model), message);
	}
	assert.throws(
		() => codegen(thumbFixtures({ LT1: 'li' })).checkThumbKeys(thumbModel()),
		/LT1 is pressed by li/
	);
});

test('board-only keys that only a board has are accepted', () => {
	const api = codegen(boardOnlyFixtures());
	assert.doesNotThrow(() => api.checkBoardOnlyKeys(boardOnlyModel()));
});

test('each broken board-only key is named', () => {
	const cases = [
		[(m) => delete m.board_only_keys, /board_only_keys: not a list/],
		[(m) => m.board_only_keys.push('KeyA'), /KeyA is a physical key/],
		[(m) => m.board_only_keys.push('IntlYen'), /IntlYen is on a row-staggered keyboard/],
		[(m) => m.board_only_keys.push('K9'), /K9 is on no board/],
		[(m) => (m.thumb_keys = []), /LT1 is pressed by a thumb but no thumb key/],
		[(m) => (m.idle_thumb_keys = []), /LT2 is pressed by a thumb but no thumb key/],
		[(m) => delete m.idle_thumb_keys, /./],
		[(m) => m.idle_thumb_keys.push('K9'), /idle_thumb_keys: K9 is no board-only key/],
		[(m) => m.idle_thumb_keys.push('LT1'), /idle_thumb_keys: LT1 is a thumb key/],
		[(m) => m.idle_thumb_keys.push('K1'), /idle_thumb_keys: K1 is not under a left thumb/],
		[(m) => m.board_only_keys.push('K1'), /board_only_keys: a code twice/]
	];
	for (const [breakIt, message] of cases) {
		const model = boardOnlyModel();
		breakIt(model);
		assert.throws(() => codegen(boardOnlyFixtures()).checkBoardOnlyKeys(model), message);
	}
	const right = codegen(boardOnlyFixtures({ LT1: 'rt', LT2: 'rt', K1: 'lp' }));
	assert.throws(
		() => right.checkBoardOnlyKeys(boardOnlyModel()),
		/idle_thumb_keys: LT2 is not under a left thumb/
	);
	const nobody = codegen(boardOnlyFixtures({ LT1: 'lt', LT2: 'lt', K1: 'rt' }));
	assert.throws(() => nobody.checkBoardOnlyKeys(boardOnlyModel()), /K1 is pressed by a thumb/);
});

test('an idle thumb key must be a list', () => {
	const model = { ...boardOnlyModel(), board_only_keys: ['K1'], idle_thumb_keys: 'LT2' };
	assert.throws(
		() => codegen(boardOnlyFixtures()).checkBoardOnlyKeys(model),
		/idle_thumb_keys: not a list/
	);
});

test('an ideal load of half a hand each, rising to the index, is accepted', () => {
	assert.doesNotThrow(() => codegen().checkIdealLoad(LOAD));
});

test('each broken ideal load rule is named', () => {
	const api = codegen();
	const cases = [
		[{ lp: undefined }, /lp, lr, lm, li needed/],
		[{ ri: '15' }, /rp, rr, rm, ri needed/],
		[{ li: 16.2 }, /lp, lr, lm, li sum to .*, not 50/],
		[{ ri: 14.9 }, /rp, rr, rm, ri sum to/],
		[{ lr: 17, lm: 9 }, /lm is below lr/],
		[{ lm: 16.1, li: 16 }, /li is below lm/],
		[{ rp: 8, rr: 12 }, /rp is not under 8 %/]
	];
	for (const [change, message] of cases)
		assert.throws(() => api.checkIdealLoad({ ...LOAD, ...change }), message);
});

test('analyser entries with every field are returned unchanged', () => {
	const entries = {
		a: analyser(),
		b: { ...analyser(), better: 'higher', fidelity: { text: 'approximate', tables: 'exact' } },
		c: { ...analyser(), better: 'none' }
	};
	assert.equal(codegen().checkAnalysers(entries), entries);
});

test('each incomplete analyser entry is named', () => {
	const api = codegen();
	for (const field of [
		'name',
		'url',
		'revision',
		'licence',
		'fidelity',
		'better',
		'unit',
		'model'
	]) {
		const entry = analyser();
		delete entry[field];
		assert.throws(() => api.checkAnalysers({ x: entry }), new RegExp(`x has no ${field}$`));
	}
	const cases = [
		[{ fidelity: null }, /x fidelity must name text and tables/],
		[{ fidelity: 'exact' }, /x fidelity must name/],
		[{ fidelity: { text: 'exact' } }, /x fidelity must name/],
		[{ fidelity: { text: 'exact', tables: 'exact', other: 'exact' } }, /x fidelity must name/],
		[{ fidelity: { text: 'good', tables: 'exact' } }, /x fidelity text good/],
		[{ fidelity: { text: 'exact', tables: 'bad' } }, /x fidelity tables bad/],
		[{ better: 'up' }, /x better up/]
	];
	for (const [change, message] of cases)
		assert.throws(() => api.checkAnalysers({ x: { ...analyser(), ...change } }), message);
});

test('the keycraft reference layouts are attached to the keycraft analyser', () => {
	const api = codegen({
		[catalog('analyser_models.json')]: { analysers: { keycraft: analyser() } },
		[catalog('keycraft_reference.json')]: { layouts: references(100) }
	});
	const out = api.buildAnalysers();
	assert.equal(out.keycraft.model.reference_layouts.length, 100);
	assert.deepEqual(out.keycraft.model.reference_layouts[99], {
		name: 'L99',
		type: 't',
		keys: keys42
	});
});

test('a short or malformed reference set is refused', () => {
	const read = (layouts) =>
		codegen({
			[catalog('keycraft_reference.json')]: { layouts }
		}).keycraftReferenceLayouts();
	assert.throws(() => read(references(99)), /too few layouts/);
	assert.throws(() => read({ length: 200 }), /too few layouts/);
	for (const broken of [
		{ keys: keys42 },
		{ name: 'x', keys: 'a'.repeat(41) },
		{ name: 'x', keys: 'a'.repeat(43) },
		{ name: 'x', keys: Array.from({ length: 42 }, () => 'a') }
	]) {
		const layouts = references(100);
		layouts[50] = broken;
		assert.throws(() => read(layouts), /is malformed/);
	}
});
