// packages/layout/keyviz/tests/common/unit/mutation_geometry_2.test.js

/**
 * The geometry schema, drawing helpers, row builders and catalogue, each held
 * at its boundaries: what is refused and with which message, where two keys
 * start to overlap, the box of a turned key and the exact outline of an L.
 */

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { GEOMETRIES, geometryProblems, getGeometry } from '../../../src/common/index.js';

test('a board with its function row is a read-only copy of the same board', () => {
	for (const id of ['iso', 'iso_laptop', 'iso_75', 'apple_iso']) {
		const full = getGeometry(id, { functionRow: true });
		assert.equal(full.id, id);
		assert.equal(full.name, GEOMETRIES[id].name);
		assert.ok(Object.isFrozen(full) && Object.isFrozen(full.keys), id);
		assert.ok(full.keys.every(Object.isFrozen), id);
		assert.equal(getGeometry(id), GEOMETRIES[id]);
		assert.deepEqual(geometryProblems(full), [], id);
	}
});
