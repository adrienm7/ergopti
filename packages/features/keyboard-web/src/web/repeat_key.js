// packages/features/keyboard-web/src/web/repeat_key.js

/**
 * ==============================================================================
 * MODULE: Repeat and Magic Key (browser)
 * DESCRIPTION:
 * The two magic-key rules the site's hotstring composer calls: the repeat
 * (the magic key typed after a character no hotstring claimed doubles that
 * character, mid-word only: « po★ » gives « poo », « c★ » stays for the text
 * expansions) and the magic key's default character on the layout that types
 * (« ù » on AZERTY, « ; » on QWERTY, the manifest default « ★ » elsewhere).
 *
 * FEATURES & RATIONALE:
 * 1. One word rule: is_hotstring_word_char of _shared/core/text/engine, through
 *    the analyzer's JavaScript twin (generated text_rules.js), minus the
 *    delimiters the user enabled, as linux/hotstrings/engine/repeat_key.lua
 *    resolve() and the Windows and macOS engines read it.
 * 2. One layout rule: magic_key.json's families through the analyzer's
 *    layoutMagicChar, the twin of _shared/hotstrings/engine/magic_key_rules.lua.
 * 3. Same answers: both replay the drivers' corpora hotstrings/
 *    repeat_key_vectors.json and magic_key_vectors.json
 *    (tools/test/test-keyboard-web-corpora.cjs).
 * 4. Pure and fail fast: strings in, a decision out; a malformed argument
 *    throws instead of being read as « no repeat ».
 * ==============================================================================
 */

import { MAGIC_KEY, TERMINATORS } from '../../_generated/web/keyboard_data.js';
import { isHotstringWordChar, layoutMagicChar } from '../../_generated/web/text_rules.js';
import { deepFreeze } from './freeze.js';

export { isHotstringWordChar };

// ============================
// ======= 1/ Constants =======
// ============================

/** The character hotstring data writes the magic key with. */
export const MAGIC_KEY_MARKER = MAGIC_KEY.marker;
/** The manifest default of hotstrings.trigger_char. */
export const DEFAULT_MAGIC_KEY = MAGIC_KEY.trigger_char_default;
/** The manifest default and recommended value of hotstrings.repeat_key_enabled. */
export const REPEAT_KEY_ENABLED = deepFreeze({
	default: MAGIC_KEY.repeat_key_enabled_default,
	recommended: MAGIC_KEY.repeat_key_enabled_recommended
});

const FAMILIES = deepFreeze(structuredClone(MAGIC_KEY.layout_families));
const NO_REPEAT = Object.freeze({ fires: false });

// ============================
// ======= 2/ Delimiters ======
// ============================

/**
 * The delimiter characters enabled out of the box, the consumed slot (the
 * magic key) holding `magicKey`, as Terminators.updateMagicKey() sets it.
 * @param {string} magicKey The magic key in effect.
 * @returns {Set<string>}
 */
export function defaultDelimiterChars(magicKey) {
	requireMagicKey(magicKey);
	const chars = new Set();
	for (const def of TERMINATORS) {
		if (def.separator || !def.default_enabled) continue;
		if (def.consume) chars.add(magicKey);
		else for (const char of def.chars) chars.add(char);
	}
	return chars;
}

function requireMagicKey(magicKey) {
	if (typeof magicKey !== 'string' || magicKey === '')
		throw new TypeError('repeat_key: the magic key must be a non-empty string');
}

// ==========================
// ======= 3/ Repeat ========
// ==========================

/**
 * Decides what a magic key typed after `buffer` produces when no hotstring
 * matched: the character before it doubled, or nothing.
 * @param {string} buffer The typed buffer INCLUDING the magic key just typed.
 * @param {string} magicKey The magic key in effect.
 * @param {{delimiterChars: Set<string>, startIsWordBoundary?: boolean}} options
 *   delimiterChars: the end characters enabled now (a delimiter ends a word);
 *   startIsWordBoundary: whether the buffer's own start abuts a word boundary
 *   (true unless the buffer may begin inside an older word).
 * @returns {{fires: false} | {fires: true, replacement: string, backspaceCount: 1}}
 *   When it fires, erase the magic key (one character) and type `replacement`.
 */
export function repeatKey(buffer, magicKey, options) {
	if (typeof buffer !== 'string') throw new TypeError('repeat_key: the buffer must be a string');
	requireMagicKey(magicKey);
	const { delimiterChars, startIsWordBoundary = true } = options || {};
	if (!(delimiterChars instanceof Set))
		throw new TypeError('repeat_key: delimiterChars must be the Set of enabled end characters');
	if (typeof startIsWordBoundary !== 'boolean')
		throw new TypeError('repeat_key: startIsWordBoundary must be a boolean');
	// It fires on the keystroke that typed the key, never on older history.
	if (!buffer.endsWith(magicKey)) return NO_REPEAT;
	const before = Array.from(buffer.slice(0, buffer.length - magicKey.length));
	const previous = before.at(-1);
	// A second magic key is a second trigger, not a repeat of the first.
	if (previous === undefined || previous === magicKey) return NO_REPEAT;
	const wordChar = (char) => isHotstringWordChar(char) && !delimiterChars.has(char);
	// Only a word's second letter or later repeats: its first is where the
	// user asks for a text expansion.
	if (!wordChar(previous)) return NO_REPEAT;
	const beforePrevious = before.at(-2);
	if (beforePrevious === undefined || !wordChar(beforePrevious)) return NO_REPEAT;
	// That character is the buffer's first and may be the tail of an older word.
	if (!startIsWordBoundary && before.length === 2) return NO_REPEAT;
	return Object.freeze({ fires: true, replacement: previous, backspaceCount: 1 });
}

// ===============================
// ======= 4/ Layout default =====
// ===============================

/**
 * The default magic key of the layout that types: a family's character when
 * every key it names types that character with no modifier, else the
 * manifest default.
 * @param {(code: string) => (string|null|undefined)} baseTextOf What a
 *   KeyboardEvent.code types at the layout's base level (nothing: null).
 * @returns {string}
 */
export function layoutMagicKey(baseTextOf) {
	if (typeof baseTextOf !== 'function')
		throw new TypeError('repeat_key: the layout probe is missing');
	return layoutMagicChar(baseTextOf, { families: FAMILIES, fallback: DEFAULT_MAGIC_KEY });
}
