; unit/layouts/layout_manager/test_layout_manager_behaviour.ahk

; ==============================================================================
; MODULE: Layout Manager and Editor Window Behaviour Tests (Windows)
; DESCRIPTION:
; What layouts/ui/layout_manager/init.ahk, editor_window.ahk and
; layouts/ui/typing_trainer_window.ahk tell their pages: the exact JSON, the
; state built from a damaged record or registry, the selection's intent read
; from a configuration file, which page session a result belongs to, and which
; window each entry opens. No window is created: WebViewHost's opener is
; replaced for the call and restored.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

_LWB_Raise(Message) {
	throw Error(Message)
}

_LWB_Raised(Fn) {
	try Fn.Call()
	catch Any as Err
		return Err
	return 0
}

; The second built-in layout; the product-name ratchet counts its constant's spelling.
_LWB_PlusId() {
	for Id in LayoutManager_BuiltinIds()
		if Id != ERGOPTI_LAYOUT_ID
			return Id
	throw Error("There is no second built-in layout.")
}

; A page's host that records the scripts it evaluates.
_LWB_Host(Ready := true) {
	Host := {Scripts: [], ReadyFired: Ready, Closed: 0, Gui: 0}
	Host.DefineProp("Eval", {Call: (Self, Script) => Self.Scripts.Push(Script)})
	Host.DefineProp("Close", {Call: (Self) => Self.Closed += 1})
	Host.DefineProp("EvalForResult", {Call: (Self, Text, OnResult) => (Self.Scripts.Push("result " . Text), OnResult.Call(true, "true"))})
	return Host
}

; Runs Fn while WebViewHost.TryOpen answers Answer; returns [AppId, Options] per call.
_LWB_WithOpener(Answer, Fn) {
	Opened := []
	Original := WebViewHost.GetOwnPropDesc("TryOpen")
	WebViewHost.DefineProp("TryOpen", {Call: (Self, AppId, Options) => (Opened.Push([AppId, Options]), Answer)})
	try Fn.Call()
	finally WebViewHost.DefineProp("TryOpen", Original)
	return Opened
}

; Runs Fn(Dir, Log, Deps) over a scratch folder and the shipped index, restoring the page's globals.
_LWB_WithPage(Fn) {
	global _LayoutCatalogueLast, _LayMgrWeb_Result, _LayMgrWeb_RuntimeRefresh, _LayMgrWeb_SessionEpoch
	global _LayMgrWeb_ReadyEpoch, _LayMgrWeb_PresentationDeps
	Saved := [_LayoutCatalogueLast, _LayMgrWeb_Result, _LayMgrWeb_RuntimeRefresh, _LayMgrWeb_SessionEpoch,
		_LayMgrWeb_ReadyEpoch, _LayMgrWeb_PresentationDeps]
	Dir := _LMH_TempDir()
	try {
		_LayoutCatalogueLast := Map("index", _LMH_Index(), "source", "network", "error", 0)
		_LayMgrWeb_Result := 0, _LayMgrWeb_RuntimeRefresh := 0
		Log := []
		Fn.Call(Dir, Log, _LMH_Deps(Dir, Log))
	} finally {
		_LayoutCatalogueLast := Saved[1], _LayMgrWeb_Result := Saved[2], _LayMgrWeb_RuntimeRefresh := Saved[3]
		_LayMgrWeb_SessionEpoch := Saved[4], _LayMgrWeb_ReadyEpoch := Saved[5], _LayMgrWeb_PresentationDeps := Saved[6]
		DirDelete(Dir, true)
	}
}





; =============================
; =============================
; ======= 2/ Page state =======
; =============================
; =============================

_LWB_Json() {
	global JSON_NULL
	for Expected, Value in Map("null", JSON_NULL, "true", LayMgrJsonBool_Of(5), "false", LayMgrJsonBool_Of(""),
			"1", true, "-2", -2, '""', "", '"a\"b"', 'a"b', '"1"', "1", "[]", [], "{}", Map(), '[1,"a",[]]', [1, "a", []],
			'{"a":1,"b":{"c":[true]}}', Map("b", Map("c", [LayMgrJsonBool_Of(true)]), "a", 1))
		AssertEqual(Expected, _LayMgrWeb_Json(Value))
}
Test("layout manager behaviour: the page receives strict JSON, booleans apart from numbers", _LWB_Json)

