; tests/unit/settings/engine/scope/test_global_scope_owners.ahk

; ==============================================================================
; MODULE: Global Scope Owner Tests
; DESCRIPTION:
; Which files and rows « restore everything » and « clear everything » hand to
; the one transaction, and the refusals that leave every file of the user as it
; was: an unknown preset, two owners of one file or of one setting.
;
; FEATURES & RATIONALE:
; 1. The transaction and the file owners are seams: nothing is written, the
;    arguments they receive are the answer under test.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Harness =======
; ==========================
; ==========================

; Replaces the file owners and the transaction; Calls keeps their arguments.
_GSO_World(Body) {
	Seams := _TXM_Seams(), Calls := Map()
	Record(Name, Answer, Args*) {
		Calls[Name] := Args
		return Answer
	}
	Hotstrings := { paths: [], Inventory: (*) => [] }
	Tap := { paths: [] }, Files := { paths: [] }
	Calls["owned"] := [Hotstrings, Tap, Files]
	Seams.Stub(HotstringsScopeFiles, Record.Bind("hotstrings", Hotstrings))
	Seams.Stub(TapHoldScopeOwner, Record.Bind("tap", Tap))
	Seams.Stub(GlobalScopeFiles, Record.Bind("files", Files))
	Seams.Stub(TouchpadRegistryClearFromScope, Record.Bind("touchpad", "factory_defaults"))
	Seams.Stub(ConfigScopeCommitOperations, (Args*) => (Calls["critical"] := A_IsCritical,
		Record("commit", Map("status", "pending"), Args*)))
	try Body.Call(Seams, Calls)
	finally {
		Critical("Off")
		Seams.Restore()
	}
}





; ===========================
; ===========================
; ======= 2/ Handover =======
; ===========================
; ===========================

