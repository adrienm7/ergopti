/**
 * packages/layout/keyviz/tests/web/unit/key_target.test.js
 *
 * ==============================================================================
 * MODULE: Keyviz Key Target Tests
 *
 * DESCRIPTION:
 * A key is a button. However narrow the page, its cap keeps the size of a target:
 * the board scrolls rather than shrink further.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import test from 'node:test';

import { DRAWING } from '../../../src/common/render.js';

const CSS = fs.readFileSync(new URL('../../../src/web/keyviz.css', import.meta.url), 'utf8');

/** WCAG 2.5.5, in CSS pixels. */
const TARGET_PX = 44;
/** The root font size of a browser whose user changed nothing. */
const REM_PX = 16;
/** The narrowest board of the catalogue loses the most to the margin around it. */
const BOARD_UNITS = [12, 15, 22.5];

test('the smallest key drawn is a target of 44 px', () => {
	const [, pitch] = CSS.match(/--keyviz-key-min: ([\d.]+)rem;/) ?? [];
	assert.ok(pitch, 'the least pitch is written in rem, so it follows the text size of the user');
	for (const units of BOARD_UNITS) {
		// The board is as wide as its units ask, its margins taken from that width.
		const unit = (units * pitch * REM_PX) / (units + 2 * DRAWING.margin);
		const cap = unit * (1 - DRAWING.gap);
		assert.ok(cap >= TARGET_PX, `${units} units: a cap of ${cap.toFixed(1)} px`);
	}
});