_LWB_StateSources() {
	_LWB_WithPage(_LWB_StateSourcesCase)
}
_LWB_StateSourcesCase(Dir, Log, Deps) {
	global _LayoutCatalogueLast, _LayMgrWeb_Result, _LayMgrWeb_RuntimeRefresh, JSON_NULL
	Registry := Deps["registry"]
	State := LayoutManager_PageState(Dir, Registry)
	AssertEqual("windows", State["platform"])
	AssertEqual("shortcuts/menu.ahk", State["shortcut_menu_path"])
	AssertEqual("network", State["source"])
	for Field in ["error", "busy", "result", "record_error"]
		AssertTrue(State[Field] == JSON_NULL, Field . " is null when there is none")
	AssertEqual(0, State["provided"].Count)
	AssertTrue(State["builtin"].Has("ergopti") && State["builtin"].Count == 2)
	_LayoutCatalogueLast := Map("index", 0, "source", "none", "error", Map("code", "download_failed"))
	_LayMgrWeb_Result := Map("id", "x"), _LayMgrWeb_RuntimeRefresh := Map("id", "y")
	State := LayoutManager_PageState(Dir, Registry)
	AssertEqual("bundled", State["source"], "before any refresh the shipped index is shown as such")
	AssertTrue(State["index"] is Map)
	AssertEqual("download_failed", State["error"]["code"])
	AssertEqual("x", State["result"]["id"])
	AssertEqual("y", State["busy"]["id"])
	; A damaged record or an unreadable registry is said, never an empty list alone.
	FileAppend("{broken", Dir . LayoutRegistry_Settings()["installed_file"], "UTF-8-RAW")
	State := LayoutManager_PageState(Dir, Registry)
	AssertEqual(0, State["installed"].Count)
	AssertContains(State["record_error"], "not valid JSON")
	State := LayoutManager_PageState(Dir, Map("reg_subkeys", (*) => _LWB_Raise("denied"), "reg_read", (*) => ""))
	AssertEqual(0, State["native"].Length)
	AssertEqual("denied", State["record_error"])
}
Test("layout manager behaviour: the page state tells what could not be read", _LWB_StateSources)

_LWB_NativeRows() {
	State := _KBR_Machine()
	_LRB_Own(State, "kbdabc", "a004040c", "Mine", "Me")
	_LRB_Own(State, "kbdxyz", "a005040c")
	Rows := LayoutManager_NativeLayouts(State.Ports)
	AssertEqual(2, Rows.Length)
	AssertEqual("kbdabc|Mine|Me|a004040c", Rows[1]["dll"] . "|" . Rows[1]["name"] . "|" . Rows[1]["author"] . "|" . Rows[1]["klid"])
	AssertEqual("kbdxyz", Rows[2]["name"], "a layout without a title is shown by its DLL")
}
Test("layout manager behaviour: a registered DLL is named by its title, else by its file", _LWB_NativeRows)

_LWB_Capabilities() {
	Asked := []
	All := LayoutManager_Capabilities((Id) => (Asked.Push(Id), Id == "ergol"))
	AssertEqual("listed", All["install_system"]["scope"])
	AssertEqual("ergol", _LCC_Join(All["install_system"]["ids"]), "only the layouts whose source is shipped")
	AssertTrue(Asked.Length > 1)
	AssertEqual("none", All["add_source"]["scope"])
	Covers := LayoutManager_CapabilityCovers
	AssertTrue(Covers(Map("scope", "all"), "any"))
	AssertFalse(Covers(Map("scope", "none"), "any"))
	AssertFalse(Covers(Map(), "any"))
	AssertFalse(Covers("all", "any"), "a capability is a table")
	AssertTrue(Covers(Map("scope", "listed", "ids", ["a", "b"]), "b"))
	AssertFalse(Covers(Map("scope", "listed", "ids", ["a", "b"]), "c"))
	AssertFalse(Covers(Map("scope", "listed", "ids", ["a"]), "A"))
	Raised := _LWB_Raised(() => LayoutManager_SystemSourcePath("..\x"))
	Assert(Raised is ValueError, "a path is never built from what is no layout id")
	AssertEqual("..\x", Raised.Extra)
	AssertEqual("\ergol\sources\ergol.toml", SubStr(LayoutManager_SystemSourcePath("ergol"), -25))
	AssertContains(_LWB_Raised(() => LayoutManager_SystemSource("absent_layout")).Message, "Cannot read the layout source ")
}
Test("layout manager behaviour: a capability covers all, the listed layouts or none", _LWB_Capabilities)

