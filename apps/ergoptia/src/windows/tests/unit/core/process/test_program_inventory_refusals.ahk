; tests/unit/core/process/test_program_inventory_refusals.ahk

; ==============================================================================
; MODULE: Program Inventory Refusal Tests
; DESCRIPTION:
; What the driver says of a program when Windows refuses a step or describes a
; file that changes while it is looked at. The files are real; one function of
; Windows at a time answers what the case needs.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\support\core\native_calls.ahk
#Include %A_LineFile%\..\test_program_inventory.ahk

global PINR_FIELDS := [0, 4, 8, 20, 24, 28, 32, 36, 44, 48]
global PINR_NORMAL := 0x80

; Runs Fn while Windows describes every file as Describe(Number, Fields) leaves
; it: Fields is the native record, Number the rank of the reading.
_PINR_Described(Describe, Fn) {
	Readings := 0
	Answer(PtrType, Handle, BufferType, Info, *) {
		Readings += 1
		for Offset in PINR_FIELDS
			NumPut("UInt", Offset == 0 ? PINR_NORMAL : 1000 + Offset, Info, Offset)
		Describe(Readings, Info)
		return 1
	}
	return NativeCalls_With([["kernel32\GetFileInformationByHandle", Answer]], Fn)
}

_PINR_File(Folder) {
	Path := Folder . "\note.txt"
	if !FileExist(Path)
		FileAppend("text", Path)
	return Path
}





; ==============================
; ==============================
; ======= 1/ The Reading =======
; ==============================
; ==============================

; Sharing 7 lets others read, write and delete; disposition 3 opens what exists.
; 0x00200000 follows no link, 0x02000000 opens folders too.
_PINR_Openings() {
	_PINV_In(Check)
	Check(Folder, Inventory) {
		Asked := [], Closed := 0
		Open(Args*) {
			AssertEqual("Str UInt UInt Ptr UInt UInt Ptr Ptr", Args[1] . " " . Args[3] . " " . Args[5] . " " . Args[7] . " "
				. Args[9] . " " . Args[11] . " " . Args[13] . " " . Args[15])
			Asked.Push(Format("{:x} {} {} {} {:x} {}", Args[4], Args[6], Args[8], Args[10], Args[12], Args[14]))
			AssertEqual(false, Inventory.Retire(), "a look under way is not closed under it")
			return NativeCalls_Real("kernel32\CreateFileW", Args*)
		}
		Close(Args*) {
			Closed += 1
			AssertEqual(false, Inventory.Retire(), "nor closed twice at once")
			return NativeCalls_Real("kernel32\CloseHandle", Args*)
		}
		Look(Path) {
			Asked := [], Closed := 0
			return NativeCalls_With([["kernel32\CreateFileW", Open], ["kernel32\CloseHandle", Close]], () => Inventory.Identity(Path))
		}
		Look(_PINR_File(Folder))
		AssertEqual(3, Asked.Length, "what it is, then twice whether it can be read")
		AssertEqual("0 7 0 3 2200000 0", Asked[1])
		AssertEqual("80000000 7 0 3 200000 0", Asked[2])
		AssertEqual(Asked[2], Asked[3])
		AssertEqual(3, Closed)
		Look(Folder)
		AssertEqual(1, Asked.Length, "a folder is not read")
		Look(Folder . "\absent")
		AssertEqual(0, Closed, "nothing was opened, nothing is closed")
	}
}
Test("program inventory: a file is opened to look, never to write", _PINR_Openings)

