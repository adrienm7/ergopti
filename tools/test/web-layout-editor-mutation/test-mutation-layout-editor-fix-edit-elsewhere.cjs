// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-fix-edit-elsewhere.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — An Edit Elsewhere Leaves What Is Typed
 * DESCRIPTION:
 * An edit applied in one place of the page empties the fields it applied and no
 * other: what is typed in another panel, or in another part of the same one, is
 * still there to apply. Another document starts every field again.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { layer, openSource } = require('../lib/mutation-layout-editor-tools.cjs');

const SOURCE = `
[[modifiers]]
id = "thumb"
keys = ["CapsLock"]
mode = "held"

[[magic]]
id = "star"
fallback = "*"
rules = [{ after = "a", types = "b" }]

[[dead_keys]]
id = "acute"
name = "Acute"
terminator = "'"
rules = [{ input = "e", text = "é" }]
${layer('base', [], 'KeyA = { magic = "star" }, KeyB = { text = "b" }, KeyC = { dead_key = "acute" }')}`;

/** Each group of fields, what is typed there, and the edit its own button makes. */
const PLACES = {
	modifier: {
		tool: 'modifiers',
		typed: { 'le-mod-id': 'extra', 'le-mod-keys': 'F13' },
		apply: 'le-mod-add'
	},
	'magic rule': { typed: { 'le-magic-after': 'q', 'le-magic-types': 'u' }, apply: 'le-magic-add' },
	'magic default': {
		typed: { 'le-magic-fallback': '!' },
		apply: 'le-magic-fallback-apply',
		shows: true
	},
	'key name': { typed: { 'le-key-name': 'Star' }, apply: 'le-key-apply', shows: true },
	'tap and hold': {
		typed: { 'le-tap-text': 't', 'le-threshold': '200' },
		apply: 'le-tap-hold-apply',
		shows: true
	},
	'Windows file': {
		tool: 'windows',
		typed: {
			'le-win-locale': 'fr-FR',
			'le-win-layout-id': '0000040c',
			'le-win-dll-name': 'kbdmine'
		},
		apply: 'le-win-klc-apply',
		shows: true
	},
	'Windows flags': {
		tool: 'windows',
		typed: { 'le-win-flags': 'kllf_altgr' },
		apply: 'le-win-flags-apply',
		shows: true
	},
	'Windows function': {
		tool: 'windows',
		typed: { 'le-nls-function': 'kana_toggle' },
		apply: 'le-nls-add'
	},
	'dead key': {
		tool: 'dead_keys',
		typed: { 'le-dead-id': 'grave', 'le-dead-terminator': '`' },
		apply: 'le-dead-add'
	},
	'dead key rule': {
		tool: 'dead_keys',
		typed: { 'le-rule-input': 'a', 'le-rule-output': 'á' },
		apply: 'le-rule-add'
	}
};

/** The page on the magic key, with the tool of a place open. */
async function open(place) {
	const page = await openSource(SOURCE);
	await page.selectKey('KeyA');
	if (place.tool) await page.openTool(place.tool);
	if (place.tool === 'dead_keys') page.click('[data-dead="acute"]');
	return page;
}

const type = (page, place) =>
	Object.entries(place.typed).forEach(([id, text]) => page.type(`#${id}`, text));

const held = (page, place) =>
	Object.fromEntries(Object.keys(place.typed).map((id) => [id, page.get(`#${id}`).value]));

/** Whether both places are on the page at once. */
const together = (one, other) => !one.tool || !other.tool || one.tool === other.tool;

for (const [name, place] of Object.entries(PLACES))
	test(`${name}: what is typed stays over an edit made in each other place`, async () => {
		for (const [elsewhere, other] of Object.entries(PLACES)) {
			// A new dead key is the one edited from then on, with rules of its own.
			if (
				other === place ||
				!together(place, other) ||
				(name === 'dead key rule' && elsewhere === 'dead key')
			)
				continue;
			const page = await open(place.tool ? place : other);
			type(page, place);
			type(page, other);
			const before = page.doc();
			page.click(`#${other.apply}`);
			assert.equal(page.message(), null, elsewhere);
			assert.notDeepEqual(page.doc(), before, elsewhere);
			assert.deepEqual(held(page, place), place.typed, elsewhere);
			page.click('#le-undo');
			assert.deepEqual(page.doc(), before, elsewhere);
			assert.deepEqual(held(page, place), place.typed, `${elsewhere}, undone`);
		}
	});

for (const [name, place] of Object.entries(PLACES))
	test(`${name}: its own edit takes what was typed, and an undo shows what is left`, async () => {
		const page = await open(place);
		const start = held(page, place);
		type(page, place);
		page.click(`#${place.apply}`);
		assert.equal(page.message(), null);
		if (name !== 'dead key rule' || page.get('#le-rule-input'))
			assert.deepEqual(held(page, place), place.shows ? place.typed : start);
		page.click('#le-undo');
		assert.deepEqual(held(page, place), start);
	});

test("the key editor keeps its text over an edit elsewhere, and not over its key's", async () => {
	const page = await openSource(SOURCE);
	await page.selectKey('KeyB');
	await page.openTool('modifiers');
	page.type('#le-text', 'draft');
	page.type('#le-mod-id', 'extra');
	page.type('#le-mod-keys', 'F13');
	page.click('#le-mod-add');
	assert.equal(page.get('#le-text').value, 'draft');
	page.click('#le-apply');
	page.click('#le-undo');
	assert.equal(page.get('#le-text').value, 'b');
});

test('the modifiers checked stay the same ones beside a new one', async () => {
	const page = await openSource(SOURCE);
	await page.selectKey('KeyB');
	await page.openTool('modifiers');
	page.choose('#le-kind', 'key');
	page.check('.le-mapping-fields input[value="thumb"]', true);
	page.click('#le-modifiers button.danger');
	const checked = () =>
		page
			.$$('.le-mapping-fields input')
			.filter((box) => box.checked)
			.map((box) => box.value);
	assert.deepEqual(checked(), []);
	page.check('.le-mapping-fields input[value="shift"]', true);
	page.click('#le-undo');
	assert.deepEqual(checked(), ['shift']);
});

test('a choice the edit took away is not kept', async () => {
	const page = await openSource(SOURCE);
	await page.selectKey('KeyB');
	await page.openTool('modifiers');
	const drawn = page.get('#le-hold').value;
	page.choose('#le-hold', 'modifier:thumb');
	page.type('#le-tap-text', 't');
	page.click('#le-modifiers button.danger');
	assert.equal(page.get('#le-hold').value, drawn);
	assert.equal(page.get('#le-tap-text').value, 't');
});
