// tools/test/analyzer-formats/keyviz_board.geometry.test.cjs

/**
 * ==============================================================================
 * MODULE: Lab Keyboard Geometry, Heat and Words Tests
 * DESCRIPTION:
 * What board/keyviz_board.js promises of the geometries it gives keyviz (from
 * key places, from an engine board, from keyviz's own boards), of a key's heat
 * colour and of the boards' words.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { load } = require('./load.cjs');

const fingers = ['lp', 'ri'];
// One entry per key: code, centre, row and width.
const engine = (id, keys) => ({
	id,
	codes: keys.map((key) => key[0]),
	x: keys.map((key) => key[1]),
	y: keys.map((key) => key[2]),
	width: keys.map((key) => key[3] ?? 1),
	finger: keys.map((_, k) => k % 2)
});

/** keyviz and the board script over one window. */
function setup() {
	const K = load('../_generated/keyviz_bundle.js', 'KEYVIZ');
	const window = { KEYVIZ: K };
	const board = load('board/keyviz_board.js', 'LAYOUT_KEYVIZ', { window });
	return { K, window, board };
}

/** A geometry from key places. */
function assertPlaces(board) {
	// ==============================
	// ======= 1/ From places =======
	// ==============================

	assert.throws(() => board.placesGeometry('b', []), {
		message: 'layout keyboards: the board b has no key'
	});
	const placed = board.placesGeometry('my_board', [
		{ code: 'KeyQ', x: 3, y: 2, w: 1, h: 1, finger: 'lp' },
		{ code: 'Escape', x: 5, y: 2, w: 1.5, h: 2, finger: 'rt' },
		{ code: 'ErgoKey', x: 7, y: 3 },
		{ code: 'Enter', x: 8, y: 4, w: 1.5, h: 2, bottom: { x: 8.25, w: 1.25 } }
	]);
	assert.deepStrictEqual(placed, {
		geometry: {
			id: 'my_board',
			name: 'my_board',
			family: 'row_staggered',
			keys: [
				{ id: 'KeyQ', x: 0, y: 0, code: 'KeyQ', hand: 'left', finger: 'pinky' },
				{ id: 'Escape', x: 2, y: 0, code: 'Escape', w: 1.5, h: 2, hand: 'right', finger: 'thumb' },
				{ id: 'ErgoKey', x: 4, y: 1 },
				{ id: 'Enter', x: 5, y: 2, code: 'Enter', w: 1.5, h: 2, bottom: { x: 5.25, w: 1.25 } }
			]
		},
		remap: { ErgoKey: 'ErgoKey' }
	});
	const family = board.placesGeometry('b', [{ code: 'KeyQ', x: 0, y: 0 }], 'ortholinear');
	assert.equal(family.geometry.family, 'ortholinear');
	for (const [id, hand, finger] of [
		['lr', 'left', 'ring'],
		['lm', 'left', 'middle'],
		['ri', 'right', 'index']
	]) {
		const [key] = board.placesGeometry('b', [{ code: 'KeyQ', x: 0, y: 0, finger: id }]).geometry
			.keys;
		assert.deepStrictEqual([key.hand, key.finger], [hand, finger], id);
	}
	for (const finger of ['xp', 'lx'])
		assert.throws(() => board.placesGeometry('b', [{ code: 'KeyQ', x: 0, y: 0, finger }]), {
			message: `layout keyboards: KeyQ has the unknown finger ${finger}`
		});
}

