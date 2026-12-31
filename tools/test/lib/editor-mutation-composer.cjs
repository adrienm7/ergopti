// tools/test/lib/editor-mutation-composer.cjs

/**
 * ==============================================================================
 * MODULE: Layout Composer Test Harness
 * DESCRIPTION:
 * Loads composer_model.js and declaration_edits.js from {editor} and builds the small .keylayout
 * texts the composer mutation tests read.
 *
 * FEATURES & RATIONALE:
 * 1. One loader for every file of the composer tests.
 * 2. The package source runs, never the app mount: a mutation run changes the
 *    package file.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { runScript, scriptPath } = require('./layout-editor-package.cjs');

runScript(scriptPath(['src', 'common', 'layout_composer', 'composer_model.js']));
runScript(scriptPath(['src', 'common', 'layout_composer', 'declaration_edits.js']));
const Composer = globalThis.LayoutComposer;
const Edits = globalThis.LayoutComposerEdits;

/** Asserts that a call is refused with one stable code and message. */
function refuses(call, code, message, label) {
	assert.throws(
		call,
		(error) => {
			assert.ok(error instanceof Composer.ComposerError, `${label}: ${error}`);
			assert.ok(error instanceof Error, label);
			assert.equal(error.name, 'ComposerError', label);
			assert.equal(error.code, code, label);
			assert.equal(error.message, message, label);
			return true;
		},
		label
	);
}

const LAYOUT_TAG = '<layout first="0" last="0" mapSet="s" modifiers="m"/>';
const SHIFT_MAP =
	'<modifierMap id="m" defaultIndex="0"><keyMapSelect mapIndex="1"><modifier keys="anyShift"/></keyMapSelect></modifierMap>';

/** A .keylayout from its parts; every part has a plain default. */
function keylayout({
	open = '<keyboard id="-7" name="Mini">',
	layouts = LAYOUT_TAG,
	modifiers = SHIFT_MAP,
	sets = '<keyMapSet id="s"><keyMap index="0"><key code="0" output="a"/></keyMap></keyMapSet>',
	actions = '',
	terminators = ''
} = {}) {
	return (
		`${open}<layouts>${layouts}</layouts>${modifiers}${sets}` +
		`<actions>${actions}</actions><terminators>${terminators}</terminators></keyboard>`
	);
}

/** One keyMapSet "s" whose keyMap 0 holds these keys. */
const oneMap = (keys) => `<keyMapSet id="s"><keyMap index="0">${keys}</keyMap></keyMapSet>`;
/** What the keys of keyMap 0 of a text hold, as [code, kind, value]. */
const keysOf = (text, index = 0) =>
	[...Composer.parseModel(text).keyMapSets.get('s').get(index)].map(([code, entry]) => [
		code,
		entry.kind,
		entry.value
	]);

module.exports = { Composer, Edits, refuses, LAYOUT_TAG, SHIFT_MAP, keylayout, oneMap, keysOf };
