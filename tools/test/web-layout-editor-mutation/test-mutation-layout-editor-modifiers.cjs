// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-modifiers.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — Sided Modifiers
 * DESCRIPTION:
 * How layers reached by each built-in and sided modifier are named, and what
 * each physical modifier key reaches in « Try it ».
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

/** A page with one layer per modifier id, each typing its own mark on KeyA. */
async function onePerModifier(marks) {
	const layers = Object.entries(marks).map(([id, mark]) =>
		layer(`l_${id}`, [id], `KeyA = { text = "${mark}" }`)
	);
	return openSource(BASE + layers.join(''));
}

// ===============================
// ======= 1/ Names ==============
// ===============================

test('a layer chip names each modifier as the keycaps do, either side alike', async () => {
	const names = {
		shift_left: 'Shift',
		shift_right: 'Shift',
		control_left: 'Ctrl',
		control_right: 'Ctrl',
		control: 'Ctrl',
		alt_left: 'Alt',
		alt: 'Alt',
		meta_left: 'Win / ⌘ / Super',
		meta_right: 'Win / ⌘ / Super',
		meta: 'Win / ⌘ / Super',
		caps_lock: 'Caps Lock'
	};
	const layers = Object.keys(names).map((id) => layer(`l_${id}`, [id], 'KeyA = { text = "x" }'));
	// Right Alt alone is the AltGr level, so a pair shows the name its key has.
	const pair = layer('l_pair', ['alt_right', 'control'], 'KeyA = { text = "x" }');
	const altgr = layer('l_alt_right', ['alt_right'], 'KeyA = { text = "x" }');
	const page = await openSource(BASE + altgr + layers.join('') + pair);
	const chip = (id) => page.get(`#le-layerbar [data-layer="${id}"]`).textContent;
	for (const [id, name] of Object.entries(names)) assert.equal(chip(`l_${id}`), name, id);
	assert.equal(chip('l_pair'), 'AltGr + Ctrl');
});

// ===============================
// ======= 2/ Held sides =========
// ===============================

for (const [code, id] of [
	['ShiftLeft', 'shift_left'],
	['ShiftRight', 'shift_right'],
	['ControlLeft', 'control_left'],
	['ControlRight', 'control_right'],
	['AltLeft', 'alt_left'],
	['AltRight', 'alt_right'],
	['MetaLeft', 'meta_left'],
	['MetaRight', 'meta_right']
]) {
	test(`holding ${code} reaches the ${id} layer until released`, async () => {
		const page = await onePerModifier({ [id]: 'x' });
		page.run("LayoutEditorModel.previewTypist = () => { throw new Error('table refused'); };");
		key(page, 'keydown', code);
		strike(page, 'KeyA');
		key(page, 'keyup', code);
		strike(page, 'KeyA');
		assert.equal(output(page), 'xa');
	});
}
