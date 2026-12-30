// tools/test/web-layout-editor-mutation/test-mutation-keyboard-map-fix-no-layer.cjs

/**
 * ==============================================================================
 * MODULE: « My keyboard » — The Layers View Without a Layer
 * DESCRIPTION:
 * A key whose hold runs an action, on a keyboard where no hold opens a layer: the
 * « Layers » view leaves it quiet. It once marked it as the key to hold.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { openPage } = require('../lib/mutation-keyboard-map-page.cjs');
const { row, snapshot } = require('../lib/mutation-keyboard-map-snapshot.cjs');

test('with no layer, no key is marked as held for one', () => {
	const rows = [row('tap_hold', ['caps_lock'], { hold: true, action: 'copy' })];
	const page = openPage(snapshot({ levels: {}, rows }));
	page.choose('view-layers');
	assert.deepEqual(
		Object.entries(page.drawn().options.keys)
			.filter(([, key]) => (key.classes || []).includes('km-held'))
			.map(([code]) => code),
		[]
	);
});
