; tests/unit/hotstrings/engine/catalogue/settings/test_resolved_levels.ahk

; ==============================================================================
; MODULE: Which Hotstring Setting Wins
; DESCRIPTION:
; A delay, a colour, a tooltip or a priority may be set by the user for a
; section or a whole category, then by the file for the same two. Each one is
; read at the most precise place that gives it, on its own.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ A room of its own =======
; ====================================
; ====================================

; Runs Body(Path, Logged) over a private override file holding Text (0 for no
; file), a base delay of 0.75 s and no category settings. Path reads FILE in the log.
_ORL_With(Text, Body, Fakes*) {
	global Features, _HotstringsOverrides, _HotstringsOverridesPath, HotstringGroupConfig, _HotstringsLegacyDelimiters
	Folder := RTrim(_LCT_TempDir(), "\"), Path := Folder . "\overrides.toml", Logged := []
	Kept := [Features, _HotstringsOverrides, _HotstringsOverridesPath, HotstringGroupConfig, _HotstringsLegacyDelimiters]
	Log(Level) => (Tag, Message, Values*) => Logged.Push(Level . " " . Tag . ": " . StrReplace(Format(Message, Values*), Path, "FILE"))
	Run() {
		_ORL_Read(Path)
		return Body.Call(Path, Logged)
	}
	try {
		Features := Map("hotstrings", Map("expansion_delay", 0.75))
		_HotstringsOverridesPath := Path, HotstringGroupConfig := Map()
		if Text is String
			FileAppend(Text, Path, "UTF-8-RAW")
		return _HUI_With([[LoggerError, Log("ERROR")], [LoggerWarn, Log("WARN")], [LoggerInfo, Log("INFO")], [LoggerDebug, Log("DEBUG")], Fakes*], Run)
	} finally {
		Features := Kept[1], _HotstringsOverrides := Kept[2], _HotstringsOverridesPath := Kept[3], HotstringGroupConfig := Kept[4]
		_HotstringsLegacyDelimiters := Kept[5]
		HotstringsResolveBumpGen()
		DirDelete(Folder, true)
	}
}

; Reads the override file again, as a start does.
_ORL_Read(Path) {
	global _HotstringsOverrides, _HotstringsLegacyDelimiters
	_HotstringsOverrides := _ParseOverrides(Path, &Legacy), _HotstringsLegacyDelimiters := Legacy
	HotstringsOverridesApplyBase()
	HotstringsResolveBumpGen()
}

_ORL_Write(Path, Text) {
	File := FileOpen(Path, "w", "UTF-8-RAW")
	File.Write(Text), File.Close()
}

; Delay, colour, tooltip, priority, then whether the user set anything.
_ORL_Show(Found) => Format("{:g} {} {} {} {}", Found.Delay, Found.Color, Found.ShowTooltip, Found.Priority, Found.HasOverride)





; =========================
; =========================
; ======= 2/ Levels =======
; =========================
; =========================

; The line that gives Field at one level: 1 and 2 are the user's section and
; category, 3 and 4 the file's section and file.
_ORL_Line(Field, Level, Shown := true) {
	switch Field {
		case "delay": return ["delay_offset = 0.25", "delay_offset = 0.5", "delay = 2.0", "delay = 3.0"][Level] . "`n"
		case "color": return "color = " . Chr(34) . "#00000" . Level . Chr(34) . "`n"
		case "priority": return "priority = " . Level . "`n"
	}
	return "show_tooltip = " . (Shown ? "true" : "false") . "`n"
}

; What the levels answer when Field is given from level First down (5 for
; nowhere) and Other at every level. The four levels exist in every case.
_ORL_Case(Path, Category, Field, Other, First, Shown, Ask) {
	global HotstringGroupConfig
	Texts := []
	loop 4 {
		Line := Other == "tooltip" ? _ORL_Line(Other, A_Index, A_Index != 1) : _ORL_Line(Other, A_Index)
		if (A_Index >= First)
			Line .= _ORL_Line(Field, A_Index, A_Index == First ? Shown : !Shown)
		Texts.Push(Line)
	}
	_ORL_Write(Path, "[" . Category . ".names]`n" . Texts[1] . "[" . Category . "]`n" . Texts[2])
	_ORL_Write(Path . ".pack", "[_meta.sections.names]`n" . Texts[3] . "[_meta]`n" . Texts[4])
	_ParseTomlGroupConfig_InvalidatePath(Path . ".pack")
	HotstringGroupConfig["rolls"] := ParseTomlGroupConfig("", Path . ".pack")
	_ORL_Read(Path)
	return _ORL_Show(Ask.Call())
}

_ORL_Expected(Default, Field, Other, First, Shown, From := 1) {
	; The file is asked at levels 2 and 4 only.
	Level := From == 2 && Mod(First, 2) ? First + 1 : First
	Values := { delay: "0.75", color: GLOBAL_DEFAULT_COLOR, tooltip: 1, priority: Default }
	Set(Name, At) => Values.%Name% := Name == "delay" ? ["1", "1.25", "2", "3"][At] : Name == "color" ? "#00000" . At : At
	if (Other == "tooltip")
		Values.tooltip := From == 1 ? 0 : 1
	else
		Set(Other, From)
	if (Field == "tooltip")
		Values.tooltip := First == 5 ? 1 : Level == First ? Shown : !Shown
	else if (First < 5)
		Set(Field, Level)
	return Values.delay . " " . Values.color . " " . Values.tooltip . " " . Values.priority . " 1"
}

_ORL_Levels(Category, Default, Resolve) {
	Body(Path, Logged) {
		for Pair in [["delay", "color"], ["color", "priority"], ["priority", "tooltip"], ["tooltip", "delay"]]
			loop 5 {
				First := A_Index
				for Shown in (Pair[1] == "tooltip" ? [0, 1] : [1]) {
					Told := Category . " " . Pair[1] . " from " . First . " "
					AssertExact(_ORL_Expected(Default, Pair[1], Pair[2], First, Shown),
						_ORL_Case(Path, Category, Pair[1], Pair[2], First, Shown, Resolve.Bind(Path, "NAMES")), Told)
					for Section in ["", "other"]
						AssertExact(_ORL_Expected(Default, Pair[1], Pair[2], First, Shown, 2), _ORL_Show(Resolve.Call(Path, Section)), Told . "for the file")
				}
			}
		AssertEqual(0, Logged.Length)
	}
	_ORL_With("", Body)
}

_ORL_AllLevels() {
	_ORL_Levels("rolls", HSE_PRIORITY_COMMON, (Path, Section) => HotstringsResolve("Rolls", Section))
	_ORL_Levels("ext.demo", HSE_PRIORITY_PACKAGE, (Path, Section) => HotstringsResolveExt("Demo", Path . ".pack", Section))
}
Test("hotstring settings: each one comes from the most precise place that gives it (resolved-levels)", _ORL_AllLevels)

; Whether the menu shows « changed by you » for a section and for its category.
_ORL_Changed() {
	Body(Path, Logged) {
		for Category, Resolve in Map("rolls", (Section) => HotstringsResolve("rolls", Section),
				"ext.demo", (Section) => HotstringsResolveExt("demo", Path . ".pack", Section)) {
			for Field in ["delay", "color", "tooltip", "priority"]
				for Row in [[".names", "10"], ["", "11"]] {
					_ORL_Write(Path, "[" . Category . "]`nother = 1`n[" . Category . ".names]`nother = 1`n")
					_ORL_Read(Path)
					AssertEqual("00", Resolve("names").HasOverride . Resolve("").HasOverride, "an unknown setting changes nothing")
					Line := Field == "tooltip" ? "show_tooltip = false`n" : _ORL_Line(Field, 1)
					_ORL_Write(Path, "[" . Category . Row[1] . "]`n" . Line)
					_ORL_Read(Path)
					AssertEqual(Row[2], Resolve("names").HasOverride . Resolve("").HasOverride, Category . Row[1] . " " . Field)
				}
		}
	}
	_ORL_With("", Body)
}
Test("hotstring settings: what the user changed is marked (resolved-levels)", _ORL_Changed)





; ================================
; ================================
; ======= 3/ Other answers =======
; ================================
; ================================

; A delay the shipped section declares comes after the user's, before the file's.
_ORL_Declared() {
	Row(Path, Delay) => Map("section", "hotstrings.rolls", "id", "names", "path", Path, "default", Map("time_activation_seconds", Delay))
	Rows := [Row("hotstrings.rolls.names", 0.4)]
	Body(Path, Logged) {
		global Features, HotstringGroupConfig
		HotstringGroupConfig["rolls"] := { Delay: 3, Color: "", ShowTooltip: "", Priority: "",
			Sections: Map("names", { Delay: 2, Color: "", ShowTooltip: "", Priority: "" }) }
		Ask(Tree) {
			Features := Tree
			HotstringsResolveBumpGen()
			return HotstringsResolve("rolls", "names").Delay
		}
		Leaf(Value) => Map("hotstrings", Map("rolls", Map("names", Map("time_activation_seconds", Value))))
		for Tree in [Map(), 0, Map("hotstrings", 5), Map("hotstrings", Map()), Map("hotstrings", Map("rolls", Map("names", 5))),
				Map("hotstrings", Map("rolls", Map("names", Map())))]
			AssertEqual(0.4, Ask(Tree), "the shipped delay " . A_Index)
		for Value in [0, 1, 2.5]
			AssertEqual(Value, Ask(Leaf(Value)), "the user's own delay " . Value)
		AssertEqual(0, Logged.Length)
		for Value in [-1, "2", ""] {
			AssertEqual(0.4, Ask(Leaf(Value)))
			AssertExact("WARN HotstringsConfig: hotstrings.rolls.names.time_activation_seconds is not a non-negative number of seconds; the section waits its manifest default.",
				_PRS_Take(Logged))
		}
		Features := Leaf(1.5)
		AssertEqual(3, HotstringsResolve("rolls", "").Delay, "the category declares none")
		HotstringsSetOverride("rolls", "", "delay", 1)
		AssertEqual(1, HotstringsResolve("rolls", "names").Delay, "the user's change comes first")
	}
	_ORL_With("", Body, [ManifestFeatures, () => Rows])
}
Test("hotstring settings: a shipped section waits its own delay (resolved-levels)", _ORL_Declared)

_ORL_Kept() {
	Body(Path, Logged) {
		global HotstringGroupConfig
		First := HotstringsResolve("rolls", "Names")
		AssertTrue(HotstringsResolve("ROLLS", "NÂMES") == First, "worked out once, whatever the case and the accents")
		AssertTrue(HotstringsResolve("rolls", "") != First, "a category is not its section")
		HotstringsResolveBumpGen()
		Again := HotstringsResolve("rolls", "names")
		AssertTrue(Again != First, "worked out again after a change")
		AssertTrue(HotstringsResolve("rolls", "names") == Again)
		Plain := { Delay: "", Color: "", ShowTooltip: "", Priority: "", Sections: Map() }
		HotstringGroupConfig["personal"] := Plain, HotstringGroupConfig["llm_prediction"] := Plain
		AssertExact(HOTSTRINGS_CATEGORY_DEFAULT_COLORS["personal"] . " " . HOTSTRINGS_CATEGORY_DEFAULT_GLYPHS["personal"].Glyph . " "
			. HOTSTRINGS_CATEGORY_DEFAULT_GLYPHS["personal"].NameKey . " " . HSE_PRIORITY_PERSONAL, Look(HotstringsResolve("Personal")))
		AssertExact(HOTSTRINGS_DEFAULT_GLYPH . " " . HOTSTRINGS_DEFAULT_GLYPH_NAME_KEY, SubStr(Look(HotstringsResolve("rolls")), 9, -3))
		AssertExact(HOTSTRINGS_CATEGORY_DEFAULT_COLORS["llm_prediction"], HotstringsResolve("LLM_prediction").Color)
		HotstringGroupConfig["rolls"] := { Delay: "", Color: "", ShowTooltip: "", Priority: "", Glyph: "R", GlyphNameKey: "too bad", Sections: Map() }
		HotstringsResolveBumpGen()
		AssertExact(GLOBAL_DEFAULT_COLOR . " R " . HOTSTRINGS_DEFAULT_GLYPH_NAME_KEY . " " . HSE_PRIORITY_COMMON, Look(HotstringsResolve("rolls")))
		AssertContains(_PRS_Take(Logged), "glyph_name_key = 'too bad'")
		_ORL_Write(Path . ".pack", "[_meta]`nglyph = " . Chr(34) . "E" . Chr(34) . "`nglyph_name_key = " . Chr(34) . "a.b" . Chr(34) . "`n")
		AssertExact(GLOBAL_DEFAULT_COLOR . " E a.b " . HSE_PRIORITY_PACKAGE, Look(HotstringsResolveExt("demo", Path . ".pack")))
	}
	Look(Found) => Found.Color . " " . Found.Glyph . " " . Found.GlyphNameKey . " " . Found.Priority
	_ORL_With("", Body)
}
Test("hotstring settings: a category without any has a colour, a symbol and a rank (resolved-levels)", _ORL_Kept)

; A file of the user's folder answers for itself.
_ORL_OwnFiles() {
	Saved := PersonalFileControls.owners
	Owner := {}
	Owner.DefineProp("Resolve", { Call: (This, Section) => "own " . Section })
	try {
		PersonalFileControls.owners := Map("mine", Owner)
		AssertExact("own Names", HotstringsResolve("mine", "Names"))
		AssertExact("own ", HotstringsResolve("mine"))
	} finally PersonalFileControls.owners := Saved
}
Test("hotstring settings: a file of the user's folder answers for itself (resolved-levels)", _ORL_OwnFiles)
