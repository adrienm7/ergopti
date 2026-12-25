// packages/layout/keyviz/tests/common/unit/mutation_fix_soft_hyphen_width.test.js

/**
 * ==============================================================================
 * MODULE: Soft Hyphen Width Regression
 * DESCRIPTION:
 * A soft hyphen that is not broken at is never drawn, so it takes no width. It
 * was measured before a later break, which moved that break earlier.
 * ==============================================================================
 */

import test from 'node:test';
import assert from 'node:assert/strict';
import { fitWords } from '../../../src/common/action_legend.js';

const SOFT = '\u00ad';
// One em per character, so that a width in ems is a count of drawn characters.
const count = (text) => Array.from(text).length;

test('an unbroken soft hyphen does not move a later break', () => {
	for (let room = 1; room <= 8; room++) {
		assert.deepEqual(
			fitWords(`ab${SOFT}cd-ef`, room, 2, count),
			fitWords('abcd-ef', room, 2, count),
			`room ${room}`
		);
	}
});
