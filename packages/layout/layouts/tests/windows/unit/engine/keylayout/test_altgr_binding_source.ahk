; tests/unit/layouts/engine/keylayout/test_altgr_binding_source.ahk

; ==============================================================================
; MODULE: AltGr Binding Source Behavior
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

; The same owner with its shared file's reader and its Win broker in the child's hands.
_ABS_InterruptedSource() {
	global _DriverDir, _SharedDir
	Code := "#Requires AutoHotkey v2.0`n#SingleInstance Off`n#NoTrayIcon`n#Warn All, Off`n_BI_Early()`n"
	Code .= 'global _SharedDir := "' . _SharedDir . '"`n'
	for Relative in ["core\text\engine\json.ahk", "layouts\engine\keylayout\parser.ahk", "layouts\engine\keylayout\registry.ahk",
			"layouts\engine\keylayout\emulation.ahk", "tests\fixtures\layouts\binding_interrupted_body.ahk"]
		Code .= "#Include " . _DriverDir . "\" . Relative . "`n"
	return Code . "_BI_Main()`n"
}

for _ABS_Row in [
	["initialization", "nothing is registered before the module is initialized with its shared folder"],
	["empty_file", "a shared file without a key is refused"],
	["no_keys", "a shared file without its key list is refused"],
	["keys_not_a_list", "a shared file whose keys are not a list is refused"],
	["decorated_table", "a table that carries something of its own is refused"],
	["unknown_scan", "a shared file with a malformed scan code is refused"],
	["repeated_scan", "a shared file that lists a key twice is refused"],
	["reentered", "a registration started while the shared file is read refuses both"],
	["reentered_late", "a registration started while the keys are checked refuses both"],
	["registered_meanwhile", "a registration completed elsewhere meanwhile is refused"],
	["guard_replaced", "a registration whose guard was replaced is refused"],
	["prefix_replaced", "an AltGr key replaced in mid-registration is refused"],
	["unregistered_at_end", "a registration withdrawn as it ends issues no source"],
	["slot_replaced", "a callback replaced afterwards withdraws the source for good"],
	["graph_replaced", "a captured layout whose reader was replaced is refused"],
	["data_changed", "a layout that changes while it is prepared is not published"]
]
	Test("AltGr binding interruption: " . _ABS_Row[2], _LRPS_LevelCustody.Bind(0, false, _ABS_InterruptedSource,
		[_ABS_Row[1], LayoutRegistry_BundledDir() . _KLT_Entry("ergol")["file"]], "PASS binding-interrupted"))
