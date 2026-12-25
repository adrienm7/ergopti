; tests/unit/core/process/test_program_inventory.ahk

; ==============================================================================
; MODULE: Program Inventory Tests
; DESCRIPTION:
; How the driver looks at a program the user chose, on real files: what a path
; holds, what a folder lists, where an interpreter is found. A file replaced or
; written meanwhile changes its token, a PATH entry that is no full path is never
; searched, and a handle Windows will not close stops the next look.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\support\updater\scripted_request.ahk

; Runs Fn(Folder, Inventory) in a folder of its own.
_PINV_In(Fn, PathFn := 0) {
	static Serial := 0
	Folder := A_Temp . "\program_inventory_" . DllCall("GetCurrentProcessId", "UInt") . "_" . A_TickCount . "_" . ++Serial
	DirCreate(Folder)
	Inventory := ProgramProvidersNative(0, PathFn)
	try {
		Fn(Folder, Inventory)
		AssertEqual(0, Inventory.Debts.Length, "no handle stays open")
		AssertFalse(Inventory.Busy)
	} finally
		DirDelete(Folder, true)
}

_PINV_Refusal(Fn) {
	try
		Fn()
	catch as Err
		return Err.Message
	return "nothing"
}

_PINV_Is(Info) => Info["kind"] . " " . Info["readable"] . " " . Info["executable"]





; =============================
; =============================
; ======= 1/ What it is =======
; =============================
; =============================

