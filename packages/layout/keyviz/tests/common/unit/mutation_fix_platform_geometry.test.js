// packages/layout/keyviz/tests/common/unit/mutation_fix_platform_geometry.test.js

/**
 * ==============================================================================
 * MODULE: Platform Geometry Inherited Key Regression
 * DESCRIPTION:
 * A form that names an Object.prototype member returned that member instead of
 * throwing: only the platform was checked.
 * ==============================================================================
 */

import test from 'node:test';
import assert from 'node:assert/strict';
import { platformGeometry } from '../../../src/common/geometries/index.js';

test('an inherited name is no platform and no form (platform-geometry-inherited)', () => {
	for (const name of ['toString', 'constructor', 'hasOwnProperty', 'valueOf', '__proto__']) {
		assert.throws(() => platformGeometry('macos', name), /no default geometry/, name);
		assert.throws(() => platformGeometry(name), /no default geometry/, name);
	}
});