_GSO_NamedFiles(Seams, Calls) {
	Options := Map("path", "C:\one\config.toml", "tap_hold_path", "C:\one\tap_hold.toml",
		"tap_hold_defaults", "C:\one\defaults.toml", "layers_config_dir", "C:\one\")
	Receipt := ConfigGlobalScopeApply("recommended", Options)
	AssertEqual("pending", Receipt["status"])
	AssertFalse(Receipt.Has("touchpad"))
	AssertFalse(Calls.Has("touchpad"), "a restore leaves the touchpad alone")
	AssertTrue(Calls["hotstrings"][1] == Options)
	AssertEqual("recommended", Calls["hotstrings"][2])
	for Index, Expected in ["C:\one\tap_hold.toml", "C:\one\defaults.toml", "recommended", "C:\one\"]
		AssertEqual(Expected, Calls["tap"][Index])
	AssertEqual("C:\one\config.toml", Calls["files"][1])
	AssertEqual(2, Calls["files"][2].Length)
	AssertTrue(Calls["files"][2][1] == Calls["owned"][1] && Calls["files"][2][2] == Calls["owned"][2],
		"the hotstring and tap-hold files are changed together")
	Commit := Calls["commit"]
	AssertEqual("global", Commit[1])
	AssertEqual("recommended", Commit[2])
	AssertTrue(Commit[4] == Options && Commit[5] == Calls["owned"][3])
}
Test("global scope owners: a restore changes the files the caller names", _GSO_World.Bind(_GSO_NamedFiles))

_GSO_DriverFiles(Seams, Calls) {
	global _SharedDir, ConfigurationFile
	Seams.Stub(_TH_TapHoldConfigPath, (*) => "C:\driver\tap_hold.toml")
	Saved := ConfigurationFile
	try {
		ConfigurationFile := "C:\driver\config.toml"
		Receipt := ConfigGlobalScopeApply("clear")
	} finally ConfigurationFile := Saved
	AssertEqual("factory_defaults", Receipt["touchpad"])
	for Index, Expected in ["C:\driver\tap_hold.toml", _SharedDir . "\tap_hold\data\defaults.toml", "clear", ""]
		AssertEqual(Expected, Calls["tap"][Index])
	AssertEqual("C:\driver\config.toml", Calls["files"][1])
	AssertEqual(0, Calls["commit"][4].Count, "no option is a complete set")
	AssertTrue(Calls["touchpad"][1] == Calls["commit"][4], "the touchpad ports are the caller's")
}
Test("global scope owners: a clear changes the driver's own files by default",
	_GSO_World.Bind(_GSO_DriverFiles))

; The change is long: it never runs with the keyboard threads held back.
_GSO_Interruptible(Seams, Calls) {
	Options := Map("path", "C:\one\config.toml")
	Critical(50)
	try {
		Receipt := ConfigGlobalScopeApply("recommended", Options)
		After := A_IsCritical
		ConfigGlobalScopeApply("clear")
	} finally Critical("Off")
	AssertEqual("pending", Receipt["status"], "the receipt comes back")
	AssertEqual(0, Calls["critical"], "keys are served during the change")
	AssertEqual(50, After, "the caller's state is restored")
	AssertEqual(0, Calls["commit"][4].Count, "no option stays no option")
}
Test("global scope owners: a change asked from a critical thread stays interruptible",
	_GSO_World.Bind(_GSO_Interruptible))

_GSO_NoTouchpad(Seams, Calls) {
	Seams.Stub(TouchpadRegistryClearFromScope, (*) => "")
	AssertFalse(ConfigGlobalScopeApply("clear", Map()).Has("touchpad"),
		"a machine without a touchpad has nothing to report")
}
Test("global scope owners: a clear without a touchpad reports none", _GSO_World.Bind(_GSO_NoTouchpad))





; =======================
; =======================
; ======= 3/ Rows =======
; =======================
; =======================

_GSO_Row(Section, Key) => { Section: Section, Key: Key, Delete: true }

; Every domain adds its own rows after the declared ones, each once.
_GSO_Rows(Seams, Calls) {
	Asked := [], Inventoried := []
	Seams.Stub(ManifestScopeInventory, (Args*) => (Inventoried.Push(Args), ["a.b"]))
	Plan := { presets: [{ scope: "tap_holds", preset: "tap_hold", mode: "clear" }],
		operations: [_GSO_Row("a", "b")] }
	Seams.Stub(ManifestScopePlan, (Args*) => (Asked.Push(Args), Plan))
	Seams.Stub(GestureScopeResetOperations, (Id, Mode) => [_GSO_Row(Id, Mode)])
	Seams.Stub(_LLM_Menu_ScopeResetOperations, (Id, Mode) => [_GSO_Row(Id, Mode)])
	Seams.Stub(ConfigIOShortcutScopeOperations, (Id, Mode) => [_GSO_Row(Id, Mode), _GSO_Row("a", "c")])
	ConfigGlobalScopeApply("clear", Map())
	Text := ""
	for Row in Calls["commit"][3].Call()
		Text .= Row.Section . "." . Row.Key . " "
	AssertEqual("a.b gestures.clear llm.clear shortcuts.clear a.c ", Text)
	AssertEqual("global", Asked[2][1])
	AssertEqual("clear", Asked[2][2])
	AssertEqual("a.b", Asked[2][3][1], "the plan covers what the driver really holds")
	AssertEqual("global", Inventoried[1][1])
	Providers := Inventoried[1][2]
	AssertEqual(3, Providers.Count)
	AssertTrue(Providers["personal_shortcuts"] == PersonalShortcutScopePaths)
	AssertTrue(Providers["parameters"] == ConfigScopeActionParameterPaths)
	AssertEqual(0, Providers["hotstrings"].Call().Length)
	for Owners in [Asked[1][4], Asked[2][4], Inventoried[1][3]] {
		AssertEqual(1, Owners.Count)
		AssertTrue(Owners["action_parameter_domain"] == ConfigScopeActionParameterDomain)
	}
}
Test("global scope owners: each domain adds its own rows", _GSO_World.Bind(_GSO_Rows))

_GSO_TwoOwnersOfOneSetting(Seams, Calls) {
	Seams.Stub(ManifestScopeInventory, (*) => [])
	Seams.Stub(ManifestScopePlan, (*) => { operations: [],
		presets: [{ scope: "tap_holds", preset: "tap_hold", mode: "clear" }] })
	Seams.Stub(_LLM_Menu_ScopeResetOperations, (*) => [])
	Seams.Stub(ConfigIOShortcutScopeOperations, (*) => [])
	Seams.Stub(GestureScopeResetOperations, (*) => [_GSO_Row("gestures", "tap_4"), _GSO_Row("gestures", "tap_4")])
	ConfigGlobalScopeApply("clear", Map())
	AssertContains(_SCR_Message(Calls["commit"][3]), "The global scope has overlapping configuration owners.")
	; The same name in two sections is two settings, whatever the letters join to.
	Seams.Stub(GestureScopeResetOperations, (*) => [_GSO_Row("ab", "c"), _GSO_Row("a", "bc")])
	AssertEqual(2, Calls["commit"][3].Call().Length)
}
Test("global scope owners: one setting has one owner", _GSO_World.Bind(_GSO_TwoOwnersOfOneSetting))





; ===========================
; ===========================
; ======= 4/ Refusals =======
; ===========================
; ===========================

_GSO_Preset(Scope, Preset, Mode) => { scope: Scope, preset: Preset, mode: Mode }

_GSO_UnknownPresets(Seams, Calls) {
	Good := _GSO_Preset("tap_holds", "tap_hold", "clear")
	for Presets in [[], [Good, Good], [_GSO_Preset("layout", "tap_hold", "clear")],
			[_GSO_Preset("tap_holds", "other", "clear")], [_GSO_Preset("tap_holds", "tap_hold", "recommended")]] {
		Plan := { presets: Presets, operations: [] }
		Seams.Stub(ManifestScopePlan, (*) => Plan)
		AssertContains(_SCR_Message(ConfigGlobalScopeApply.Bind("clear", Map())),
			"Error: The global scope declares an unsupported separate-file owner.", "presets " . A_Index)
	}
	AssertContains(_SCR_Message(ConfigGlobalScopeApply.Bind("clear", "options")),
		"TypeError: Global scope options must be an owner map.")
	AssertFalse(Calls.Has("commit"), "nothing is changed")
	AssertFalse(Calls.Has("touchpad"), "nor is the touchpad")
}
Test("global scope owners: an unknown separate file refuses the change",
	_GSO_World.Bind(_GSO_UnknownPresets))

_GSO_Files(Paths*) => { paths: Paths, Build: (*) => [] }

_GSO_FilePaths() {
	for Path in ["", "relative.toml", 0]
		AssertContains(_SCR_Message(ObjBindMethod(GlobalScopeFiles, "Call", Path, [])),
			"ValueError: The global configuration path is invalid.")
	for Owners in [[_GSO_Files("relative.toml")], [_GSO_Files("c:/CONFIG.toml")],
			[_GSO_Files("C:\a.toml", "C:\A.toml")], [_GSO_Files("C:\a.toml"), _GSO_Files("c:/a.TOML")]]
		AssertContains(_SCR_Message(ObjBindMethod(GlobalScopeFiles, "Call", "C:\config.toml", Owners)),
			"ValueError: Global file owners overlap or have an invalid path.", "owners " . A_Index)
	Files := GlobalScopeFiles("C:\config.toml", [_GSO_Files("C:\B.toml"), _GSO_Files("C:\a.toml")])
	AssertEqual(2, Files.paths.Length)
	AssertEqual("C:\B.toml", Files.paths[1], "a path keeps its spelling")
	AssertEqual("C:\a.toml", Files.paths[2])
}
Test("global scope owners: one file has one owner", _GSO_FilePaths)

_GSO_Build(Candidates) {
	First := { paths: ["C:\A.toml", "C:\b.toml"], Build: (*) => Candidates }
	Second := { paths: ["C:\c.toml"], Build: (*) => [{ path: "C:\c.toml" }] }
	return GlobalScopeFiles("C:\config.toml", [First, Second]).Build()
}
_GSO_Candidates() {
	Built := _GSO_Build([{ path: "c:/a.toml" }, { path: "C:\B.toml" }])
	AssertEqual(3, Built.Length)
	AssertEqual("c:/a.toml", Built[1].path)
	AssertEqual("C:\B.toml", Built[2].path)
	AssertEqual("C:\c.toml", Built[3].path)
	for Candidates in [[{ path: "" }], [{ path: "C:\other.toml" }], [{ path: "C:\config.toml" }],
			[{ path: "C:\a.toml" }, { path: "C:\A.toml" }]]
		AssertContains(_SCR_Message(_GSO_Build.Bind(Candidates)),
			"Error: A detached global candidate has no unique admitted owner.", "candidates " . A_Index)
	AssertContains(_SCR_Message(_GSO_Build.Bind([{ path: "C:\a.toml" }])),
		"Error: A global file owner did not return its complete detached inventory.")
}
Test("global scope owners: every owned file comes back once", _GSO_Candidates)