/** A geometry from an engine board: widths and skipped keys. */
function assertEngineBoard(board) {
	// ====================================
	// ======= 2/ From an engine board ====
	// ====================================

	const spaces = engine('Iso-105', [
		['ShiftLeft', 0.5, 1, 2],
		['KeyQ', 2.5, 1, 2],
		['KeyW', 3.5, 1],
		['Space', 8, 2, 9]
	]);
	const drawn = board.boardGeometry(spaces, { fingers, skip: new Set(['ShiftLeft']) });
	assert.equal(drawn.geometry.id, 'iso_105');
	assert.deepStrictEqual(
		drawn.geometry.keys.map((key) => [key.id, key.x, key.y, key.w ?? 1, key.finger]),
		[
			['KeyQ', 0, 0, 1, 'index'],
			['KeyW', 1, 0, 1, 'pinky'],
			['Space', 3, 1, 6, 'index']
		]
	);
	const uniform = board.boardGeometry(spaces, { fingers, uniform: true });
	assert.deepStrictEqual(
		uniform.geometry.keys.map((key) => [key.id, key.w ?? 1]),
		[
			['ShiftLeft', 1],
			['KeyQ', 1],
			['KeyW', 1],
			['Space', 1]
		]
	);
	const narrow = board.boardGeometry(engine('b', [['Space', 2, 1, 4]]), { fingers });
	assert.equal(narrow.geometry.keys[0].w, 4);
	return drawn.geometry;
}

/** Which keys of an engine board share a place. */
function assertOverlaps(board) {
	// Two codes on one place are one key; keys that only touch are two.
	const codes = (keys) =>
		board.boardGeometry(engine('b', keys), { fingers }).geometry.keys.map((key) => key.id);
	const pair = (x, y) => [
		['KeyA', 5, 3],
		['KeyB', x, y]
	];
	for (const [x, y] of [
		[5, 3],
		[5.5, 3],
		[4.5, 3],
		[5, 3.5],
		[5, 2.5]
	])
		assert.deepStrictEqual(codes(pair(x, y)), ['KeyA'], `overlapping at ${x}, ${y}`);
	for (const [x, y] of [
		[6, 3],
		[4, 3],
		[5, 4],
		[5, 2],
		// A rounding error's overlap is none.
		[6 - 1e-7, 3],
		[4 + 1e-7, 3]
	])
		assert.deepStrictEqual(codes(pair(x, y)), ['KeyA', 'KeyB'], `apart at ${x}, ${y}`);
	// An overlap of exactly the tolerance (1e-6 key) is still none.
	const tolerated = (first, second) => {
		const places = [
			['KeyA', first[0] + 0.5, first[1]],
			['KeyB', second[0] + 0.5, second[1]],
			// Far off at the left edge, so keyviz reads the other two where they are.
			['KeyC', 0.5, 9]
		];
		assert.deepStrictEqual(codes(places), ['KeyA', 'KeyB', 'KeyC'], `${first} then ${second}`);
	};
	// Each value is exact in floating point: beside on either side, then one row off.
	tolerated([2, 1], [2 + 1 - 1e-6, 1]);
	tolerated([2, 1], [2 - 1 + 1e-6, 1]);
	tolerated([2, 0], [2, 1 - 1e-6]);
}

/** A geometry's id and the codes it draws. */
function assertIdsAndCodes(board, geometry) {
	for (const [id, expected] of [
		['105_iso', 'board_105_iso'],
		['_x', 'board__x'],
		['Ergo Dox!', 'ergo_dox_'],
		[60, 'board_60']
	])
		assert.equal(
			board.boardGeometry(engine(id, [['KeyQ', 1, 1]]), { fingers }).geometry.id,
			expected
		);
	assert.deepStrictEqual(board.drawnCodes(geometry), new Set(['KeyQ', 'KeyW', 'Space']));
}

/** keyviz's own boards. */
function assertShippedBoards({ K, board }) {
	// ====================================
	// ======= 3/ keyviz's own boards =====
	// ====================================

	const named = (keys) => keys.map((key) => (key.code ? { ...key, id: key.code } : { ...key }));
	for (const [id, options, functionRow] of [
		['iso', undefined, false],
		['iso', { functionRow: true }, true],
		['ergodox', { functionRow: true }, false]
	]) {
		const shipped = K.getGeometry(id, { functionRow });
		assert.deepStrictEqual(
			board.shippedGeometry(id, options),
			{ ...shipped, keys: named(shipped.keys) },
			`${id} ${functionRow}`
		);
	}
	const escape = (geometry) => geometry.keys.some((key) => key.id === 'Escape');
	assert.ok(escape(board.shippedGeometry('iso', { functionRow: true })));
	assert.ok(!escape(board.shippedGeometry('iso')));

	assert.equal(board.usualGeometry(), K.platformGeometry('macos'));
	assert.equal(board.usualGeometry('windows'), K.platformGeometry('windows'));
	assert.notEqual(K.platformGeometry('windows'), K.platformGeometry('macos'));
}

