// packages/layout/keyviz/src/common/geometries/build.js

/**
 * ==============================================================================
 * MODULE: Geometry Builders
 * DESCRIPTION:
 * Small helpers the geometry files use to write rows of keys without repeating
 * every coordinate. They return plain data; nothing here holds a character.
 *
 * FEATURES & RATIONALE:
 * 1. Touch-typing fingers by code: a row-staggered board assigns each key the
 *    finger the usual touch-typing chart gives it, so the data stays short.
 * 2. Mirroring: a split board's right half is its left half's columns read
 *    from the other side, placed with the same widths.
 * ==============================================================================
 */

// Hand and finger of each code under the usual touch-typing chart.
const CHART = Object.freeze({
	left: Object.freeze({
		pinky: [
			'Escape',
			'Backquote',
			'Digit1',
			'Tab',
			'KeyQ',
			'CapsLock',
			'KeyA',
			'ShiftLeft',
			'IntlBackslash',
			'KeyZ',
			'ControlLeft',
			'MetaLeft',
			'Fn'
		],
		ring: ['Digit2', 'KeyW', 'KeyS', 'KeyX'],
		middle: ['Digit3', 'KeyE', 'KeyD', 'KeyC'],
		index: ['Digit4', 'Digit5', 'KeyR', 'KeyT', 'KeyF', 'KeyG', 'KeyV', 'KeyB'],
		thumb: ['AltLeft', 'NonConvert', 'Lang2', 'Space']
	}),
	right: Object.freeze({
		index: ['Digit6', 'Digit7', 'KeyY', 'KeyU', 'KeyH', 'KeyJ', 'KeyN', 'KeyM'],
		middle: ['Digit8', 'KeyI', 'KeyK', 'Comma'],
		ring: ['Digit9', 'KeyO', 'KeyL', 'Period'],
		pinky: [
			'Digit0',
			'Minus',
			'Equal',
			'IntlYen',
			'Backspace',
			'KeyP',
			'BracketLeft',
			'BracketRight',
			'Backslash',
			'Semicolon',
			'Quote',
			'Enter',
			'Slash',
			'IntlRo',
			'ShiftRight',
			'ControlRight',
			'ContextMenu',
			'MetaRight'
		],
		thumb: ['AltRight', 'Convert', 'KanaMode', 'Lang1']
	})
});

const FINGER_OF = new Map();
for (const [hand, fingers] of Object.entries(CHART))
	for (const [finger, codes] of Object.entries(fingers))
		for (const code of codes) FINGER_OF.set(code, { hand, finger });

/**
 * A key whose hand and finger follow the touch-typing chart.
 * @param {object} key - id, code, legend, x, y, w, h, bottom.
 * @returns {object} The key with hand and finger when its code is charted.
 */
export function charted(key) {
	const out = { id: key.id ?? key.code, ...key };
	const owner = key.code !== undefined ? FINGER_OF.get(key.code) : undefined;
	if (owner && out.hand === undefined) Object.assign(out, owner);
	return out;
}

/** A position without the noise that adding tenths of a unit leaves. */
const tidy = (value) => Math.round(value * 1e6) / 1e6;

/**
 * One row of keys laid side by side from x0.
 * @param {number} y - Row position in key units.
 * @param {number} x0 - Left edge of the first key.
 * @param {Array<string|object>} specs - A code, or {code, legend, id, w, h, gap}
 *   where gap is empty space before the key.
 * @returns {object[]} The keys.
 */
export function row(y, x0, specs) {
	const keys = [];
	let x = x0;
	for (const spec of specs) {
		const item = typeof spec === 'string' ? { code: spec } : spec;
		const { gap = 0, ...rest } = item;
		x = tidy(x + gap);
		keys.push(charted({ ...rest, x, y }));
		x = tidy(x + (item.w ?? 1));
	}
	return keys;
}

/**
 * The keys of a columnar half: one entry per column, each with its vertical
 * offset and the codes of its rows from the top (null for no key).
 * @param {object} half - {hand, x0, y0, columns: [{dy, w, finger, keys: [code|object|null]}]}.
 * @returns {object[]} The keys.
 */
export function columns(half) {
	const keys = [];
	let x = half.x0;
	for (const column of half.columns) {
		column.keys.forEach((spec, rowIndex) => {
			if (spec === null) return;
			const item = typeof spec === 'string' ? { code: spec } : spec;
			const key = {
				id: item.id ?? item.code,
				...item,
				x: x + (item.dx ?? 0),
				y: half.y0 + rowIndex + (column.dy ?? 0),
				hand: half.hand,
				finger: item.finger ?? column.finger
			};
			delete key.dx;
			if (column.w !== undefined && key.w === undefined) key.w = column.w;
			keys.push(key);
		});
		x += column.w ?? 1;
	}
	return keys;
}

/**
 * Keys rotated about one centre, for a thumb cluster.
 * @param {object[]} keys - Keys placed as if unrotated.
 * @param {number} r - Degrees, clockwise.
 * @param {number} rx - Centre x.
 * @param {number} ry - Centre y.
 * @returns {object[]} The keys with r, rx, ry.
 */
export function rotated(keys, r, rx, ry) {
	return keys.map((key) => ({ ...key, r, rx, ry }));
}

/**
 * Freezes a geometry and every key in it.
 * @param {import('../geometry.js').Geometry} geometry
 * @returns {Readonly<import('../geometry.js').Geometry>}
 */
export function freezeGeometry(geometry) {
	for (const key of geometry.keys) {
		if (key.bottom) Object.freeze(key.bottom);
		Object.freeze(key);
	}
	Object.freeze(geometry.keys);
	return Object.freeze(geometry);
}
