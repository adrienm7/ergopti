// tools/codegen/touch-keyboard/todays-keyboards.cjs

/**
 * ==============================================================================
 * MODULE: Keyboards Of Today
 * DESCRIPTION:
 * The usual keyboards of a phone, under one thumb or two, so that the model judges them
 * beside the boards of big keys.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const vm = require('node:vm');
const repoPaths = require('../../lib/repo-paths.cjs');
const { CHARACTERS } = require('./board-designs.cjs');
const model = require('./thumb-model.cjs');

const CATALOG = 'features/touch-keyboard/catalog/common';
/** The keyboard's own row of keys, and how long a key is held for what it hides. */
const TODAY_ROW = 54;
const HOLD = 320;

/** The keyboards of today, each letter on its own key; what no key shows is held for. */
function today(id) {
	const context = vm.createContext({});
	const file = repoPaths.abs('analyzer', '_generated', 'analysis_data.js');
	vm.runInContext(
		`${fs.readFileSync(file, 'utf8')};this.all = LAYOUT_ANALYSIS_DATA.layouts;`,
		context
	);
	const { rows } = context.all.find((layout) => layout.id === id);
	const shapes = JSON.parse(
		fs.readFileSync(repoPaths.abs('packages', CATALOG, 'shapes.json'), 'utf8')
	).rows;
	const isLetter = (value) => typeof value === 'string' && /^\p{L}$/u.test(value);
	return ['upper', 'home', 'lower'].flatMap((name, y) =>
		shapes[name]
			.filter((code) => rows[code] && typeof rows[code][0] === 'string')
			.filter((code, i) => i < 10 || isLetter(rows[code][0]))
			.map((code, x) => ({ character: rows[code][0].replace('’', "'"), x, y }))
	);
}

/** The slots of a keyboard of today under one thumb or two. */
function todaySlots(id, thumbs, screen) {
	const mm = model.MM_PER_DP;
	const keys = today(id);
	const columns = Math.max(...keys.map(({ x }) => x)) + 1;
	const column = (screen / columns) * mm;
	const row = TODAY_ROW * mm;
	const width = Math.min(column, row);
	const slot = (x, y) => ({
		x: (x + 0.5) * column,
		y: (y + 0.5) * row,
		width,
		direction: null,
		left: thumbs === 2 && x < 5,
		reach: thumbs === 2 ? 1 : model.reach((x + 0.5) / columns, (y + 0.5) / 4)
	});
	const places = new Map(keys.map(({ character, x, y }) => [character, slot(x, y)]));
	for (const character of CHARACTERS) {
		if (places.has(character)) continue;
		const base = places.get(character.normalize('NFD')[0]) ?? places.get('l');
		// The key is held, then the finger slides to the one it wants.
		places.set(character, {
			...base,
			extra: HOLD + model.slideTime(model.DIRECTIONS.indexOf('ne'), base.left)
		});
	}
	const bar = slot(columns / 2 - 0.5, 3);
	const spaces = thumbs === 2 ? [true, false].map((left) => ({ ...bar, left })) : [bar];
	return { places, spaces };
}

module.exports = { HOLD, TODAY_ROW, today, todaySlots };
