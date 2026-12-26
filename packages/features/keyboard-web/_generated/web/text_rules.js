// packages/features/keyboard-web/_generated/web/text_rules.js

// ==========================================
// AUTO-GENERATED — do not edit manually
// Source: packages/analysis/analyzer/src/common/shortcut_typing/shortcut_typing.js
// Run: node tools/build/site/gen-keyboard-web-rules.cjs
// ==========================================

// The analyzer twin of the drivers rules, its source text verbatim.
// isHotstringWordChar: _shared/core/text/engine/utils_core.lua
// is_hotstring_word_char. layoutMagicChar: magic_key_rules.lua layout_default.

const QUOTE_WORD_BOUNDARIES = new Set(['\u201C', '\u201D', '\u00AB', '\u00A0', '\u202F', '\u2018', '\u2019', '\u201A', '\u201E', '\u2039', '\u300C', '\u300E', '\u00BB', '\u203A']);

/** @type {(char: string|null|undefined) => boolean} */
export const isHotstringWordChar = function isWordChar(c) {
	if (!c || QUOTE_WORD_BOUNDARIES.has(c)) return false;
	if (c.codePointAt(0) > 127) return true;
	return c === '@' || /^[A-Za-z0-9_]$/.test(c);
};

/** @type {(baseOf: (code: string) => (string|null), magicKey: {families: object[], fallback: string}) => string} */
export const layoutMagicChar = function layoutMagicChar(baseOf, magicKey) {
	for (const family of magicKey.families)
		if (Object.entries(family.base).every(([code, c]) => baseOf(code) === c))
			return family.default_char;
	return magicKey.fallback;
};
