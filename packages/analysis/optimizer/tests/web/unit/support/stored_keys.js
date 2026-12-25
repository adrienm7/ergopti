// packages/analysis/optimizer/tests/web/unit/support/stored_keys.js

/**
 * ==============================================================================
 * MODULE: Stored Keys
 * DESCRIPTION:
 * The names under which the Optimiser and the Studio around it keep things in
 * the browser, read from pages that write them, so no test spells one.
 * ==============================================================================
 */

'use strict';

const { TEXT, change, openPage } = require('./optimizer_page.js');

/** The one key a write adds to a storage. */
function added(storage, write) {
	const before = new Set(storage.entries.keys());
	write();
	const keys = [...storage.entries.keys()].filter((key) => !before.has(key));
	if (keys.length !== 1) throw new Error(`one key expected, got ${keys.join(', ') || 'none'}`);
	return keys[0];
}

let read = null;
/**
 * @returns {Promise<{choices: string, text: string, handOff: string,
 *   editorLayouts: string, scoreSettings: string, fingering: string}>} choices
 *   and text: the page's own; the others: the Studio's, which the page reads.
 */
async function storedKeys() {
	if (read !== null) return read;
	const page = openPage();
	const { window, local, session } = page;
	const files = window.LAYOUT_ANALYSIS_FILES;
	// The mount saved the choices: nothing else has been written yet.
	const [choices] = local.entries.keys();
	change(page.$('lo-corpus'), 'custom');
	const before = new Set(local.entries.keys());
	change(page.$('lo-text'), TEXT);
	await page.clock.advance(files.TEXT_DEBOUNCE_MS);
	const [text] = [...local.entries.keys()].filter((key) => !before.has(key));
	read = Object.freeze({
		choices,
		text,
		handOff: added(session, () => files.handOffToOptimizer('editor_1')),
		editorLayouts: added(local, () => files.publishEditorLayouts([])),
		scoreSettings: files.SETTINGS_KEY,
		fingering: added(local, () =>
			window.LAYOUT_ANALYSIS_FINGERING.restore({
				version: 2,
				profiles: { iso: { fingers: { KeyQ: 'lr' } } }
			})
		)
	});
	return read;
}

module.exports = { storedKeys };
