// tools/test/analyzer-formats/fingering_editor.fixes.test.cjs

/**
 * ==============================================================================
 * MODULE: Fingering Editor Regression Tests
 * DESCRIPTION:
 * Faults fingering_editor.js had: a stored set naming an unknown keyboard
 * stopped its start, a refusal made before any mount was never shown, a refused
 * change stayed in the finger list, and a key the board lacks kept its line.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { page, tick, EN, KEY } = require('./fingering_editor.page.cjs');

const word = (id) => EN[`layout_analysis.fingering.${id}`];
const NOT_A_SET = word('invalid').replace(
	'{reason}',
	EN['layout_analysis.error.fingering_not_object']
);
const UNKNOWN = JSON.stringify({ version: 2, profiles: { nothing: {} } });
const GOOD = JSON.stringify({
	version: 2,
	profiles: { iso: { id: 'custom', name: '', fingers: { KeyT: 'ri' }, home: {} } }
});

/** The status line says a refusal. */
function says(editor, words) {
	assert.equal(editor.status.textContent, words);
	assert.equal(editor.status.className, 'la-error');
}

/** (fingering-unknown-keyboard) The start says it and still follows other pages. */
function unknownKeyboardAtStart() {
	const p = page({ loading: true, saved: UNKNOWN });
	const shown = p.editor();
	p.document.dispatchEvent({ type: 'DOMContentLoaded' });
	says(shown, word('load_failed'));
	p.storage.values.set(KEY, GOOD);
	p.storageEvent();
	assert.deepEqual(p.FINGERING.current('iso').fingers, { KeyT: 'ri' });
	p.storage.values.set(KEY, UNKNOWN);
	p.storageEvent();
	says(shown, word('load_failed'));
	assert.deepEqual(p.FINGERING.current('iso').fingers, { KeyT: 'ri' }, 'the old one stays');
}

/** (fingering-unknown-keyboard) A host's set is refused the same way. */
async function unknownKeyboardFromHost() {
	const p = page({ host: { loadProfile: () => Promise.resolve(JSON.parse(UNKNOWN)) } });
	const shown = p.editor();
	await tick();
	says(shown, word('load_failed'));
}

/** (fingering-unsaid-refusal) The page starts before the Comparer mounts. */
async function refusalBeforeMount() {
	const p = page({ loading: true, saved: JSON.stringify({ version: 1 }) });
	p.document.dispatchEvent({ type: 'DOMContentLoaded' });
	const shown = p.editor();
	says(shown, NOT_A_SET);
	// Told again in the page's language once its strings change.
	p.window._i18n_strings['layout_analysis.error.fingering_not_object'] = 'autre';
	p.document.dispatchEvent({ type: 'i18n:applied' });
	says(shown, word('invalid').replace('{reason}', 'autre'));
	p.storage.values.set(KEY, GOOD);
	p.storageEvent();
	for (const editor of [shown, p.editor()])
		assert.equal(editor.status.textContent, word('custom'), 'a good set ends it');

	const failing = page({ host: { loadProfile: () => Promise.reject(new Error('disk')) } });
	await tick();
	says(failing.editor(), word('load_failed'));
}

/** A refusal said while the editor is open is reworded with the page's strings. */
function refusalReworded() {
	const p = page();
	const shown = p.editor();
	p.storage.values.set(KEY, JSON.stringify({ version: 1 }));
	p.storageEvent();
	says(shown, NOT_A_SET);
	p.window._i18n_strings['layout_analysis.error.fingering_not_object'] = 'autre';
	p.document.dispatchEvent({ type: 'i18n:applied' });
	says(shown, word('invalid').replace('{reason}', 'autre'));
}

/** (fingering-refused-shown) A refused finger leaves the list on the kept one. */
function refusedChangeNotShown() {
	for (const saved of [undefined, JSON.stringify({ version: 1 })]) {
		const p = page({ saved });
		const e = p.editor();
		e.press('KeyF');
		e.choose(e.fingerSelect, 'lp');
		assert.equal(e.fingerSelect.value, 'li');
		assert.equal(p.FINGERING.current('iso'), null);
		assert.equal(e.status.className, 'la-error');
		assert.match(e.status.textContent, /KeyF/, 'the reason of this change stays');
	}
}

/** (fingering-absent-key) A key the chosen board lacks has no line. */
function absentKeyLine() {
	const p = page();
	let keyboard = 'iso';
	const e = p.editor({ keyboard: () => keyboard });
	e.press('IntlBackslash');
	assert.equal(e.keyLine.hidden, false);
	keyboard = 'ansi';
	e.api.draw();
	assert.equal(e.keyLine.hidden, true);
}

module.exports = async () => {
	unknownKeyboardAtStart();
	await unknownKeyboardFromHost();
	await refusalBeforeMount();
	refusalReworded();
	refusedChangeNotShown();
	absentKeyLine();
};