_LWB_ActiveLayout() {
	Active(Layout) => LayoutManager_ActiveId(Map("layout", Layout))
	AssertEqual("bepo", Active(Map("emulated_layout", "bepo", "ergopti_variant", "ergopti")), "a registry layout wins")
	AssertEqual("", Active(Map("emulated_layout", "", "ergopti_variant", "none")))
	AssertEqual("ergopti", Active(Map("emulated_layout", "", "ergopti_variant", "ergopti")))
	AssertEqual(_LWB_PlusId(), Active(Map("emulated_layout", "", "ergopti_variant", _LWB_PlusId())))
}
Test("layout manager behaviour: the active layout is the selected one, not a layer switch", _LWB_ActiveLayout)





; ============================
; ============================
; ======= 3/ Selection =======
; ============================
; ============================

_LWB_Packs() {
	Pack(Id, Dir, Files*) {
		Toml := []
		for File in Files
			Toml.Push({path: File})
		return {id: Id, dir: Dir, toml_files: Toml}
	}
	A := Pack("a", "C:\X\a", "C:\X\a\1.toml", "C:\X\a\2.toml"), B := Pack("b", "C:\X\b")
	Same := LayoutManager_SamePacks
	AssertTrue(Same([], []))
	AssertTrue(Same([A, B], [B, A]), "the scan's order is no change")
	AssertTrue(Same([A], [Pack("a", "c:\x\A", "c:\x\a\1.TOML", "C:\X\a\2.toml")]), "Windows paths ignore case")
	AssertFalse(Same([A, B], [A]))
	AssertFalse(Same([A], [Pack("a", "C:\X\a.2", "C:\X\a\1.toml", "C:\X\a\2.toml")]), "a new generation is a new folder")
	AssertFalse(Same([A], [Pack("a", "C:\X\a", "C:\X\a\1.toml")]))
	AssertFalse(Same([B], [Pack("c", "C:\X\b")]))
	Bound := Pack("b", "C:\X\b")
	Bound.bound_files := [{path: "C:\X\b\k.toml"}]
	AssertFalse(Same([B], [Bound]), "a bound file counts")
	AsToml := Pack("b", "C:\X\b", "C:\X\b\k.toml")
	AssertFalse(Same([AsToml], [Bound]), "and is not a hotstring file")
	for Broken in [["x", []], [[], "x"]]
		Assert(_LWB_Raised(Same.Bind(Broken*)) is TypeError, "two lists are compared")
}
Test("layout manager behaviour: extension packs are the same by id, folder and files", _LWB_Packs)

