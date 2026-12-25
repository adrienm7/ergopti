// packages/layout/keyviz/tests/common/unit/mutation_keylayout_canonical_helpers.js

/**
 * The canonical reader against the rules the format and the shared contract
 * state: which XML spellings read as the same tag, what a comment hides, what a
 * stray element is worth, which of two repeated declarations wins, and the
 * exact refusal (code and detail) of each file the reader must not accept.
 */

import assert from 'node:assert/strict';
import { KeylayoutError, readKeylayout } from '../../../src/common/index.js';

// ==========================
// ======= 1/ Helpers =======
// ==========================

export const LAYOUTS = '<layouts><layout first="0" last="0" mapSet="s" modifiers="m"/></layouts>';

export const MODIFIERS =
	'<modifierMap id="m" defaultIndex="0"><keyMapSelect mapIndex="0"><modifier keys=""/></keyMapSelect></modifierMap>';

export const KEYS =
	'<keyMapSet id="s"><keyMap index="0"><key code="0" output="a"/></keyMap></keyMapSet>';

/** A minimal file, any part of which a test replaces; `extra` ends the keyboard. */
export const file = ({ layouts = LAYOUTS, modifiers = MODIFIERS, keys = KEYS, extra = '' } = {}) =>
	`<keyboard name="K">${layouts}${modifiers}${keys}${extra}</keyboard>`;

/** A file whose only keyMap holds the given elements. */
export const withKeys = (elements) =>
	file({ keys: `<keyMapSet id="s"><keyMap index="0">${elements}</keyMap></keyMapSet>` });

/** The keys of the first keyMap of a file. */
export const firstKeys = (text) => readKeylayout(text).key_map_sets[0].key_maps[0].keys;

/** What the reader makes of one attribute value, written as XML. */
export const decoded = (value) =>
	firstKeys(withKeys(`<key code="0" output="${value}"/>`))[0].output;

/** The first selection of a file whose modifier has these tokens. */
export const modifierOf = (keys) =>
	readKeylayout(
		file({
			modifiers: `<modifierMap id="m"><keyMapSelect mapIndex="0"><modifier keys="${keys}"/></keyMapSelect></modifierMap>`
		})
	).selects[0].modifiers[0];

/** Asserts that a file is refused with exactly this code and message. */
export const refuses = (text, code, detail) =>
	assert.throws(
		() => readKeylayout(text),
		(error) => {
			assert.ok(error instanceof KeylayoutError, `${error}`);
			assert.equal(error.name, 'KeylayoutError');
			assert.equal(error.code, code);
			assert.equal(error.message, detail === undefined ? code : `${code}: ${detail}`);
			return true;
		}
	);