_PINV_Identity() {
	_PINV_In(Check)
	Check(Folder, Inventory) {
		FileCopy(A_AhkPath, Folder . "\run.EXE")
		FileCopy(A_AhkPath, Folder . "\run.dat")
		FileAppend("text", Folder . "\note.exe")
		AssertEqual("file 1 1", _PINV_Is(Inventory.Identity(Folder . "\run.EXE")))
		AssertEqual("file 1 0", _PINV_Is(Inventory.Identity(Folder . "\run.dat")), "a program is named .exe")
		AssertEqual("file 1 0", _PINV_Is(Inventory.Identity(Folder . "\note.exe")), "and holds one")
		AssertEqual("directory 0 0", _PINV_Is(Inventory.Identity(Folder)))
		for Name in ["absent.exe", "absent\file.exe"] {
			Missing := Inventory.Identity(Folder . "\" . Name)
			AssertEqual("missing missing 2", Missing["kind"] . " " . Missing["token"] . " " . Missing.Count)
		}
		for Bad in ["", "run.exe", "..\run.exe", 5]
			AssertEqual("Program identity unavailable.", _PINV_Refusal(ObjBindMethod(Inventory, "Identity", Bad)))
	}
}
Test("program inventory: a path is a program, a file, a folder or nothing", _PINV_Identity)

_PINV_Token() {
	_PINV_In(Check)
	Check(Folder, Inventory) {
		Path := Folder . "\a.txt"
		FileAppend("one", Path)
		First := Inventory.Identity(Path)["token"]
		AssertEqual(10, StrSplit(RTrim(First, ":"), ":").Length)
		AssertEqual(First, Inventory.Identity(Path)["token"], "an untouched file is the same file")
		FileAppend("two", Path)
		Second := Inventory.Identity(Path)["token"]
		AssertTrue(First != Second, "a longer file is another one")
		FileCopy(Path, Folder . "\b.txt")
		FileMove(Folder . "\b.txt", Path, true)
		AssertTrue(Second != Inventory.Identity(Path)["token"], "a file put in its place is another one")
	}
}
Test("program inventory: a file replaced or written has another token", _PINV_Token)

_PINV_Unreadable() {
	_PINV_In(Check)
	Check(Folder, Inventory) {
		Path := Folder . "\a.txt"
		FileAppend("one", Path)
		Held := FileOpen(Path, "rw -r")
		try
			AssertEqual("Program read eligibility unavailable.", _PINV_Refusal(() => Inventory.Identity(Path)),
				"a file another program holds is not judged")
		finally
			Held.Close()
		AssertEqual("file 1 0", _PINV_Is(Inventory.Identity(Path)), "the next look starts afresh")
	}
}
Test("program inventory: a held file is not judged", _PINV_Unreadable)





; ================================
; ================================
; ======= 2/ What it lists =======
; ================================
; ================================

_PINV_List() {
	_PINV_In(Check)
	Check(Folder, Inventory) {
		Listed(Path, Limit := 10) {
			Answer := Inventory.List(Path, Limit), Text := ""
			for Name in Answer["names"]
				Text .= Name . " "
			return Sort(RTrim(Text), "D ") . "|" . Answer["truncated"]
		}
		AssertEqual("|0", Listed(Folder), "an empty folder lists nothing")
		FileAppend("", Folder . "\a.txt"), FileAppend("", Folder . "\b.exe"), DirCreate(Folder . "\c")
		AssertEqual("a.txt b.exe c|0", Listed(Folder))
		AssertEqual("a.txt b.exe c|0", Listed(Folder . "\"), "a slash at the end does not matter")
		AssertEqual("a.txt b.exe c|0", Listed(StrReplace(Folder, "\", "/") . "/"))
		AssertEqual("a.txt b.exe c|0", Listed(Folder, 3))
		AssertEqual(1, Inventory.List(Folder, 2)["truncated"], "a longer folder says so")
		AssertEqual(2, Inventory.List(Folder, 2)["names"].Length)
		AssertEqual("Program directory enumeration unavailable.", _PINV_Refusal(() => Inventory.List(Folder . "\absent", 5)))
		for Bad in ["", "sub", 5]
			AssertEqual("Program directory unavailable.", _PINV_Refusal(ObjBindMethod(Inventory, "List", Bad, 5)))
	}
}
Test("program inventory: a folder lists its names up to the limit", _PINV_List)





; ==================================
; ==================================
; ======= 3/ The interpreter =======
; ==================================
; ==================================

_PINV_Interpreter() {
	Search := ""
	_PINV_In(Check, () => Search)
	Check(Folder, Inventory) {
		for Name in ["one", "two"]
			DirCreate(Folder . "\" . Name), FileCopy(A_AhkPath, Folder . "\" . Name . "\tool.exe")
		FileAppend("text", Folder . "\one\other.exe"), FileCopy(A_AhkPath, Folder . "\two\other.exe")
		Found(Commands*) {
			Answer := Inventory.Interpreter(Commands, "python")
			return Answer is Map ? StrReplace(Answer["executable"], Folder . "\") : Answer
		}
		Search := ";.;relative;" . Folder . "\one\;" . Folder . "\two"
		AssertEqual("one\tool.exe", Found("absent.exe", "tool.exe"))
		AssertEqual("two\other.exe", Found("other.exe"), "a file that is no program is passed over")
		AssertEqual(false, Found("absent.exe"))
		AssertEqual(Inventory.Identity(Folder . "\one\tool.exe")["token"], Inventory.Interpreter(["tool.exe"], "python")["token"])
		Own := Inventory.Interpreter(["absent.exe"], "autohotkey")
		AssertEqual(A_AhkPath, Own["executable"], "the interpreter that runs the driver is one")
		AssertEqual(Inventory.Identity(A_AhkPath)["token"], Own["token"])
		Saved := A_WorkingDir
		SetWorkingDir(Folder . "\one")
		try {
			Search := ";.;"
			AssertEqual(false, Found("tool.exe"), "the current folder is never searched")
		} finally
			SetWorkingDir(Saved)
	}
}
Test("program inventory: an interpreter comes from the full paths of PATH only", _PINV_Interpreter)

_PINV_PathBounds() {
	Search := ""
	_PINV_In(Check, () => Search)
	Check(Folder, Inventory) {
		Say() => _PINV_Refusal(() => Inventory.Interpreter([], "python"))
		Many(Count) {
			Text := ""
			loop Count
				Text .= "C:\d;"
			return Text
		}
		Search := Many(ProgramProviderSession.MAX_PATH_DIRECTORIES)
		AssertEqual("nothing", Say())
		Search .= "C:\d"
		AssertEqual("Program interpreter PATH exceeds its bound.", Say())
		Search := Format("{:0" . ProgramProviderSession.MAX_PATH_BYTES . "}", 0)
		AssertEqual("nothing", Say())
		Search .= "0"
		AssertEqual("Program interpreter PATH unavailable.", Say())
		Search := 5
		AssertEqual("Program interpreter PATH unavailable.", Say())
	}
	Inventory := ProgramProvidersNative()
	AssertEqual(EnvGet("PATH"), Inventory.PathFn.Call(), "without a double it is the user's PATH")
}
Test("program inventory: a PATH out of measure is refused", _PINV_PathBounds)

_PINV_Route() {
	global _ConfigDir
	Had := IsSet(_ConfigDir), Saved := Had ? _ConfigDir : ""
	try {
		_ConfigDir := "C:\users\me\"
		AssertEqual("C:\users\me\scripts", ProgramProviders_ConfigRoute())
		AssertEqual("C:\users\me\scripts", ProgramProvidersNative().Ports()["route"].Call())
		_ConfigDir := "relative"
		AssertEqual(false, ProgramProviders_ConfigRoute())
		_ConfigDir := unset
		AssertEqual(false, ProgramProviders_ConfigRoute())
	} finally
		_ConfigDir := Had ? Saved : unset
}
Test("program inventory: the user's scripts live beside the configuration", _PINV_Route)





; ==============================
; ==============================
; ======= 4/ The handles =======
; ==============================
; ==============================

; A handle Windows does not close is kept, and nothing is looked at before it is.
_PINV_Debts() {
	_PINV_In(Check)
	Check(Folder, Inventory) {
		Ports := Inventory.Ports()
		AssertEqual(true, Ports["retire"].Call(), "nothing to close")
		Event := DllCall("CreateEventW", "Ptr", 0, "Int", 1, "Int", 0, "Ptr", 0, "Ptr")
		Data := Buffer(592, 0)
		Search := DllCall("FindFirstFileW", "Str", Folder . "\*", "Ptr", Data, "Ptr")
		Inventory.Debts.Push(Map("kind", "file", "handle", Event), Map("kind", "directory", "handle", Search))
		AssertEqual(true, Ports["retire"].Call())
		AssertEqual(0, Inventory.Debts.Length)
		Inventory.Debts.Push(Map("kind", "file", "handle", 0))
		AssertEqual(false, Ports["retire"].Call(), "a refused closing is not forgotten")
		AssertEqual(1, Inventory.Debts.Length)
		AssertEqual("Program identity unavailable.", _PINV_Refusal(() => Ports["identity"].Call(Folder)))
		AssertEqual("Program directory unavailable.", _PINV_Refusal(() => Ports["list"].Call(Folder, 5)))
		Inventory.Debts := []
		Inventory.Busy := true
		AssertEqual(false, Ports["retire"].Call(), "a look under way is not closed under it")
		AssertEqual("Program identity unavailable.", _PINV_Refusal(() => Ports["identity"].Call(Folder)))
		Inventory.Busy := false
		AssertEqual("directory", Ports["identity"].Call(Folder)["kind"])
		AssertEqual(5, Ports.Count)
	}
}
Test("program inventory: a handle that stays open stops the next look", _PINV_Debts)