/** A key's heat colour. */
function assertHeat(board) {
	// ==============================
	// ======= 4/ Heat ==============
	// ==============================

	const stop = (n) => `var(--la-heat-${n}, var(--theme-chart-heat-${n}))`;
	for (const [share, from, at] of [
		[0, 1, '0%'],
		[0.25, 2, '0%'],
		[0.6, 3, '40%'],
		[0.9, 4, '60%'],
		[1, 4, '100%']
	])
		assert.deepStrictEqual(
			board.heat(share),
			{
				classes: ['la-heat'],
				style: { '--la-heat-from': stop(from), '--la-heat-to': stop(from + 1), '--la-heat-at': at }
			},
			`share ${share}`
		);
	for (const share of [-0.1, 1.1, NaN, '0.5', null, undefined])
		assert.throws(() => board.heat(share), {
			message: `layout keyboards: a heat share must be 0 to 1, not ${share}`
		});
}

/** The boards' words. */
function assertWords({ window, board }) {
	// ==============================
	// ======= 5/ Words =============
	// ==============================

	const none = { layers: {}, legends: {}, hands: {}, fingers: {} };
	assert.deepStrictEqual(board.labels(), none);
	window._i18n_strings = {
		'keyviz.layer.base': 'Base fr',
		'keyviz.legend.enter.name': 'Entrée',
		'keyviz.hand.left': 'gauche',
		'keyviz.finger.pinky': 'auriculaire',
		'keyviz.finger_label': 'Doigt',
		'keyviz.dead_key': 'touche morte',
		'keyviz.geometry_selector': 'Clavier',
		// Not the boards' words.
		'another.layer.shift': 'x',
		'keyviz.layer': 'x',
		'keyviz.unknown.word': 'x',
		'keyviz.layers': 'x',
		'keyviz.key': 12
	};
	assert.deepStrictEqual(board.labels(), {
		layers: { base: 'Base fr' },
		legends: { 'enter.name': 'Entrée' },
		hands: { left: 'gauche' },
		fingers: { pinky: 'auriculaire' },
		finger: 'Doigt',
		deadKey: 'touche morte',
		geometrySelector: 'Clavier'
	});
}

/** What a page without keyviz, or with its drawing alone, is told. */
function assertWithoutKeyviz() {
	// ==============================
	// ======= 6/ Without keyviz ====
	// ==============================

	for (const KEYVIZ of [undefined, {}, { buildViewModel: 'x' }]) {
		const lonely = load('board/keyviz_board.js', 'LAYOUT_KEYVIZ', { window: { KEYVIZ } });
		assert.throws(() => lonely.usualGeometry(), {
			message: 'layout keyboards: the page does not load keyviz'
		});
	}
	// The drawing alone mounts no interactive board.
	const KEYVIZ = load('../_generated/keyviz_drawing.js', 'KEYVIZ');
	const drawing = load('board/keyviz_board.js', 'LAYOUT_KEYVIZ', { window: { KEYVIZ } });
	assert.throws(() => drawing.mount({}, {}), {
		message: 'layout keyboards: the page does not load _generated/keyviz_bundle.js'
	});
}

module.exports = async () => {
	const page = setup();
	const { board } = page;
	assertPlaces(board);
	const drawn = assertEngineBoard(board);
	assertOverlaps(board);
	assertIdsAndCodes(board, drawn);
	assertShippedBoards(page);
	assertHeat(board);
	assertWords(page);
	assertWithoutKeyviz();
};
