// tools/test/lib/mutation-layout-editor-keys.cjs

/**
 * ==============================================================================
 * MODULE: Key Editing on the Layout Editor Page
 * DESCRIPTION:
 * What the tests of the key editors share over the page harness: reading a key
 * of the document, choosing a mapping in the key panel, and the names the Undo
 * button gives the last edit.
 * ==============================================================================
 */

'use strict';

const { boot } = require('./mutation-layout-editor-page.cjs');

/** A page with one board key chosen. */
async function onKey(code, options) {
	const page = await boot(options);
	await page.selectKey(code);
	return page;
}

/** What a key does on a layer for every OS, or for one; undefined when unset. */
function mapping(page, code, layer = 'base', platform = null) {
	const found = page.doc().layers.find((each) => each.id === layer);
	if (!platform) return found.keys[code];
	return ((found.platform_keys || {})[platform] || {})[code];
}

/** Chooses a kind in the key panel, fills its fields and presses « Apply ». */
function applyMapping(page, kind, fields = {}) {
	page.choose('#le-kind', kind);
	for (const [selector, value] of Object.entries(fields)) {
		const field = page.get(selector);
		if (field.localName === 'select') page.choose(field, value);
		else page.type(field, value);
	}
	page.click('#le-apply');
}

/** The step the Undo button would take back, without its shortcut; '' with none. */
function undoStep(page) {
	const name = page.get('#le-undo').getAttribute('aria-label');
	const found = /^Undo: (.*) \([^()]*\)$/.exec(name);
	return found ? found[1] : '';
}

/** The text of every element a selector names. */
const texts = (page, selector) => page.$$(selector).map((node) => node.textContent);

/** The [value, label] pairs of a drop-down. */
const choices = (page, selector) =>
	page.get(selector).options.map((option) => [option.value, option.textContent]);

/** Drags one board key onto another with the pointer, as keyviz reads it. */
function drag(page, from, to, held = {}) {
	const key = (code) => page.get(`#le-board [data-code="${code}"]`);
	page.document.elementFromPoint = () => key(to);
	const start = { button: 0, clientX: 0, clientY: 0 };
	const end = { clientX: 100, clientY: 100 };
	page.fire(key(from).querySelector('.keyviz-button'), 'pointerdown', start);
	page.fire(key(to), 'pointermove', end);
	page.fire(key(to), 'pointerup', { ...end, ...held });
}

module.exports = { onKey, mapping, applyMapping, undoStep, texts, choices, drag };
