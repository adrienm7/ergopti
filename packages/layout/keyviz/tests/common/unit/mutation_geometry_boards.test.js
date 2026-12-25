// packages/layout/keyviz/tests/common/unit/mutation_geometry_boards.test.js

/**
 * The normative table of every shipped board: each key's position, size, finger,
 * legend, rotation and L notch, reviewed against the real board's design, plus
 * the physical facts that hold independently of it (row widths, mirrored split
 * halves, the touch-typing home row).
 *
 * Notation, one key per entry, `;` or a line break between entries:
 * `id[~ no code | =code][:legend] x,y[,w,h] finger [@r,rx,ry] [_bottomX,bottomW]`
 * with finger L/R + p(inky) r(ing) m(iddle) i(ndex) t(humb), `-` for a key the
 * chart assigns to no finger, and `?` for a finger left unpinned because the
 * current assignment is doubtful (the Fn right of a 75 % space bar, and the
 * Command and right Shift of the Ergo board's thumb row).
 */

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { GEOMETRIES, geometryBounds, getGeometry } from '../../../src/common/index.js';
import {
	BOARDS,
	FUNCTION_ROW_OF,
	SAME_ROW,
	round,
	entries,
	drawn
} from './mutation_geometry_boards_helpers.js';

for (const [id, board] of Object.entries(BOARDS))
	test(`${id}: every key sits, measures and is struck as on the real board`, () => {
		const geometry = getGeometry(id);
		assert.equal(geometry.id, id);
		assert.equal(geometry.name, board.name);
		assert.equal(geometry.family, board.family);
		const expected = entries(board.keys);
		assert.deepEqual(drawn(geometry.keys, expected), expected);
	});

test('the table covers the whole catalogue', () => {
	assert.deepEqual(Object.keys(BOARDS).sort(), Object.keys(GEOMETRIES).sort());
});

for (const [id, text] of Object.entries(FUNCTION_ROW_OF))
	test(`${id}: its Esc and F row, shared by its family, goes above the number row`, () => {
		const expected = entries(text);
		for (const board of [id, ...SAME_ROW[id]]) {
			const bare = getGeometry(board);
			const full = getGeometry(board, { functionRow: true });
			const row = full.keys.slice(0, full.keys.length - bare.keys.length);
			assert.deepEqual(drawn(row, expected), expected, board);
			assert.deepEqual(full.keys.slice(row.length), bare.keys, board);
		}
	});

test('every row of a staggered board is filled edge to edge at its published width', () => {
	const widths = {
		iso: 15,
		ansi: 15,
		abnt: 15,
		jis: 15,
		iso_laptop: 14.8,
		ansi_laptop: 14.8,
		iso_75: 16,
		ansi_75: 16,
		apple_iso: 14.5,
		apple_ansi: 14.5,
		apple_iso_keypad: 14.5,
		apple_ansi_keypad: 14.5
	};
	for (const [id, width] of Object.entries(widths)) {
		const { keys } = getGeometry(id);
		for (let row = 0; row < 5; row++) {
			// The keys crossing this row's lower half-line, the L Enter by its part there.
			const spans = [];
			for (const key of keys) {
				const middle = row + 0.25;
				if (key.y > middle || key.y + (key.h ?? 1) <= middle) continue;
				const part = key.bottom && row > key.y ? key.bottom : key;
				spans.push([part.x, part.x + (part.w ?? 1)]);
			}
			spans.sort((a, b) => a[0] - b[0]);
			let edge = 0;
			for (const [from, to] of spans) {
				assert.ok(Math.abs(from - edge) < 1e-6, `${id} row ${row}: a hole before ${from}`);
				edge = to;
			}
			assert.ok(Math.abs(edge - width) < 1e-6, `${id} row ${row} ends at ${edge}`);
		}
		assert.ok(Math.abs(geometryBounds(getGeometry(id)).width - width) < 1e-6, id);
	}
});

test('the halves of a split board mirror each other', () => {
	// The Moonlander, Corne, 58-key and Kinesis boards are sold as two mirrored halves.
	for (const id of ['moonlander', 'split_3x6_3', 'split_4x6_5', 'kinesis_advantage']) {
		const { keys } = getGeometry(id);
		const { minX, width } = geometryBounds({ keys: keys.filter((key) => !key.r) });
		const right = minX + width;
		const place = (x, y, key, r) => [x, y, key.w ?? 1, key.h ?? 1].map(round).concat(r).join(' ');
		const half = (hand) => keys.filter((key) => key.hand === hand);
		const mirrored = half('left').map((key) =>
			place(right - key.x - (key.w ?? 1), key.y, key, -(key.r ?? 0) || 0)
		);
		const own = half('right').map((key) => place(key.x, key.y, key, key.r ?? 0));
		assert.ok(mirrored.length > 0, id);
		assert.deepEqual(mirrored.sort(), own.sort(), id);
		const pivots = (hand, mirror) =>
			half(hand)
				.filter((key) => key.r)
				.map((key) => `${round(mirror ? right - key.rx : key.rx)} ${round(key.ry)}`)
				.sort();
		assert.deepEqual(pivots('left', true), pivots('right', false), id);
	}
});

test('the touch-typing home row rests on the same fingers on every board', () => {
	const rest = {
		KeyA: 'left pinky',
		KeyS: 'left ring',
		KeyD: 'left middle',
		KeyF: 'left index',
		KeyJ: 'right index',
		KeyK: 'right middle',
		KeyL: 'right ring',
		Semicolon: 'right pinky'
	};
	for (const geometry of Object.values(GEOMETRIES))
		for (const [code, owner] of Object.entries(rest)) {
			const key = geometry.keys.find((entry) => entry.code === code);
			assert.equal(`${key.hand} ${key.finger}`, owner, `${geometry.id} ${code}`);
		}
});
