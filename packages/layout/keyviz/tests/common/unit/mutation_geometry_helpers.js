// packages/layout/keyviz/tests/common/unit/mutation_geometry_helpers.js

/**
 * The geometry schema, drawing helpers, row builders and catalogue, each held
 * at its boundaries: what is refused and with which message, where two keys
 * start to overlap, the box of a turned key and the exact outline of an L.
 */

import assert from 'node:assert/strict';
import { geometryProblems } from '../../../src/common/index.js';

export const BASE = { id: 'probe', name: 'Probe', family: 'ortholinear' };

export const key = (extra = {}) => ({ id: 'A', x: 0, y: 0, ...extra });

export const check = (keys, extra = {}) => geometryProblems({ ...BASE, ...extra, keys });

/** The problems of one key alone. */
export const one = (extra) => check([key(extra)]);

// =====================================
// =====================================
// ======= 1/ Overlapping keys =========
// =====================================
// =====================================

export const pair = (first, second) => check([key(first), key({ id: 'B', ...second })]);

export const OVERLAP = ['keys A and B overlap'];

// =================================
// =================================
// ======= 2/ Drawing ==============
// =================================
// =================================

export const near = (actual, expected) => {
	for (const [field, value] of Object.entries(expected))
		assert.ok(Math.abs(actual[field] - value) < 1e-9, `${field}: ${actual[field]} != ${value}`);
};

export const L_KEY = { x: 10, w: 1.5, h: 2, bottom: { x: 10.25, w: 1.25 } };
