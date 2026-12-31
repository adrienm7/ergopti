; tests/unit/hotstrings/engine/dynamic/test_typography_settings.ahk

; ==============================================================================
; MODULE: Typography Settings
; DESCRIPTION:
; What the user's typography choices do: the layer starts as they are saved,
; follows each change at once, reads a damaged value as its default, and the
; menu ticks the language in force.
; ==============================================================================

#Requires AutoHotkey v2.0





; ======================
; ======================
; ======= 1/ Bed =======
; ======================
; ======================

; Runs Body with the settings given, a fresh layer and a recorded writer.
; @param Settings {Map} Leaf names of the section -> value.
_TTS_With(Settings, Body) {
	global _TypographyLayer, Features
	Saved := [_TypographyLayer, Features]
	Features := ManifestBuildFeaturesMap()
	_TypographyLayer := 0
	Node := Features["hotstrings"]["typography"]
	for Leaf, Value in Settings
		Node[Leaf] := Value
	try Body.Call(Node)
	finally _TypographyLayer := Saved[1], Features := Saved[2]
}

_TTS_Leaf(Path) {
	Parts := StrSplit(Path, ".")
	return Parts[Parts.Length]
}





; =========================================
; =========================================
; ======= 2/ Starting and following =======
; =========================================
; =========================================

_TTS_StartsAsSaved() {
	_TTS_With(Map(_TTS_Leaf(ConfigKey.HOTSTRINGS_TYPOGRAPHY_ACTIVE), false), Off)
	Off(Node) {
		global _TypographyLayer
		TypographyLayer_Sync()
		AssertEqual(0, _TypographyLayer, "nothing before the start")
		TypographyLayer_BootStart()
		AssertTrue(IsObject(_TypographyLayer), "the layer is started")
		AssertEqual(0, _TypographyLayer.Engine, "but corrects nothing while it is off")
		Node[_TTS_Leaf(ConfigKey.HOTSTRINGS_TYPOGRAPHY_ACTIVE)] := true
		TypographyLayer_Sync()
		AssertTrue(IsObject(_TypographyLayer.Engine), "the switch works at once")
		Layer := _TypographyLayer
		TypographyLayer_BootStart()
		AssertTrue(_TypographyLayer == Layer, "a second start changes nothing and raises nothing")
	}
}
Test("typography settings: the layer starts as saved and follows the switch (typography-settings)", _TTS_StartsAsSaved)

; Each rule's own switch turns that rule off and leaves the others.
_TTS_EachRuleHasItsSwitch() {
	Rows := Map(
		ConfigKey.HOTSTRINGS_TYPOGRAPHY_APOSTROPHE, ["l", "'", "’"],
		ConfigKey.HOTSTRINGS_TYPOGRAPHY_ELLIPSIS, ["a..", ".", "…"],
		ConfigKey.HOTSTRINGS_TYPOGRAPHY_QUOTES, ["", '"', "«"])
	for Path, Row in Rows {
		for On in [true, false] {
			Settings := Map()
			for Other in Rows
				Settings[_TTS_Leaf(Other)] := (Other == Path) == On
			Settings[_TTS_Leaf(ConfigKey.HOTSTRINGS_TYPOGRAPHY_ACTIVE)] := true
			Settings[_TTS_Leaf(ConfigKey.HOTSTRINGS_TYPOGRAPHY_LANGUAGE)] := "fr"
			_TTS_With(Settings, Body.Bind(Row, On, Path))
		}
	}
	Body(Row, On, Path, Node) {
		global _TypographyLayer
		TypographyLayer_BootStart()
		Before := ""
		for Char in StrSplit(Row[1])
			Typography_Typed(_TypographyLayer.Engine, Char, Before, true), Before .= Char
		Edit := Typography_Typed(_TypographyLayer.Engine, Row[2], Before, true)
		Inserted := IsObject(Edit) ? Edit.Insert : ""
		AssertEqual(On, InStr(Inserted, Row[3], true) > 0,
			Path . (On ? " alone corrects « " : " off leaves « ") . Row[1] . Row[2] . " »")
	}
}
Test("typography settings: each rule has its own switch (typography-settings)", _TTS_EachRuleHasItsSwitch)

