// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-tools-preview.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Live Preview
 * DESCRIPTION:
 * The « Try it » field of the editor page: what typing shows with dead keys,
 * held and locked modifiers, tap-holds, the Kana level and the Clear button,
 * through the emulation of an OS and, where there is none, the source's layers.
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

const DEAD = `
[[dead_keys]]
id = "circ"
terminator = "^"
rules = [{ input = "a", text = "â" }]
`;
const BASE = layer(
	'base',
	[],
	'KeyA = { text = "a" }, KeyS = { text = "s" }, Backslash = { dead_key = "circ" }'
);
const SHIFT = layer('shift', ['shift'], 'KeyA = { text = "A" }');
const CAPS = layer('caps_lock', ['caps_lock'], 'KeyA = { text = "Ⓐ" }');
const PLAIN = DEAD + BASE + SHIFT + CAPS;

/** The page with its emulation table refused: the preview types the layers themselves. */
async function refused(tables) {
	const page = await openSource(tables);
	page.run("LayoutEditorModel.previewTypist = () => { throw new Error('table refused'); };");
	return page;
}

const CUSTOM = `
[[modifiers]]
id = "held_mod"
mode = "held"
keys = ["ScrollLock"]

[[modifiers]]
id = "locked_mod"
mode = "locked"
keys = ["F13"]
${DEAD}${BASE}
${layer('held_layer', ['held_mod'], 'KeyA = { text = "h" }')}
${layer('locked_layer', ['locked_mod'], 'KeyA = { text = "l" }')}
`;

// ================================
// ======= 1/ Plain typing ========
// ================================

test('an empty field shows its placeholder, then what the keys type', async () => {
	const page = await openSource(PLAIN);
	const bar = page.get('#le-preview-output');
	assert.equal(bar.getAttribute('data-placeholder'), 'Type here with your keyboard');
	assert.equal(output(page), '');
	strike(page, 'KeyA', 'KeyS', 'KeyZ');
	assert.equal(output(page), 'as');
	assert.equal(page.text('#le-preview-title'), 'Try it');
});

test('a dead key waits, then composes with the next key or types its sign', async () => {
	const page = await refused(PLAIN);
	strike(page, 'Backslash');
	assert.equal(output(page), '');
	// A render shows the waiting key under the bar.
	page.editor.render();
	assert.equal(page.text('.le-preview .le-note'), 'Dead key circ waiting for the next key.');
	strike(page, 'KeyA');
	assert.equal(output(page), 'â');
	page.editor.render();
	assert.equal(page.$('.le-preview .le-note'), null);
	strike(page, 'Backslash', 'KeyS');
	assert.equal(output(page), 'â^s');
});

test('a press is kept from the field, but Tab alone moves the focus on', async () => {
	const page = await openSource(PLAIN);
	assert.equal(key(page, 'keydown', 'KeyA', { key: 'a' }).defaultPrevented, true);
	const tab = (mods) => key(page, 'keydown', 'Tab', { key: 'Tab', ...mods }).defaultPrevented;
	assert.equal(tab({}), false);
	assert.equal(tab({ shiftKey: true }), false);
	assert.equal(tab({ ctrlKey: true }), true);
	assert.equal(tab({ altKey: true }), true);
	assert.equal(tab({ metaKey: true }), true);
});

// ==============================
// ======= 2/ Modifiers =========
// ==============================

for (const [name, open] of [
	['the emulation', openSource],
	['the layers alone', refused]
]) {
	test(`Shift held picks the Shift level until released, through ${name}`, async () => {
		const page = await open(PLAIN);
		key(page, 'keydown', 'ShiftLeft');
		strike(page, 'KeyA');
		key(page, 'keyup', 'ShiftLeft');
		strike(page, 'KeyA');
		assert.equal(output(page), 'Aa');
	});

	test(`a Shift pressed before the field had focus counts, through ${name}`, async () => {
		const page = await open(PLAIN);
		key(page, 'keydown', 'KeyA', { shiftKey: true });
		key(page, 'keyup', 'KeyA', { shiftKey: true });
		assert.equal(output(page), 'A');
	});
}

