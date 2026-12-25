; tests/unit/layouts/engine/keylayout/test_altgr_binding_source.ahk

; ==============================================================================
; MODULE: AltGr Binding Source Behaviour
; DESCRIPTION:
; The source is issued once per process, from the real hotkey registration, so
; each case runs the emulation in its own child.
; ==============================================================================


; =====================================
; =====================================
; ======= 1/ CHILD AND CASES ==========
; =====================================
; =====================================

_ABS_Source() {
	global _DriverDir, _SharedDir
	Code := "#Requires AutoHotkey v2.0`n#SingleInstance Off`n#NoTrayIcon`n#Warn All, Off`n"
	Code .= 'global _SharedDir := "' . _SharedDir . '"`n'
	for Relative in ["core\text\engine\json.ahk", "core\fs\adapters\file_system.ahk",
			"layouts\engine\keylayout\parser.ahk", "layouts\engine\keylayout\registry.ahk",
			"layouts\engine\keylayout\emulation.ahk", "tests\fixtures\layouts\binding_source_body.ahk"]
		Code .= "#Include " . _DriverDir . "\" . Relative . "`n"
	return Code
}

for _ABS_Row in [
	["issue", "a completed registration issues one source over the AltGr slots"],
	["withdrawn", "a withdrawn registration never revives its source"],
	["incomplete", "a table missing a key is refused before any hotkey"],
	["reordered", "a reordered table is refused before any hotkey"],
	["declaration", "replaced AltGr declarations are refused"],
	["replaced", "a replaced dependency registers without a source"]
]
	Test("AltGr binding source: " . _ABS_Row[2], _LRPS_LevelCustody.Bind(0, false,
		_ABS_Source, [_ABS_Row[1]], "PASS binding-source"))
