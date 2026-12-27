; tests/unit/core/i18n/test_flag_icon_size.ahk

; ==============================================================================
; MODULE: Flag Icon Size Tests
; DESCRIPTION:
; Which screen metric a language row's flag follows: the width Windows gives a
; small menu icon. Its height is a metric of its own, equal on most screens.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\isolated_locale.ahk

; A screen whose small icons are Width wide and Height tall.
_FIS_Metric(Width, Height, Index) {
	if Index == 49
		return Width
	if Index == 50
		return Height
	throw ValueError("unexpected metric " . Index)
}

_FIS_WidthDecides(Probe, Folder) {
	global _ImgDir
	Flags := Folder . "flags"
	DirCreate(Flags)
	_I18nIso_Write(Flags . "\qa.bmp", "x")
	_ImgDir := RTrim(Folder, "\")
	Loaded := []
	Load(Path, Options) {
		Loaded.Push(Path . "|" . Options)
		return 1000 + Loaded.Length
	}
	Seams := _TXM_Seams()
	Icons := []
	try {
		for Size in [[20, 30], [20, 40], [24, 40]] {
			Seams.Stub(SysGet, _FIS_Metric.Bind(Size[1], Size[2]))
			Icons.Push(I18nFlagMenuIcon("qa", Load))
			Seams.Restore()
		}
	} finally {
		Seams.Restore()
		for Size in [20, 24, 30, 40]
			if I18nFlagMenuIconCache().Has("qa@" . Size)
				I18nFlagMenuIconCache().Delete("qa@" . Size)
	}
	AssertEqual("HBITMAP:*1001", Icons[1])
	AssertEqual(Icons[1], Icons[2], "another height keeps the loaded flag")
	AssertEqual("HBITMAP:*1002", Icons[3], "another width loads the flag at its size")
	AssertEqual(2, Loaded.Length)
	AssertEqual(Flags . "\qa.bmp|w20 h-1", Loaded[1])
	AssertEqual(Flags . "\qa.bmp|w24 h-1", Loaded[2])
}
Test("locale menu: a flag follows the width of the menu's small icons", () => _I18nIso_Run(_FIS_WidthDecides))
