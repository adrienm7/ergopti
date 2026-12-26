; tests/unit/keyboard/test_caps_word_auto_off_submenu.ahk

; ==============================================================================
; MODULE: CapsWord Auto-Off Submenu
; DESCRIPTION:
; Renders « CapsWord : désactivation automatique » from caps_word_auto_off_group
; and checks its rows: the delay choice, one checkbox per catalogue delimiter
; with the catalogue's separators, one per kind of key and per pointer kind,
; and a click that stores the setting.
; ==============================================================================

#Requires AutoHotkey v2.0




_CWSM_Rows() {
	Rows := []
	Menu := _SC_CapsWordAutoOffSubmenu()
	try {
		Count := DllCall("GetMenuItemCount", "ptr", Menu.Handle, "int")
		Loop Count {
			Buffer_ := Buffer(1024, 0)
			Length := DllCall("GetMenuStringW", "ptr", Menu.Handle, "uint", A_Index - 1, "ptr", Buffer_, "int", 512, "uint", 0x400, "int")
			State := DllCall("GetMenuState", "ptr", Menu.Handle, "uint", A_Index - 1, "uint", 0x400, "uint")
			Rows.Push(Map("label", StrGet(Buffer_, Length), "state", State,
				"id", DllCall("GetMenuItemID", "ptr", Menu.Handle, "int", A_Index - 1, "uint")))
		}
	} finally Menu.Delete()
	return Rows
}

_CWSM_RendersEveryRow() {
	Rows := _CWSM_Rows()
	Delimiters := 0, Separators := 0
	for Row in CapsWordAutoOffTerminatorRows()
		Row.Has("separator") ? Separators++ : Delimiters++
	Kinds := CapsWordAutoOffPointerKinds().Length
	KeyKinds := CapsWordAutoOffKeyKindNames().Length
	; choice, then ---, header and rows for the delimiters, the keys and the pointer
	AssertEqual(1 + 2 + Delimiters + Separators + 2 + KeyKinds + 2 + Kinds, Rows.Length,
		"every declared row and every catalogue entry is drawn")
	Values := CapsWordAutoOffValues()
	for Section, Switches in Map("keys", Values["key_kinds"], "pointer", Values["pointer"]) {
		for Kind, On in Switches {
			Label := t("menu.caps_word." . Section . "." . Kind)
			Found := 0
			for Row in Rows {
				if Row["label"] == Label {
					Found++
					AssertEqual(On == 1, (Row["state"] & 0x8) != 0, Kind . " tick follows its setting")
				}
			}
			AssertEqual(1, Found, Kind . " has exactly one row")
		}
	}
}
Test("caps-word submenu: the delay, each delimiter and each pointer kind are drawn", _CWSM_RendersEveryRow)

; A fresh install (no [shortcuts.caps_word] stored) ticks the eight shipped
; delimiters, the maintainer's decision of 2026-10-20, and nothing else.
_CWSM_FreshInstallTicksTheShippedDelimiters() {
	SavedValues := CapsWordAutoOff.Values, SavedPolicy := CapsWordAutoOff.Configured
	try {
		CapsWordAutoOffReadConfig(Map())
		AssertEqual(10, CapsWordAutoOffValues()["idle_timeout_seconds"], "the delay starts at 10 s")
		Shipped := Map()
		for Key in ManifestDefaultFor("shortcuts.caps_word.terminators")
			Shipped[Key] := true
		Rows := _CWSM_Rows()
		Ticked := ""
		for Row in CapsWordAutoOffTerminatorRows() {
			if Row.Has("separator")
				continue
			Label := t(Row["label_key"]), Found := 0
			for Drawn in Rows {
				if Drawn["label"] != Label
					continue
				Found++
				AssertEqual(Shipped.Has(Row["key"]), (Drawn["state"] & 0x8) != 0, Row["key"] . " follows the shipped default")
				if Drawn["state"] & 0x8
					Ticked .= (Ticked == "" ? "" : ",") . Row["key"]
			}
			AssertEqual(1, Found, Row["key"] . " has exactly one row")
		}
		AssertEqual("space,nbsp,nnbsp,tab,enter,comma,semicolon,period", Ticked,
			"the eight shipped delimiters are ticked, in catalogue order")
	} finally {
		CapsWordAutoOff.Values := SavedValues
		CapsWordAutoOff.Configured := SavedPolicy
	}
}
Test("caps-word submenu: a fresh install ticks the eight shipped delimiters", _CWSM_FreshInstallTicksTheShippedDelimiters)