test('Caps Lock on picks the Caps Lock level of the emulation', async () => {
	const page = await openSource(PLAIN);
	key(page, 'keydown', 'KeyA', { states: { CapsLock: true } });
	assert.equal(output(page), 'Ⓐ');
	key(page, 'keydown', 'KeyA', { states: { CapsLock: false } });
	assert.equal(output(page), 'Ⓐa');
});

const KANA = `${DEAD}${BASE}${layer('kana', ['kana'], 'KeyA = { text = "k" }')}`;

test('Alt types the Kana level when no layer selects Alt itself', async () => {
	const page = await refused(KANA);
	for (const side of ['AltLeft', 'AltRight']) {
		key(page, 'keydown', side);
		strike(page, 'KeyA');
		key(page, 'keyup', side);
	}
	key(page, 'keydown', 'KeyA', { altKey: true });
	assert.equal(output(page), 'kkk');
	strike(page, 'KeyA');
	assert.equal(output(page), 'kkka');
});

test('Alt keeps its own layer when one selects it', async () => {
	const page = await refused(`${KANA}${layer('alt', ['alt'], 'KeyA = { text = "@" }')}`);
	key(page, 'keydown', 'AltLeft');
	strike(page, 'KeyA');
	assert.equal(output(page), '@');
});

test('a custom modifier applies while held, or from one press to the next when it locks', async () => {
	const page = await refused(CUSTOM);
	key(page, 'keydown', 'ScrollLock');
	strike(page, 'KeyA');
	key(page, 'keyup', 'ScrollLock');
	strike(page, 'KeyA');
	assert.equal(output(page), 'ha');
	strike(page, 'F13', 'KeyA', 'KeyA');
	assert.equal(output(page), 'hall');
	strike(page, 'F13', 'KeyA');
	assert.equal(output(page), 'halla');
});

// ==============================
// ======= 3/ Tap-holds =========
// ==============================

const TAP_HOLD = `
[[modifiers]]
id = "navlock"
mode = "held"
keys = ["ScrollLock"]

[[tap_holds]]
key = "Space"
tap = { text = "t" }
hold_layer = "nav"
threshold_ms = 180
${DEAD}${BASE}
${layer('nav', ['navlock'], 'KeyA = { text = "n" }')}
`;

test('a tap-hold types its tap when released early and holds after its threshold', async () => {
	const page = await openSource(TAP_HOLD);
	key(page, 'keydown', 'Space');
	await page.advance(100);
	key(page, 'keyup', 'Space');
	assert.equal(output(page), 't');
	key(page, 'keydown', 'Space');
	await page.advance(200);
	strike(page, 'KeyA');
	key(page, 'keyup', 'Space');
	assert.equal(output(page), 'tn');
});

// ============================
// ======= 4/ Clearing ========
// ============================

test('Clear empties the field, forgets a waiting dead key and keeps the focus', async () => {
	const page = await openSource(PLAIN);
	strike(page, 'KeyA', 'Backslash');
	page.click('#le-preview-clear');
	assert.equal(output(page), '');
	assert.equal(page.active, page.get('#le-preview-input'));
	strike(page, 'KeyA');
	assert.equal(output(page), 'a');
	const clear = page.get('#le-preview-clear');
	assert.equal(clear.textContent, '×');
	assert.equal(clear.getAttribute('aria-label'), 'Clear');
	assert.equal(clear.title, 'Clear');
});

test('the field is named by the section title and described by its output', async () => {
	const page = await openSource(PLAIN);
	const field = page.get('#le-preview-input');
	assert.equal(field.getAttribute('aria-labelledby'), 'le-preview-title');
	assert.equal(field.getAttribute('aria-describedby'), 'le-preview-output');
	assert.equal(field.getAttribute('autocomplete'), 'off');
});

test('the preview types through the emulation of the chosen OS', async () => {
	const page = await openSource(PLAIN, { host: { platform: 'linux' } });
	strike(page, 'Backslash', 'KeyA');
	assert.equal(output(page), 'â');
});
