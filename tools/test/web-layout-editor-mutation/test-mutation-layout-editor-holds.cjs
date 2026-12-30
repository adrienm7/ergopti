// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-holds.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — Held Keys in the Preview
 * DESCRIPTION:
 * What a tap-hold types once its time has passed, with no other key pressed yet: the
 * hold starts at its threshold, so the next key and a late release find it held.
 * And a side modifier that a layout uses as its own modifier.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const {
	layer,
	openSource,
	key,
	strike,
	output
} = require('../lib/mutation-layout-editor-tools.cjs');

const BASE = layer('base', [], 'KeyA = { text = "a" }');
const HOLD =
	'[[tap_holds]]\nkey = "Space"\ntap = { text = "t" }\nhold_modifier = "shift"\n' +
	'threshold_ms = 180\n';
const SHORTCUT =
	'[[shortcuts]]\nkey = "KeyA"\nmodifiers = ["shift"]\nsend_key = "KeyC"\n' +
	'send_modifiers = ["control"]\n';

test('a key held past its threshold is a modifier for the next key', async () => {
	const page = await openSource(HOLD + SHORTCUT + BASE);
	key(page, 'keydown', 'Space');
	await page.advance(250);
	strike(page, 'KeyA');
	key(page, 'keyup', 'Space');
	assert.equal(output(page), '⟨control+KeyC⟩');
});

test('a release delivered late, after the hold has started, types no tap', async () => {
	const page = await openSource(HOLD + BASE);
	const pressed = page.env.clock.now;
	key(page, 'keydown', 'Space');
	await page.advance(250);
	key(page, 'keyup', 'Space', { timeStamp: pressed + 179 });
	assert.equal(output(page), '');
});

test('the right Alt key, taken as a modifier of the layout, opens its layer', async () => {
	const page = await openSource(
		'[[modifiers]]\nid = "lay"\nmode = "held"\nkeys = ["AltRight"]\n' +
			BASE +
			layer('lay', ['lay'], 'KeyA = { text = "L" }')
	);
	key(page, 'keydown', 'AltRight');
	strike(page, 'KeyA');
	key(page, 'keyup', 'AltRight');
	assert.equal(output(page), 'L');
});
