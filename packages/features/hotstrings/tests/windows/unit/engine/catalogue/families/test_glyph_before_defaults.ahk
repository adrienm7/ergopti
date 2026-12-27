; tests/unit/hotstrings/engine/catalogue/families/test_glyph_before_defaults.ahk

; ==============================================================================
; MODULE: Category Glyph Before the Shared Defaults
; DESCRIPTION:
; The glyph of a category comes from the shared defaults when nothing else sets
; it. Asked before those defaults are read, the driver shows no glyph: it
; neither fails nor makes one up.
; ==============================================================================

#Requires AutoHotkey v2.0

_GBD_NoGlyphYet() {
	global HOTSTRINGS_GLYPH_MAX_CODEPOINTS, HOTSTRINGS_DEFAULT_GLYPH, HOTSTRINGS_DEFAULT_GLYPH_NAME_KEY, HOTSTRINGS_CATEGORY_DEFAULT_GLYPHS
	Saved := [HOTSTRINGS_GLYPH_MAX_CODEPOINTS, HOTSTRINGS_DEFAULT_GLYPH, HOTSTRINGS_DEFAULT_GLYPH_NAME_KEY, HOTSTRINGS_CATEGORY_DEFAULT_GLYPHS]
	HOTSTRINGS_GLYPH_MAX_CODEPOINTS := "", HOTSTRINGS_DEFAULT_GLYPH := "", HOTSTRINGS_DEFAULT_GLYPH_NAME_KEY := ""
	HOTSTRINGS_CATEGORY_DEFAULT_GLYPHS := Map()
	HotstringsResolveBumpGen()
	try {
		for Category in ["rolls", "personal"] {
			Shown := HotstringsResolve(Category)
			AssertExact("|", Shown.Glyph . "|" . Shown.GlyphNameKey, Category)
		}
	} finally {
		HOTSTRINGS_GLYPH_MAX_CODEPOINTS := Saved[1], HOTSTRINGS_DEFAULT_GLYPH := Saved[2]
		HOTSTRINGS_DEFAULT_GLYPH_NAME_KEY := Saved[3], HOTSTRINGS_CATEGORY_DEFAULT_GLYPHS := Saved[4]
		HotstringsResolveBumpGen()
	}
}
Test("category glyph: none is shown before the shared defaults are read (glyph-before-defaults)", _GBD_NoGlyphYet)
