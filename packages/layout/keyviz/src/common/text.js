// packages/layout/keyviz/src/common/text.js

/**
 * ==============================================================================
 * MODULE: Legend Text
 * DESCRIPTION:
 * Turns what a key types into the text its legend shows: a visible stand-in
 * for spaces and control characters, and a dead key as its bare accent.
 *
 * FEATURES & RATIONALE:
 * 1. A dead key reads as its spacing accent (« ^ », « ¨ »), centred like any
 *    character, never as a combining mark on a dotted circle, which sits off
 *    centre and reads as a broken glyph.
 * 2. A lone combining mark typed as text keeps a dotted circle: it is a
 *    character the key types, not an accent to come.
 * 3. Spaces are told apart: the space, the no-break and the narrow no-break
 *    space each have their own stand-in.
 * ==============================================================================
 */

const DOTTED_CIRCLE = '◌';

// Combining marks and the spacing accent a dead key shows for each.
const SPACING_ACCENTS = Object.freeze({
	0x300: '`',
	0x301: '´',
	0x302: '^',
	0x303: '~',
	0x304: '¯',
	0x306: '˘',
	0x307: '˙',
	0x308: '¨',
	0x30a: '˚',
	0x30b: '˝',
	0x30c: 'ˇ',
	0x327: '¸',
	0x328: '˛'
});

// Stand-ins for the invisible characters a layout types.
const STAND_INS = Object.freeze({
	0x20: '␣',
	0xa0: '⍽',
	0x202f: '␣̲'
});

/** The stand-in of a no-break space typed beside a character. */
export const NO_BREAK_MARK = STAND_INS[0xa0];
/** The stand-in of a narrow no-break space typed beside a character. */
export const NARROW_NO_BREAK_MARK = STAND_INS[0x202f];

const isCombining = (code) => code >= 0x300 && code <= 0x36f;

/**
 * The visible form of a text a key types.
 * @param {string} text - The characters.
 * @returns {string} The text with stand-ins for spaces, controls and lone marks.
 */
export function visibleText(text) {
	if (text === '') return '∅';
	const chars = Array.from(text);
	return chars
		.map((char, index) => {
			const code = char.codePointAt(0);
			if (chars.length === 1 && Object.prototype.hasOwnProperty.call(STAND_INS, code))
				return STAND_INS[code];
			// A no-break space beside a character (« with its space) stays visible.
			if (code === 0xa0 || code === 0x202f) return STAND_INS[0xa0];
			if (code < 0x20) return String.fromCodePoint(0x2400 + code);
			if (isCombining(code) && index === 0) return DOTTED_CIRCLE + char;
			return char;
		})
		.join('');
}

/**
 * The bare accent a dead key shows.
 * @param {string} terminator - What the dead key types alone.
 * @returns {string} The spacing accent, or the terminator itself when it is no accent.
 */
export function deadKeyText(terminator) {
	const out = Array.from(String(terminator))
		.filter((char) => char !== DOTTED_CIRCLE)
		.map((char) => {
			const code = char.codePointAt(0);
			if (isCombining(code)) return SPACING_ACCENTS[code] || DOTTED_CIRCLE + char;
			if (code < 0x20) return String.fromCodePoint(0x2400 + code);
			return char;
		})
		.join('')
		.trim();
	return out === '' ? DOTTED_CIRCLE : out;
}

/** Says where a word of an action's legend may break; never drawn. */
export const SOFT_HYPHEN = '\u00AD';

/**
 * The words of an action's legend without their break points.
 * @param {string} words
 * @returns {string}
 */
export function wholeWords(words) {
	return words.replaceAll(SOFT_HYPHEN, '');
}

/** Escapes text for an XML attribute or element. */
export function escapeXml(text) {
	return String(text)
		.replaceAll('&', '&amp;')
		.replaceAll('<', '&lt;')
		.replaceAll('>', '&gt;')
		.replaceAll('"', '&quot;');
}
