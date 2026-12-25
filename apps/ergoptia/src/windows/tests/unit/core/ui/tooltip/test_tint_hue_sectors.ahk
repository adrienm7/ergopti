; tests/unit/core/ui/tooltip/test_tint_hue_sectors.ahk

; ==============================================================================
; MODULE: Tooltip Tint Hue Sector Tests
; DESCRIPTION:
; The tint keeps only the hue of an accent. These vectors walk the whole colour
; wheel, sector edges included, at two lightnesses and saturations, and are the
; output of the shared reference (_shared/core/ui/data/tooltip/tint.js), exact to
; the last bit where the contract test accepts one unit of drift.
; ==============================================================================

#Requires AutoHotkey v2.0

_TTSE_Wheel(Lightness, Saturation, Expected) {
	Accents := ["FF0000", "FF8000", "FFFF00", "80FF00", "00FF00", "00FF80", "00FFFF", "0080FF", "0000FF",
		"8000FF", "FF00FF", "FF0080", "40C0A0", "73806B"]
	AssertEqual(Accents.Length, Expected.Length)
	_TTK_WithGlobals(Map("UI_HIGH_CONTRAST", false, "_TOOLTIP_DEFAULT_BG_HEX", "242424",
		"_TOOLTIP_LIGHTNESS", Lightness, "_TOOLTIP_SATURATION", Saturation), Walk)
	Walk() {
		for Index, Accent in Accents
			AssertEqual(Expected[Index], _TooltipMixTintHex(Accent), Accent . " at lightness " . Lightness)
	}
}
Test("tooltip tint: every hue sector at the shipped lightness", () => _TTSE_Wheel(0.13, 0.85,
	["3D0505", "3D2105", "3D3D05", "213D05", "053D05", "053D21", "053D3D", "05213D", "05053D", "21053D",
		"3D053D", "3D0521", "053D2F", "1A3D05"]))
Test("tooltip tint: every hue sector on a light panel", () => _TTSE_Wheel(0.7, 0.5,
	["D98C8C", "D9B38C", "D9D98C", "B3D98C", "8CD98C", "8CD9B3", "8CD9D9", "8CB3D9", "8C8CD9", "B38CD9",
		"D98CD9", "D98CB3", "8CD9C6", "A9D98C"]))
Test("tooltip tint: full saturation reaches both ends of a channel", () => _TTSE_Wheel(0.5, 1,
	["FF0000", "FF8000", "FFFF00", "80FF00", "00FF00", "00FF80", "00FFFF", "0080FF", "0000FF", "8000FF",
		"FF00FF", "FF0080", "00FFBF", "61FF00"]))

_TTSE_OnlyAnAccentWithAHueTints() {
	global UI_HIGH_CONTRAST
	AssertEqual("ABCDEF", _TooltipMixTintHex("808C80"), "twelve steps of chroma still read as grey")
	AssertEqual("053D05", _TooltipMixTintHex("808D80"), "thirteen are a hue")
	AssertEqual("3D0505", _TooltipMixTintHex("  #FF0000 "), "a hash and spaces around it are dropped")
	AssertEqual("3D2305", _TooltipMixTintHex("#F80"), "the short form")
	AssertEqual("053D28", _TooltipMixTintHex("4C9"))
	AssertEqual("053D28", _TooltipMixTintHex("4C9F"), "its opacity does not count")
	AssertEqual("053D2F", _TooltipMixTintHex("40C0A0FF"))
	AssertEqual("3D2105", _TooltipMixTintHex("C08040"), "a dull red-led hue")
	AssertEqual("05133D", _TooltipMixTintHex("4060C0"), "a dull blue-led hue")
	for Refused in ["", "#", "FF", "FF000", "FF00000", "FF0000000", "GG0000", "##FF0000", "red"]
		AssertEqual("ABCDEF", _TooltipMixTintHex(Refused), "« " . Refused . " » is no colour")
	UI_HIGH_CONTRAST := true
	AssertEqual("ABCDEF", _TooltipMixTintHex("FF0000"), "a contrast theme keeps its own background")
}
Test("tooltip tint: an accent without a hue, or that is no colour, keeps the default background",
	() => _TTK_WithGlobals(Map("UI_HIGH_CONTRAST", false, "_TOOLTIP_DEFAULT_BG_HEX", "ABCDEF",
		"_TOOLTIP_LIGHTNESS", 0.13, "_TOOLTIP_SATURATION", 0.85), _TTSE_OnlyAnAccentWithAHueTints))

; The colour the user gave the predictions wins; without one the shared violet is used.
_TTSE_LoadingAccentFollowsThePredictionColour() {
	global UI_AI_LOADING_HEX, _HSResolveCache, _HSResolveGen
	Resolved := { Color: "#123456", HasOverride: true, Delay: 1 }
	_HSResolveCache := Map("llm_prediction|", { gen: _HSResolveGen, val: Resolved })
	AssertEqual("#123456", _TooltipResolveAccent("ai_loading"))
	AssertEqual("", _TooltipResolveAccent("prediction"), "a finished prediction has no tint")
	AssertEqual("", _TooltipResolveAccent(""))
	Resolved.Color := ""
	AssertEqual("#AD61FF", _TooltipResolveAccent("ai_loading"))
	UI_AI_LOADING_HEX := ""
	AssertEqual("", _TooltipResolveAccent("ai_loading"), "an unset violet adds no lone hash")
}
Test("tooltip tint: only the loading panel has an accent", () => _TTK_WithGlobals(
	Map("UI_AI_LOADING_HEX", "AD61FF", "_HSResolveCache", Map()), _TTSE_LoadingAccentFollowsThePredictionColour))