_PINR_Kinds() {
	_PINV_In(Check)
	Check(Folder, Inventory) {
		Path := _PINR_File(Folder)
		Attributes := 0
		Said() => _PINR_Described((Number, Info) => NumPut("UInt", Attributes, Info, 0), () => Inventory.Identity(Path))
		for Wanted in [[0x80, "file 1 0"], [0x01, "file 1 0"], [0x10, "directory 0 0"], [0x400, "other 0 0"], [0x410, "other 0 0"]] {
			Attributes := Wanted[1]
			AssertEqual(Wanted[2], _PINV_Is(Said()), Format("attributes {:x}", Attributes))
		}
		Attributes := 0x80
		AssertEqual("128:1004:1008:1020:1024:1028:1032:1036:1044:1048:", Said()["token"], "the token is all that names the file")
	}
}
Test("program inventory: a link is no program and a read-only file is a file", _PINR_Kinds)

_PINR_Changed() {
	_PINV_In(Check)
	Check(Folder, Inventory) {
		Path := _PINR_File(Folder)
		Said(Reading, Offset) {
			Change(Number, Info) {
				if Number == Reading
					NumPut("UChar", NumGet(Info, Offset, "UChar") ^ 1, Info, Offset)
			}
			return _PINR_Described(Change, () => _PINV_Refusal(() => Inventory.Identity(Path)))
		}
		for Offset in PINR_FIELDS {
			AssertEqual("Program read probe identity changed.", Said(2, Offset), "field " . Offset)
			AssertEqual("Program read probe identity changed.", Said(3, Offset), "field " . Offset)
			AssertEqual("Program metadata changed.", Said(4, Offset), "field " . Offset)
		}
		AssertEqual("nothing", Said(5, 0))
	}
}
Test("program inventory: a file that changes while it is looked at is not judged", _PINR_Changed)





; ===============================
; ===============================
; ======= 2/ The Refusals =======
; ===============================
; ===============================

; The answers of a refused step, the Nth time a function is asked.
_PINR_Nth(Name, Nth, Refusal) {
	Count := 0
	Answer(Args*) => (++Count == Nth ? Refusal() : NativeCalls_Real(Name, Args*))
	return [Name, Answer]
}

