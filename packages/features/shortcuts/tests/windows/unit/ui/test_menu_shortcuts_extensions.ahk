; tests/unit/shortcuts/ui/test_menu_shortcuts_extensions.ahk

; ==============================================================================
; MODULE: Extension Shortcut Submenus (Windows)
; DESCRIPTION:
; The names and counts of the extension submenus, which folders are listed, what
; the log says of a broken builder, and the cleanup of the menus it owned.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body(Root) with an empty extensions folder of its own.
_SMX_With(Body) {
	global _ExtensionsDir
	Saved := _ExtensionsDir
	Root := A_Temp . "\ergopti-smx-" . DllCall("GetCurrentProcessId") . "-" . A_TickCount . "-" . Random(1, 999999)
	try {
		DirCreate(Root)
		_ExtensionsDir := Root
		Body.Call(Root)
	} finally {
		_ExtensionsDir := Saved
		DirDelete(Root, true)
	}
}

_SMX_Extension(Root, Id, Manifest := "") {
	DirCreate(Root . "\" . Id . "\shortcuts")
	FileAppend("; test extension`n", Root . "\" . Id . "\shortcuts\menu.ahk", "UTF-8")
	if Manifest != ""
		FileAppend(Manifest, Root . "\" . Id . "\manifest.toml", "UTF-8")
}

_SMX_Submenus(Rows) {
	Labels := Map()
	for Row in Rows
		if Row is Map && Row.Has("submenu")
			Labels[Row["label"]] := Row["submenu"]
	return Labels
}

_SMX_Release(Submenus) {
	for _, Sub in Submenus {
		Sub.Delete()
		MenuDispatcher_PruneMenu(Sub)
	}
}

BuildExtMenu_smx_three(Target, Name) {
	RegisterMenuItem(Target, "first of " . Name, (*) => 1)
	RegisterMenuItem(Target, "second", (*) => 2)
	Target.Add()
	RegisterMenuItem(Target, "grayed", (*) => 3)
	Target.Disable("grayed")
	RegisterMenuItem(Target, "third", (*) => 4)
}

_SMX_NamesAndCounts() {
	Check(Root) {
		AssertEqual(0, _SC_ExtensionRows().Length, "an empty folder draws nothing")
		DirCreate(Root . "\aaa-no-menu\shortcuts")
		AssertEqual(0, _SC_ExtensionRows().Length, "a folder without a menu file is not an extension")
		_SMX_Extension(Root, "smx-three", 'id = "x"`nname   =   "Three Things"`nother = "y"`n')
		_SMX_Extension(Root, "smx-unnamed", 'id = "z"`n')
		Rows := _SC_ExtensionRows()
		Submenus := _SMX_Submenus(Rows)
		AssertEqual(2, Submenus.Count)
		AssertTrue(Submenus.Has("Three Things (3)"),
			"the manifest's name, then the entries: neither the separator nor the grayed row")
		AssertEqual("first of Three Things", _CTC_LabelAt(Submenus["Three Things (3)"], 0),
			"the builder receives the display name")
		AssertTrue(Submenus.Has("smx-unnamed"), "without a name the folder's own, and no count when nothing was built")
		_SMX_Release(Submenus)
	}
	_SMX_With(Check)
}
Test("extension shortcuts: each extension is named and counts what it can run", _SMX_NamesAndCounts)

_SMX_NoManifest() {
	Check(Root) {
		_SMX_Extension(Root, "smx-bare")
		Submenus := _SMX_Submenus(_SC_ExtensionRows())
		AssertTrue(Submenus.Has("smx-bare"))
		_SMX_Release(Submenus)
	}
	_SMX_With(Check)
}
Test("extension shortcuts: an extension without a manifest keeps its folder name", _SMX_NoManifest)

_SMX_Logged(Body) {
	Logged := []
	LoggerSetTestSink((Line) => Logged.Push(Line))
	try Body.Call()
	finally LoggerClearTestSink()
	Joined := ""
	for Line in Logged
		Joined .= Line . "`n"
	return Joined
}

BuildExtMenu_smx_throws(Target, Name) {
	RegisterMenuItem(Target, "half", (*) => 1)
	throw Error("smx builder broke")
}
BuildExtMenu_smx_hollow(Target, Name) {
}
BuildExtMenu_smx_one(Target, Name) {
	RegisterMenuItem(Target, "only", (*) => 1)
}

_SMX_Observe(Seen, Id, Target) {
	Seen.Outcome := _SC_ObserveExtensionMenu(Id, "Name", Target)
}

_SMX_Observations() {
	for Sample in [["smx-one", "populated", ""],
		["smx-throws", "failed", "BuildExtMenu for 'smx-throws' threw: smx builder broke."],
		["smx-hollow", "empty", "BuildExtMenu for 'smx-hollow' added no items"],
		["smx-absent-x", "missing", "No BuildExtMenu_smx_absent_x function found"]] {
		Target := Menu()
		Seen := { Outcome: "" }
		Log := _SMX_Logged(_SMX_Observe.Bind(Seen, Sample[1], Target))
		AssertEqual(Sample[2], Seen.Outcome, Sample[1])
		AssertEqual(Sample[2], Target.ObservedOutcome, "the title reads the same observation")
		if Sample[3] == "" {
			AssertFalse(InStr(Log, "BuildExtMenu"), "a populated menu is not reported")
		} else
			AssertContains(Log, Sample[3])
		if Sample[2] == "failed"
			AssertFalse(InStr(Log, "added no items"), "a crash is reported once, as a crash")
		Target.Delete()
		MenuDispatcher_PruneMenu(Target)
	}
}
Test("extension shortcuts: a failed, empty or missing builder is observed and logged", _SMX_Observations)

_SMX_CountRules() {
	Target := Menu()
	AssertEqual(0, _ExtMenuItemCount(Target))
	AssertEqual(0, _SC_ExtensionEntryCount(Target))
	Target.Add("a", (*) => 1)
	Target.Add()
	Target.Add("b", (*) => 1)
	Target.Disable("b")
	Child := Menu()
	Child.Add("c", (*) => 1)
	Target.Add("sub", Child)
	AssertEqual(4, _ExtMenuItemCount(Target))
	AssertEqual(2, _SC_ExtensionEntryCount(Target), "a submenu row is an entry")
	AssertEqual(0, _ExtMenuItemCount("not a menu"), "an inaccessible menu counts as empty")
	AssertEqual(0, _ExtMenuItemCount({Handle: 0}))
	Target.Delete(), Child.Delete()
}
Test("extension shortcuts: the count leaves out separators and grayed rows", _SMX_CountRules)

_SMX_Disposal() {
	First := Menu(), Second := Menu()
	Callback := (*) => 1
	RegisterMenuItem(First, "one", Callback)
	RegisterMenuItem(Second, "two", Callback)
	Refusing := Menu()
	Refusing.Add("kept", Callback)
	Refusing.DefineProp("Delete", { Call: _SMX_Refuse })
	Log := _SMX_Logged(() => _SC_ExtensionDisposeOwnedMenus([Refusing, First, Second]))
	AssertContains(Log, "Owned extension menu cleanup failed: smx refuses.")
	AssertEqual(0, _ExtMenuItemCount(First), "a refusal does not stop the next cleanup")
	AssertEqual(0, _ExtMenuItemCount(Second))
	Refusing.DeleteProp("Delete")
	Refusing.Delete()
}
_SMX_Refuse(*) {
	throw Error("smx refuses")
}
Test("extension shortcuts: every owned menu is cleared, a refusal logged", _SMX_Disposal)