_LWB_SelectionIntent() {
	Path := "C:\c.toml"
	Snapshot(Overrides := 0) {
		Taken := Map("valid", true, "path", Path, "presence", true, "content", "a", "values", Map("k", 1), "recents", ["bepo"])
		if Overrides is Map
			for Key, Value in Overrides
				Taken[Key] := Value
		return Taken
	}
	Operations(Id, Expected, Current) => _LayMgrWeb_SelectionOperations(Id, Path, Expected, (*) => Current)
	; Any change of the file between the choice and the write refuses the selection.
	for Drift in [Map("valid", false), Map("path", "C:\d.toml"), Map("presence", false), Map("content", "A"),
			Map("values", Map("k", 2))] {
		for Pair in [[Snapshot(Drift), Snapshot()], [Snapshot(), Snapshot(Drift)]]
			AssertEqual("The selected helper source intent changed or could not be admitted.",
				_LWB_Raised(Operations.Bind("ergol", Pair*)).Message)
	}
	for Pair in [[0, Snapshot()], [Snapshot(), 0]]
		AssertEqual("The selected helper source intent changed or could not be admitted.",
			_LWB_Raised(Operations.Bind("ergol", Pair*)).Message)
	Rows := Operations("ergol", Snapshot(), Snapshot())
	AssertEqual("emulated_layout", Rows[1].Key)
	AssertEqual("ergol", Rows[1].Value)
	AssertEqual("ergol|bepo", _LCC_Join(Rows[2].Value))
	Builtin := Operations(_LWB_PlusId(), Snapshot(), Snapshot())
	AssertEqual(3, Builtin.Length)
	AssertEqual("emulated_layout|ergopti_variant|emulated_layout_recents", Builtin[1].Key . "|" . Builtin[2].Key . "|" . Builtin[3].Key)
	AssertTrue(Builtin[1].Delete, "a built-in layout empties the registry selection")
	None := Operations("", Snapshot(), Snapshot())
	AssertEqual(2, None.Length)
	AssertEqual("emulated_layout|ergopti_variant", None[1].Key . "|" . None[2].Key)
}
Test("layout manager behaviour: a selection writes only over the configuration it was chosen on", _LWB_SelectionIntent)

_LWB_SelectionSnapshot() {
	Path := A_Temp . "\ergopti_layout_snapshot_" . A_TickCount . "_" . Random(1000, 9999) . ".toml"
	Read(Text) {
		if FileExist(Path)
			FileDelete(Path)
		FileAppend(Text, Path, "UTF-8-RAW")
		return _LayMgrWeb_BuiltinVariantSnapshot(Path)
	}
	try {
		Absent := _LayMgrWeb_BuiltinVariantSnapshot(Path)
		AssertTrue(Absent["valid"], "no file yet is a valid, default intent")
		AssertFalse(Absent["presence"])
		AssertEqual("", Absent["values"]["layout.emulated_layout"])
		Text := '[layout]`nemulated_layout = "bepo"`nergopti_variant = "ergopti"`nergopti_base = true`nergopti_alt_gr = false`n'
			. 'emulated_layout_recents = ["bepo", "ergol"]`n[category_enabled]`nlayout = false`n'
		Whole := Read(Text)
		AssertTrue(Whole["valid"] && Whole["presence"])
		AssertEqual(Path, Whole["path"])
		AssertEqual(Text, Whole["content"])
		for Field, Value in Map("layout.emulated_layout", "bepo", "layout.ergopti_variant", "ergopti",
				"layout.ergopti_base", 1, "layout.ergopti_alt_gr", 0, "category_enabled.layout", 0)
			AssertEqual(Value, Whole["values"][Field], Field)
		AssertEqual("bepo|ergol", _LCC_Join(Whole["recents"]))
		Outdated := Read('[layout]`nemulated_layout_recents = "bepo"`n')
		AssertTrue(Outdated["valid"], "outdated recents are read as none")
		AssertEqual(0, Outdated["recents"].Length)
		for Variant in ["none", "ergopti", _LWB_PlusId()]
			AssertTrue(Read('[layout]`nergopti_variant = "' . Variant . '"`n')["valid"], Variant)
		for Broken in [_LWB_PlusId() . " = true", 'ergopti_variant = "Ergopti"', 'ergopti_variant = "bepo"', "ergopti_variant = 1",
				'emulated_layout = "Bad Id"', "emulated_layout = 5", 'ergopti_base = "true"', "ergopti_alt_gr = 1"]
			AssertFalse(Read("[layout]`n" . Broken . "`n")["valid"], Broken)
		AssertFalse(Read("[category_enabled]`nlayout = 1`n")["valid"])
		AssertFalse(Read("[layout")["valid"], "an unreadable configuration has no intent")
		AssertFalse(Read("layout = 5`n")["valid"], "a value where the table belongs")
	} finally {
		if FileExist(Path)
			FileDelete(Path)
	}
}
Test("layout manager behaviour: the selection's intent is read typed and refused when it is not", _LWB_SelectionSnapshot)