_TTS_DamagedValues() {
	Active := _TTS_Leaf(ConfigKey.HOTSTRINGS_TYPOGRAPHY_ACTIVE)
	Language := _TTS_Leaf(ConfigKey.HOTSTRINGS_TYPOGRAPHY_LANGUAGE)
	Read := (Path) => _TypographyLayer_Setting(Path)
	Default := [ManifestDefaultFor(ConfigKey.HOTSTRINGS_TYPOGRAPHY_ACTIVE),
		ManifestDefaultFor(ConfigKey.HOTSTRINGS_TYPOGRAPHY_LANGUAGE)]
	_TTS_With(Map(), Body)
	Body(Node) {
		global Features
		for Value in [2, -1, "true", 0.5, Map()] {
			Node[Active] := Value
			AssertEqual(Default[1], Read(ConfigKey.HOTSTRINGS_TYPOGRAPHY_ACTIVE), "a switch that is no switch")
		}
		for Value in [0, 1] {
			Node[Active] := Value
			AssertEqual(Value, Read(ConfigKey.HOTSTRINGS_TYPOGRAPHY_ACTIVE), "a switch as saved")
		}
		Node[Language] := "xx"
		AssertEqual(Default[2], Read(ConfigKey.HOTSTRINGS_TYPOGRAPHY_LANGUAGE), "a language without rules")
		for Code in TypographyLayer_Languages() {
			Node[Language] := Code
			AssertEqual(Code, Read(ConfigKey.HOTSTRINGS_TYPOGRAPHY_LANGUAGE), "each language with rules")
		}
		Node.Delete(Active)
		AssertEqual(Default[1], Read(ConfigKey.HOTSTRINGS_TYPOGRAPHY_ACTIVE), "a switch never saved")
		Features := unset
		AssertEqual(Default[2], Read(ConfigKey.HOTSTRINGS_TYPOGRAPHY_LANGUAGE), "no configuration yet")
	}
}
Test("typography settings: a damaged value reads as its default (typography-settings)", _TTS_DamagedValues)





; ===========================
; ===========================
; ======= 3/ The menu =======
; ===========================
; ===========================

_TTS_LanguageRows() {
	Language := _TTS_Leaf(ConfigKey.HOTSTRINGS_TYPOGRAPHY_LANGUAGE)
	Codes := TypographyLayer_Languages()
	AssertTrue(Codes.Length > 1, "there is a choice")
	_TTS_With(Map(Language, Codes[2]), Body)
	Body(Node) {
		Written := []
		Rows := TypographyMenuRows((Path, Value) => (Written.Push([Path, Value]), true))
		AssertEqual(1, Rows.Length)
		AssertTrue(InStr(Rows[1]["label"], HotstringsLanguageName(Codes[2])) > 0, "the row names the language in force")
		AssertTrue(InStr(Rows[1]["label"], LabelValue(t("menu.hotstrings.typography.language"), "")) > 0, "and the setting")
		AssertEqual(Codes.Length, Rows[1]["items"].Length, "one row per language")
		Canadian := ""
		for Index, Item in Rows[1]["items"] {
			AssertEqual(HotstringsLanguageName(Codes[Index]), Item["label"])
			if (Codes[Index] == "fr-CA")
				Canadian := Item["label"]
			AssertEqual(Index == 2, Item["checked"], "only the one in force is ticked")
			Item["action"].Call()
			AssertEqual(ConfigKey.HOTSTRINGS_TYPOGRAPHY_LANGUAGE, Written[Index][1])
			AssertEqual(Codes[Index], Written[Index][2], "a click writes that language")
		}
		AssertExact("Français (Canada)", Canadian, "a variant is offered under its own name")
	}
}
Test("typography settings: the menu ticks the language in force and writes the chosen one (typography-settings)",
	_TTS_LanguageRows)

; While paused the switch is refused, and says so, before anything is written.
_TTS_TogglePaused() {
	_TTS_With(Map(), Body)
	Body(Node) {
		Path := ConfigKey.HOTSTRINGS_TYPOGRAPHY_ACTIVE
		Before := _TypographyLayer_Setting(Path)
		Suspend(true)
		try Receipt := TypographyLayer_ToggleFeature(Path)
		finally Suspend(false)
		AssertTrue(Receipt.handled && !Receipt.ok && Receipt.paused, "refused for the pause")
		AssertEqual(Before, _TypographyLayer_Setting(Path), "and unchanged")
	}
}
Test("typography settings: a paused driver refuses the switch (typography-settings)", _TTS_TogglePaused)
