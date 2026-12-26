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
		} else if (Name != "preset" && Name != "keys" && Name != "hands") {
			Report.Call("home_row." . Name, "no home row setting has this name")
		}
	}
	return Values
}

; The table Name of the home row, "keys" or "hands": its section, or the inline table
; that means the same in TOML. "" when the file has none.
_HomeRowTableOf(Sections, Name, Report) {
	if Sections.Has("home_row." . Name)
		return Sections["home_row." . Name]
	Stored := Sections.Get("home_row", Map())
	if !Stored.Has(Name)
		return ""
	if (Stored[Name] is Map)
		return Stored[Name]
	Report.Call("home_row." . Name, "it must be a table of keys")
	return ""
}

; The hand of each key: the shared board's, then the user's own changes.
; Stored is the user's table, "" for none.
_HomeRowReadHands(Stored, Board, Report) {
	Hands := Map()
	for Hand in ["left", "right"]
		for Code in Board["hands"][Hand]
			Hands[Code] := Hand
	if (Stored == "")
		return Hands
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
_HomeRowReadKeys(Settings, Sections, Board, System, Report) {
	Preset := Sections.Get("home_row", Map()).Get("preset", "")
	if (Preset != "" && !Board["presets"].Has(Preset)) {
		Report.Call("home_row.preset", "no order has this name")
		Preset := ""
	}
	if (Preset == "")
		Preset := Board["default_preset"][System]
	Allowed := HomeRowPresetKeys(Board, Preset)
	Stored := _HomeRowTableOf(Sections, "keys", Report)
	if (Stored == "") {
		Settings["keys"] := Allowed, Settings["preset"] := Preset
		return
	}
	Keys := Map(), Known := _HomeRowSetOf(Board["modifiers"]["order"])
	for Code, Modifier in Stored {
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

; Reads the home row settings of a parsed tap_hold.toml.
; @param Sections {Map} ParseTomlFile's sections of the user's file.
; @param Board {Map} ParseTomlFile's sections of the shared home_row.toml.
; @param System {String} "windows", "linux" or "macos", for the order it starts with.
; @param Report {Func} Report(Path, Detail) for a value left out.
; @returns {Map} The fields of [defaults], plus "keys", "hands" and "preset".
HomeRowReadSettings(Sections, Board, System, Report) {
	Settings := _HomeRowReadValues(Sections.Get("home_row", Map()), Board, Report)
	Settings["hands"] := _HomeRowReadHands(_HomeRowTableOf(Sections, "hands", Report), Board, Report)
	_HomeRowReadKeys(Settings, Sections, Board, System, Report)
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
