// packages/layout/keyviz/tests/web/unit/mutation_mount_keys_2.test.js

/**
 * What a reader does on a mounted board: arrows, Home and End, Enter, Space,
 * Escape and clicks; the layers and dead keys they open, what the status line
 * says of it, and the magnifier that shows the key under the pointer or focus.
 */

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { mounted } from './mutation_mount_keys_helpers.js';

test('the magnifier sits over the middle of its key, inside the board, under it at the top', (t) => {
	const { document, root, hover, magnifier } = mounted(t);
	const boxes = {
		// The magnifier fits in one row only from the left edge.
		KeyQ: { left: 300, top: 200, width: 41, height: 40 },
		KeyW: { left: 52, top: 200, width: 40, height: 40 },
		KeyE: { left: 1030, top: 200, width: 40, height: 40 },
		KeyR: { left: 300, top: 138, width: 40, height: 40 },
		KeyT: { left: 300, top: 137, width: 40, height: 40 }
	};
	document.layout = (element) => {
		if (element === root) return { left: 50, top: 100, width: 1000, height: 400 };
		if (element === magnifier)
			return magnifier.style.left === '0'
				? { left: 50, top: 0, width: 120, height: 30 }
				: { left: 50, top: 0, width: 60, height: 90 };
		return boxes[element.parentElement.getAttribute('data-key-id')];
	};
	const places = {
		KeyQ: ['210px', '62px'],
		KeyW: ['0px', '62px'],
		KeyE: ['880px', '62px'],
		KeyR: ['210px', '0px'],
		KeyT: ['210px', '85px']
	};
	for (const [id, [left, top]] of Object.entries(places)) {
		hover(id);
		assert.deepEqual({ ...magnifier.style }, { left, top }, id);
	}
});
