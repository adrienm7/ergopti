; tap_hold/engine/home_row_settings.ahk

; ==============================================================================
; MODULE: Home Row Modifiers — The Settings
; DESCRIPTION:
; Reads the [home_row] tables of tap_hold.toml over the shared board and defaults
; (_shared/tap_hold/data/home_row.toml): the port of _shared/tap_hold/engine/
; home_row_settings.lua, whose header holds the rules. Both replay
; _shared/tests/corpus/home_row/settings.json.
;
; FEATURES & RATIONALE:
; 1. A value that cannot be read is reported and its default applies, so a mistake
;    in one field never switches the others off.
; 2. The user's file is read as a document (HomeRowSections), never as flat rows:
;    [home_row.keys], keys.KeyF under [home_row] and an inline table are one table.
; ==============================================================================

#Requires AutoHotkey v2.0





; =============================
; =============================
; ======= 1/ The values =======
; =============================
; =============================

_HomeRowSetOf(List) {
	Set := Map()
	for Name in List
		Set[Name] := true
	return Set
}

; Lays the user's switches and times over the defaults.
; @param Stored {Map} The [home_row] section.
; @param Board {Map} The parsed sections of the shared home_row.toml.
; @param Report {Func} Report(Path, Detail) for a value left out.
_HomeRowReadValues(Stored, Board, Report) {
	Values := Board["defaults"].Clone(), Bounds := Board["bounds"]
	for Name, Value in Stored {
		if (Name == "enabled" || Name == "layer_one_shots" || Name == "opposite_hand") {
			; The parser reads true and false as 1 and 0, and a text as a String.
			if IsInteger(Value) && !(Value is String) && (Value == 0 || Value == 1)
				Values[Name] := Value
			else
				Report.Call("home_row." . Name, "it must be true or false")
		} else if Bounds.Has(Name) {
			if IsInteger(Value) && !(Value is String) && Value >= Bounds[Name][1] && Value <= Bounds[Name][2]
				Values[Name] := Value
			else
				Report.Call("home_row." . Name,
					Format("it must be a whole number of ms from {1} to {2}", Bounds[Name]*))
		} else if (Name == "one_shot_hand") {
			if (Value == "left" || Value == "right" || Value == "both")
				Values[Name] := Value
			else
				Report.Call("home_row.one_shot_hand", "it must be left, right or both")
		} else if (Name == "keys" || Name == "hands") {
			; A table is a section of its own here, so this one is not a table.
			Report.Call("home_row." . Name, "it must be a table of keys")
		} else if (Name != "preset") {
			Report.Call("home_row." . Name, "no home row setting has this name")
		}
	}
	return Values
}

; The hand of each key: the shared board's, then the user's own changes.
_HomeRowReadHands(Stored, Board, Report) {
	Hands := Map()
	for Hand in ["left", "right"]
		for Code in Board["hands"][Hand]
			Hands[Code] := Hand
	for Code, Hand in Stored {
		if !Hands.Has(Code) || !(Hand == "left" || Hand == "right")
			Report.Call("home_row.hands." . Code, "a key of the typing block is under left or right")
		else
			Hands[Code] := Hand
	}
	return Hands
}





; ===========================
; ===========================
; ======= 2/ The keys =======
; ===========================
; ===========================

; What each home row key holds under a preset.
HomeRowPresetKeys(Board, Preset) {
	Keys := Map(), Order := Board["presets"][Preset]
	for Hand in ["left", "right"]
		for Index, Code in Board["fingers"][Hand]
			Keys[Code] := Order[Index]
	return Keys
}

