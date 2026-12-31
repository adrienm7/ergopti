; tests/unit/shortcuts/engine/system_native/test_sysa3_folder.ahk

; ==============================================================================
; MODULE: System Actions, terminal and new file here (Windows)
; DESCRIPTION:
; Where a terminal opens and a text file is created, what is reported when
; neither can happen, and that a reload stops both. No program is started and no
; file is written.
; ==============================================================================

#Requires AutoHotkey v2.0

; An Explorer folder window over Folder whose document records the selection.
_SysA3_FolderWindow(State) {
	Self := { Path: State.Folder }
	ParseName(Name) {
		if State.OnParse
			State.OnParse.Call()
		return { Path: State.Found != "" ? State.Found : State.Folder . "\" . Name }
	}
	Folder := { Self: Self, ParseName: (this, Name) => ParseName(Name) }
	Select(Item, Flags) {
		if State.SelectFails
			throw Error("view closed")
		State.Selected.Push({ Path: Item.Path, Flags: Flags })
	}
	Document := { Folder: Folder, SelectItem: (this, Item, Flags) => Select(Item, Flags) }
	Window := { HWND: 0x100, Document: Document }
	return { Windows: (this) => [Window] }
}

_SysA3_FolderRig(State) {
	Rig := _SysA3Rig()
	Rig.Fake.Active := { Hwnd: 0x100, Pid: 812, Class: "CabinetWClass" }
	Rig.Fake.Shell := _SysA3_FolderWindow(State)
	return Rig
}

_SysA3_State() => { Folder: "C:\sysa3", Found: "", OnParse: 0, SelectFails: false, Selected: [] }

_SysA3_Terminal() {
	Rig := _SysA3_FolderRig(_SysA3_State())
	Rig.Run(() => GestureSysOpenTerminalHere())
	AssertEqual(1, Rig.Calls("Launch").Length)
	AssertEqual("C:\sysa3", Rig.Calls("Launch")[1][3])
	AssertEqual(1, Rig.Logged("INFO", "Terminal opened in 'C:\sysa3'."))

	Rig.Overrides["Launch"] := _SysA3_Throw.Bind("not found")
	Rig.Run(() => GestureSysOpenTerminalHere())
	AssertEqual(1, Rig.Logged("ERROR", "The terminal could not be opened in 'C:\sysa3': not found"))

	for Trip, Moment in Map("ActiveExplorerTab", "after its folder query",
		"WindowsTerminalPath", "before launching the terminal") {
		Rig := _SysA3_FolderRig(_SysA3_State())
		Rig.Hooks[Trip] := _SysA3_Retire
		Rig.Run(() => GestureSysOpenTerminalHere())
		AssertEqual(false, Rig.Answer, Trip)
		AssertEqual(0, Rig.Calls("Launch").Length, Trip)
		AssertEqual(1, Rig.Logged("INFO", Moment), Trip)
	}
}
Test("system actions: a terminal opens in the folder shown, or says why not (sysa3-folder)", _SysA3_Terminal)

_SysA3_DesktopFolder() {
	for Class in ["Progman", "WorkerW"] {
		Rig := _SysA3Rig()
		Rig.Fake.Active := { Hwnd: 1, Pid: 2, Class: Class }
		Rig.Run(() => GestureSysOpenTerminalHere())
		AssertEqual(A_Desktop, Rig.Calls("Launch")[1][3], Class)
	}
}
Test("system actions: the desktop counts as the Desktop folder (sysa3-folder)", _SysA3_DesktopFolder)

_SysA3_NoFolder() {
	Prepare() {
		Rig := _SysA3Rig()
		Rig.Fake.Active := { Hwnd: 1, Pid: 2, Class: "Notepad" }
		return Rig
	}
	for Row in [{ Action: () => GestureSysOpenTerminalHere(), Dropped: "open_terminal_here was cancel" },
		{ Action: () => GestureSysNewTextFileHere(), Dropped: "new_text_file_here was cancel" }] {
		Action := Row.Action
		_SysA3_Notices(Prepare, Action, "system_actions.no_folder", "no Explorer folder is active.", Row.Dropped)
		Rig := Prepare.Call().Run(Action)
		AssertEqual(0, Rig.Calls("Launch").Length)
		AssertEqual(0, Rig.Calls("CreateNewFile").Length)
	}
}
Test("system actions: without a folder the user is told, unless a reload came first (sysa3-folder)", _SysA3_NoFolder)

_SysA3_CreateFailures() {
	Rig := _SysA3Rig()
	Rig.Overrides["CreateNewFile"] := (Path) => "denied"
	Rig.Run(() => GestureSysCreateTextFile("C:\sysa3\", "note", SystemControl()))
	AssertEqual("", Rig.Answer)
	AssertEqual(1, Rig.Logged("ERROR", "The new text file 'C:\sysa3\note.txt' could not be created."))

	Rig := _SysA3Rig()
	Tried := []
	Rig.Overrides["CreateNewFile"] := (Path) => (Tried.Push(Path), "exists")
	Rig.Run(() => GestureSysCreateTextFile("C:\sysa3", "note", SystemControl()))
	AssertEqual("", Rig.Answer)
	AssertEqual(100, Tried.Length, "a hundred names are tried")
	AssertEqual("C:\sysa3\note (100).txt", Tried[100])
	AssertEqual(1, Rig.Logged("ERROR", "All 100 new text files are taken in 'C:\sysa3'"))

	Rig := _SysA3Rig()
	Rig.Run(() => GestureSysCreateTextFile("C:\sysa3", "note", SystemControl(), { Sysa3: "older" }))
	AssertEqual("", Rig.Answer, "a creation asked before a reload makes no file")
	AssertEqual(0, Rig.Calls("CreateNewFile").Length)
	AssertEqual(1, Rig.Logged("INFO", "before creating its file"))
	Rig.Run(() => GestureSysCreateTextFile("C:\sysa3", "note", SystemControl()))
	AssertEqual("C:\sysa3\note.txt", Rig.Answer)
}
Test("system actions: a text file that cannot be created is reported (sysa3-folder)", _SysA3_CreateFailures)

; Runs the new-file action over an Explorer window bent by the caller.
_SysA3_NewFile(State, Bend := 0) {
	Rig := _SysA3_FolderRig(State)
	if Bend
		Bend.Call(Rig)
	return Rig.Run(() => GestureSysNewTextFileHere())
}

_SysA3_NewFileSelected() {
	State := _SysA3_State()
	Rig := _SysA3_NewFile(State)
	AssertEqual(1, State.Selected.Length)
	AssertEqual(31, State.Selected[1].Flags, "selected alone, visible, focused, name ready to type")
	AssertEqual(1, Rig.Logged("INFO", "Created the text file '" . State.Selected[1].Path . "'."))

	State := _SysA3_State()
	State.SelectFails := true
	Rig := _SysA3_NewFile(State)
	AssertEqual(1, Rig.Logged("WARNING", "Explorer could not select it: view closed"))

	State := _SysA3_State()
	Rig := _SysA3_NewFile(State, (Rig) => Rig.Overrides["CreateNewFile"] := (Path) => "denied")
	AssertEqual(0, State.Selected.Length)
	AssertEqual(0, Rig.Logged("INFO", "Created the text file"), "a failed creation is not announced")

	Rig := _SysA3Rig()
	Rig.Fake.Active := { Hwnd: 1, Pid: 2, Class: "Progman" }
	Rig.Run(() => GestureSysNewTextFileHere())
	AssertEqual(1, Rig.Calls("CreateNewFile").Length)
	AssertEqual(0, Rig.Logged("WARNING", "select"), "the desktop has no window to select in")
}
Test("system actions: the created file is selected for renaming (sysa3-folder)", _SysA3_NewFileSelected)

_SysA3_NewFileWrongPlace() {
	State := _SysA3_State()
	Rig := _SysA3_NewFile(State, (Rig) =>
		Rig.Hooks["CreateNewFile"] := () => Rig.Fake.Shell.Windows()[1].Document.Folder.Self.Path := "C:\other")
	AssertEqual(0, State.Selected.Length, "nothing is selected in another folder")
	AssertEqual(1, Rig.Logged("INFO", "Explorer navigated before rename preparation"))

	State := _SysA3_State()
	State.Found := "C:\sysa3\other.txt"
	Rig := _SysA3_NewFile(State)
	AssertEqual(0, State.Selected.Length, "another file is never selected in its place")
	AssertEqual(1, Rig.Logged("WARNING", "could not be identified exactly"))

	for Trip in ["ActiveExplorerTab", "CreateNewFile"] {
		State := _SysA3_State()
		Rig := _SysA3_NewFile(State, ((Name, Rig) => Rig.Hooks[Name] := _SysA3_Retire).Bind(Trip))
		AssertEqual(false, Rig.Answer, Trip)
		AssertEqual(0, State.Selected.Length, Trip)
		AssertEqual(1, Rig.Logged("INFO", "new_text_file_here was cancel"), Trip)
	}

	State := _SysA3_State()
	State.OnParse := _SysA3_Retire
	Rig := _SysA3_NewFile(State)
	AssertEqual(false, Rig.Answer)
	AssertEqual(0, State.Selected.Length)
	AssertEqual(1, Rig.Logged("INFO", "before selecting its created file"))
}
Test("system actions: a rename is prepared only for the file in the same folder (sysa3-folder)",
	_SysA3_NewFileWrongPlace)