_PINR_RefusedLook() {
	_PINV_In(Check)
	Check(Folder, Inventory) {
		Path := _PINR_File(Folder)
		Said(Name, Nth, Code, Value := 0) => NativeCalls_With([_PINR_Nth("kernel32\" . Name, Nth, NativeCalls_Refusal(Code, Value))],
			() => _PINV_Refusal(() => Said.Info := Inventory.Identity(Path)))
		AssertEqual("Program identity unavailable.", Said("CreateFileW", 1, 5, -1), "a refused file is not a missing one")
		AssertEqual("Program metadata unavailable.", Said("GetFileInformationByHandle", 1, 5))
		AssertEqual("Program read probe metadata unavailable.", Said("GetFileInformationByHandle", 2, 5))
		AssertEqual("Program metadata unavailable.", Said("GetFileInformationByHandle", 4, 5))
		for Nth in [2, 3] {
			AssertEqual("nothing", Said("CreateFileW", Nth, 5, -1))
			AssertEqual("file 0 0", _PINV_Is(Said.Info), "a file the user may not read, at reading " . Nth)
			AssertEqual("Program read eligibility unavailable.", Said("CreateFileW", Nth, 32, -1))
		}
		Closed := []
		NativeCalls_With([["kernel32\CloseHandle", (Args*) => (Closed.Push(Args[2]), NativeCalls_Real("kernel32\CloseHandle", Args*))]],
			() => Said("CreateFileW", 2, 5, -1))
		AssertEqual(2, Closed.Length, "a refused reading has nothing to close")
		AssertEqual("Program metadata handle retirement refused.", Said("CloseHandle", 1, 6))
		AssertEqual(1, Inventory.Debts.Length, "the handle is kept for the next look")
		AssertEqual(true, Inventory.Retire())
	}
}
Test("program inventory: a refused look says which step", _PINR_RefusedLook)

_PINR_RefusedList() {
	_PINV_In(Check)
	Check(Folder, Inventory) {
		_PINR_File(Folder)
		Said(Name, Nth, Code, Value := 0) => NativeCalls_With([_PINR_Nth("kernel32\" . Name, Nth, NativeCalls_Refusal(Code, Value))],
			() => _PINV_Refusal(() => Said.List := Inventory.List(Folder, 5)))
		AssertEqual("nothing", Said("FindFirstFileW", 1, 2, -1))
		AssertTrue(Said.List["names"].Length == 0 && Said.List["truncated"] == false, "a disk without a file lists nothing")
		AssertEqual("Program directory enumeration unavailable.", Said("FindFirstFileW", 1, 5, -1))
		AssertEqual("Program directory enumeration refused.", Said("FindNextFileW", 2, 5), "half a list is no list")
		AssertEqual("Program directory handle retirement refused.", Said("FindClose", 1, 6))
		AssertEqual(true, Inventory.Retire())
		Asked := []
		First(Args*) {
			AssertEqual(false, Inventory.Retire(), "a list under way is not closed under it")
			Asked.Push(Args[2])
			return NativeCalls_Real("kernel32\FindFirstFileW", Args*)
		}
		NativeCalls_With([["kernel32\FindFirstFileW", First]], () => Inventory.List(Folder . "\/", 5))
		AssertEqual(Folder . "\*", Asked[1])
	}
}
Test("program inventory: a refused list says which step", _PINR_RefusedList)





; ===============================
; ===============================
; ======= 3/ The Programs =======
; ===============================
; ===============================

; Windows calls 0 and 6 the 32-bit and 64-bit programs; 1 is one for DOS.
_PINR_Runs() {
	Search := ""
	_PINV_In(Check, () => Search)
	Check(Folder, Inventory) {
		FileCopy(A_AhkPath, Folder . "\tool.exe")
		Kind := 0, Runs := 1
		Answer(StrType, Path, OutType, &Out, *) => (Out := Kind, Runs)
		With(Fn) => NativeCalls_With([["kernel32\GetBinaryTypeW", Answer]], Fn)
		for Wanted in [[0, "file 1 1"], [1, "file 1 0"], [6, "file 1 1"]] {
			Kind := Wanted[1]
			AssertEqual(Wanted[2], _PINV_Is(With(() => Inventory.Identity(Folder . "\tool.exe"))), "kind " . Kind)
		}
		AssertEqual(A_AhkPath, With(() => Inventory.Interpreter([], "autohotkey"))["executable"])
		Runs := 0
		AssertEqual(false, With(() => Inventory.Interpreter([], "autohotkey")), "an interpreter Windows cannot run is none")
		; Each é takes two bytes: the bound is one of bytes, not of letters.
		Search := StrReplace(Format("{:0" . ProgramProviderSession.MAX_PATH_BYTES // 2 + 1 . "}", 0), "0", "é")
		AssertEqual("Program interpreter PATH unavailable.", _PINV_Refusal(() => Inventory.Interpreter([], "python")))
	}
}
Test("program inventory: a program is one this Windows runs", _PINR_Runs)

_PINR_Catalog() {
	global _SharedDir
	Had := IsSet(_SharedDir), Saved := Had ? _SharedDir : ""
	Asked := []
	Read(Path, Limit) => (Asked.Push(Path . "|" . Limit), false)
	Make() => UpdaterDoubles_With([[FSReadUtf8ExactBounded, Read]], ProgramProviders_Create)
	try {
		_SharedDir := "C:\shared"
		AssertEqual(false, Make(), "a list that cannot be read gives no program")
		AssertEqual("C:\shared\shortcuts\data\actions\program_providers.json|" . ProgramProviderSession.MAX_CATALOGUE_BYTES, Asked[1])
		_SharedDir := unset
		AssertEqual(false, Make(), "nor does a driver without its data")
		AssertEqual(1, Asked.Length)
	} finally
		_SharedDir := Had ? Saved : unset
	AssertTrue(ProgramProviders_Create() is ProgramProviderSession, "the shipped list is read")
}
Test("program inventory: the list of programs is the shipped one", _PINR_Catalog)