; The modifier of each home row key: the user's own table, else a preset's.
; Settings gets "keys", and "preset", "" when the keys are the user's own.
_HomeRowReadKeys(Settings, Stored, Sections, Board, System, Report) {
	Preset := Stored.Get("preset", "")
	if (Preset != "" && !Board["presets"].Has(Preset)) {
		Report.Call("home_row.preset", "no order has this name")
		Preset := ""
	}
	if (Preset == "")
		Preset := Board["default_preset"][System]
	Allowed := HomeRowPresetKeys(Board, Preset)
	if !Sections.Has("home_row.keys") {
		Settings["keys"] := Allowed, Settings["preset"] := Preset
		return
	}
	Keys := Map(), Known := _HomeRowSetOf(Board["modifiers"]["order"])
	for Code, Modifier in Sections["home_row.keys"] {
		if !Allowed.Has(Code)
			Report.Call("home_row.keys." . Code, "it is not a key of the home row")
		else if (Modifier == "")
			continue
		else if !Known.Has(Modifier)
			Report.Call("home_row.keys." . Code, "it must hold ctrl, shift, alt or super")
		else
			Keys[Code] := Modifier
	}
	Settings["keys"] := Keys, Settings["preset"] := ""
}

; The home row tables of a decoded tap_hold.toml, however the file spells them.
; @param Document {Map} TOML_ParseDocument's.
; @returns {Map} "home_row", its values, and "home_row.keys" and "home_row.hands"
;          for the ones that are tables; empty when the file has no home row.
HomeRowSections(Document) {
	Sections := Map()
	if !Document.Has("home_row")
		return Sections
	Root := _ConfigTomlNativeValue(Document["home_row"])
	Sections["home_row"] := Root
	if (Root is Map)
		for Name in ["keys", "hands"]
			if (Root.Get(Name, "") is Map)
				Sections["home_row." . Name] := Root.Delete(Name)
	return Sections
}

; Reads the home row settings of a tap_hold.toml.
; @param Sections {Map} HomeRowSections' result.
; @param Board {Map} ParseTomlFile's sections of the shared home_row.toml.
; @param System {String} "windows", "linux" or "macos", for the order it starts with.
; @param Report {Func} Report(Path, Detail) for a value left out.
; @returns {Map} The fields of [defaults], plus "keys", "hands" and "preset".
HomeRowReadSettings(Sections, Board, System, Report) {
	Stored := Sections.Get("home_row", Map())
	if !(Stored is Map) {
		Report.Call("home_row", "it must be a table")
		Stored := Map()
	}
	Settings := _HomeRowReadValues(Stored, Board, Report)
	Settings["hands"] := _HomeRowReadHands(Sections.Get("home_row.hands", Map()), Board, Report)
	_HomeRowReadKeys(Settings, Stored, Sections, Board, System, Report)
	return Settings
}





; ==============================
; ==============================
; ======= 3/ The machine =======
; ==============================
; ==============================

; What HomeRowMachine takes, its keys named by the host.
; @param NativeFn {Func} NativeFn(Code) -> the host's name of a physical code, ""
;        for a key this system's keyboards do not have.
; @param LoneTapMs {Integer} How long a modifier pressed alone still taps.
; @returns {Map|String} "" when nothing is on: no hotkey is then armed.
HomeRowMachineSettings(Settings, Board, NativeFn, LoneTapMs) {
	if (!Settings["enabled"] && !Settings["layer_one_shots"]) || Settings["keys"].Count == 0
		return ""
	Named(Source) {
		Out := Map()
		for Code, Value in Source {
			Key := NativeFn.Call(Code)
			if (Key != "")
				Out[Key] := Value
		}
		return Out
	}
	Flow := _HomeRowSetOf(Board["flow"]["also"]), Except := _HomeRowSetOf(Board["flow"]["except"])
	for Code in Settings["hands"]
		if !Except.Has(Code)
			Flow[Code] := true
	OneShot := Map()
	if Settings["layer_one_shots"]
		for Code in Settings["keys"]
			if (Settings["one_shot_hand"] == "both" || Settings["hands"].Get(Code, "") == Settings["one_shot_hand"])
				OneShot[Code] := true
	return Map("keys", Named(Settings["keys"]), "hands", Named(Settings["hands"]), "flow", Named(Flow),
		"modifiers", Named(_HomeRowSetOf(Board["modifier_keys"]["codes"])), "one_shot", Named(OneShot),
		"escape", NativeFn.Call("Escape"), "tap_hold", Settings["enabled"], "opposite_hand", Settings["opposite_hand"],
		"hold_ms", Settings["hold_ms"], "prior_idle_ms", Settings["prior_idle_ms"],
		"quick_tap_ms", Settings["quick_tap_ms"], "lone_tap_ms", LoneTapMs)
}
