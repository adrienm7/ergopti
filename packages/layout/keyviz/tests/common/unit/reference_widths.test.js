// packages/layout/keyviz/tests/common/unit/reference_widths.test.js

/**
 * Every row-staggered board is the one its source publishes: the maintainer
 * found the Mac board drawn with a PC's bottom row, its left Ctrl as wide as
 * its left Shift and a space bar of 6.25 units where Apple's has 5 (2026-12-23).
 */

import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
	GEOMETRIES,
	LAYOUT_CODES,
	geometryProblems,
	getGeometry
} from '../../../src/common/index.js';
import { REFERENCE, widthsOf } from './reference_widths.js';

const TOLERANCE = 1e-6;
const near = (a, b) => Math.abs(a - b) < TOLERANCE;

/** The spans a row draws: an L Enter by the part it has there, a stacked pair once. */
function spansOf(geometry, y) {
	const spans = geometry.keys
		.filter((key) => key.y === y || (key.bottom && key.y === y - 1))
		.map((key) => {
			const part = key.bottom && key.y === y - 1 ? key.bottom : key;
			return { x: part.x, w: part.w ?? 1, id: key.id, lower: part === key.bottom };
		});
	return spans.sort((a, b) => a.x - b.x);
}

test('every row-staggered geometry has a published reference', () => {
	const staggered = Object.values(GEOMETRIES)
		.filter((geometry) => geometry.family === 'row_staggered')
		.map((geometry) => geometry.id);
	assert.deepEqual(staggered.sort(), Object.keys(REFERENCE).sort());
	for (const { source } of Object.values(REFERENCE)) assert.match(source, /^(?:https:|measured)/);
});

for (const [id, { edge, rows }] of Object.entries(REFERENCE))
	test(`${id} has its reference's widths, row by row, and one right edge`, () => {
		const geometry = getGeometry(id);
		rows.forEach((text, y) => {
			const spans = spansOf(geometry, y);
			// The upper part of the ISO Enter is not a key of its own in the reference.
			const enter = geometry.keys.find((key) => key.code === 'Enter');
			const measured = spans.filter(
				(span) => !(enter.bottom && enter.y === y && span.id === 'Enter')
			);
			const expected = widthsOf(text);
			assert.equal(measured.length, expected.length, `row ${y}: ${measured.map((s) => s.id)}`);
			measured.forEach((span, index) =>
				assert.ok(
					near(span.w, expected[index]),
					`row ${y}, ${span.id}: ${span.w}, not ${expected[index]}`
				)
			);
			const last = spans[spans.length - 1];
			assert.ok(near(last.x + last.w, edge), `row ${y} ends at ${last.x + last.w}, not ${edge}`);
			spans.slice(1).forEach((span, index) => {
				const before = spans[index];
				assert.ok(
					near(before.x + before.w, span.x),
					`row ${y}: a gap or overlap before ${span.id}`
				);
			});
		});
	});

test('no key of a row-staggered board is unlabelled, its function row included', () => {
	for (const id of Object.keys(REFERENCE)) {
		const geometry = getGeometry(id, { functionRow: true });
		assert.deepEqual(geometryProblems(geometry), [], id);
		for (const key of geometry.keys)
			assert.ok(key.legend || LAYOUT_CODES.includes(key.code), `${id}: ${key.id} shows nothing`);
		const top = geometry.keys.filter((key) => key.y < 0);
		const end = Math.max(...top.map((key) => key.x + (key.w ?? 1)));
		assert.ok(near(end, REFERENCE[id].edge), `${id}: its function row ends at ${end}`);
	}
	assert.throws(() => getGeometry('ergodox', { functionRow: true }), /no function row/);
});

test('the Mac keyboard: Ctrl narrower than the left Shift, a space bar of 5 units', () => {
	const width = (id, code) => getGeometry(id).keys.find((key) => key.code === code).w ?? 1;
	assert.equal(width('apple_iso', 'ControlLeft'), 1);
	assert.equal(width('apple_iso', 'ShiftLeft'), 1.25);
	assert.equal(width('apple_iso', 'Space'), 5);
	assert.equal(width('apple_iso_keypad', 'Space'), 6);
});
