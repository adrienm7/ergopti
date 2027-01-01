; clipboard/tests/windows/unit/adapters/test_picture_refusals.ahk

; ==============================================================================
; MODULE: Pictures the Clipboard Refuses
; DESCRIPTION:
; What the clipboard adapters do when Windows refuses one step of a picture or of
; a copy: nothing is said to be written, the clipboard is let go, and the memory
; that was asked for is given back.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Writing =======
; ==========================
; ==========================

; Runs Write once per native step that refuses, and hands each result to Check(Why, Written,
; Freed, Awaited, Log): the memory given back, the driver's own changes still awaited, and the
; lines logged.
_CPR_Refusals(Write, Check) {
	for Row in [["the clipboard stays busy", "OpenClipboard"], ["it cannot be emptied", "EmptyClipboard"], ["there is no memory", "GlobalAlloc"],
		["the memory cannot be reached", "GlobalLock"], ["the content is refused", "SetClipboardData"]]
		_CBT_Isolate(Refuse.Bind(Row*))
	Refuse(Why, Native) {
		Freed := 0, Written := true, Log := [], Awaited := 0
		Free(Nth, Real) => (Freed += 1, Real.Call())
		Work() => _CNF_Natives(Map(Native, (*) => 0, "GlobalFree", Free), () => Written := Write.Call())
		Awaited := _CNF_Awaited(() => Log := CoreCapturedLog(Work))
		_CBT_AssertReleased(Why)
		Check.Call(Why, Native, Written, Freed, Awaited, Log)
	}
}

_CPR_File() {
	Check(Why, Native, Written, Freed, Awaited, Log) {
		AssertFalse(Written, Why . ": the caller is told")
		AssertEqual(Native == "GlobalAlloc" ? 0 : 1, Freed, Why . ": the memory asked for is given back")
		AssertEqual(Native == "SetClipboardData" ? 1 : 0, Awaited, Why . ": only a clipboard that was emptied has changed")
	}
	_CPR_Refusals(() => CB_WriteFile("C:\picture.gif"), Check)
	Asked := 0
	_HUI_With([[_CB_ResolveRestoreDebtBeforeMutation, () => false], [_CB_FileList, (Path) => (Asked += 1, 0)]],
		() => AssertFalse(CB_WriteFile("C:\picture.gif"), "a copy still owed comes first"))
	AssertEqual(0, Asked, "and nothing is asked for")
}
Test("clipboard pictures: a file that Windows refuses is not said to be copied (clipboard-native)", _CPR_File)

_CPR_Picture() {
	Said := Map("OpenClipboard", "the clipboard stayed busy", "GlobalAlloc", "no room for the picture", "GlobalLock", "no room for the picture")
	Check(Why, Native, Written, Freed, Awaited, Log) {
		AssertFalse(Written, Why . ": the caller is told")
		AssertEqual(Native == "GlobalLock" || Native == "SetClipboardData" ? 1 : 0, Freed, Why . ": the memory asked for is given back")
		AssertEqual(Native == "OpenClipboard" || Native == "EmptyClipboard" ? 0 : 1, Awaited, Why . ": only a clipboard that was emptied has changed")
		AssertEqual(1, CoreCapturedLogCount(Log, "[ERROR] [Clipboard]", "A picture could not be put on the clipboard: " . Said.Get(Native, "")), Why)
	}
	_CPR_Refusals(() => CB_WritePicture(Buffer(8, 1), Buffer(48, 1)), Check)
	Log := _DCL_Log(() => _HUI_With([[_CB_ResolveRestoreDebtBeforeMutation, () => false]],
		() => AssertFalse(CB_WritePicture(Buffer(8, 1), Buffer(48, 1)), "a copy still owed comes first")))
	AssertEqual("", Log, "it is told by its owner")
}
Test("clipboard pictures: a picture that Windows refuses is told, and leaks nothing (clipboard-native)", _CPR_Picture)

_CPR_ErrorNamed() {
	; Giving the memory back must not hide why the content was refused.
	static ERROR_ACCESS_DENIED := 5, ERROR_INVALID_HANDLE := 6
	Refuse(*) {
		A_LastError := ERROR_ACCESS_DENIED
		return 0
	}
	Free(Nth, Real) {
		Real.Call()
		A_LastError := ERROR_INVALID_HANDLE
		return 0
	}
	Thrown := 0
	_CNF_Natives(Map("SetClipboardData", Refuse, "GlobalFree", Free), () => Thrown := _MWT_Thrown(() => _CB_PutBytes(8, Buffer(48, 1))))
	AssertEqual(ERROR_ACCESS_DENIED, Thrown.Number)
}
Test("clipboard pictures: the error told is the one of the content refused (clipboard-native)", _CPR_ErrorNamed)

_CPR_Observer() {
	Name := "picture-refusals"
	CB_OpenOwnedObserver(Name)
	try {
		First := CB_ExpectOwnedChange(), Second := CB_ExpectOwnedChange()
		CB_CancelExpectedChange(Second)
		AssertTrue(CB_ConsumeOwnedChangeFor(Name), "the change that happens is the driver's")
		AssertFalse(CB_ConsumeOwnedChangeFor(Name), "one that was given up is not awaited: the next copy is the user's")
		CB_CancelExpectedChange(First)
	} finally CB_CloseOwnedObserver(Name)
}
Test("clipboard: an observer does not await a change that was given up (clipboard-native)", () => _CBT_Isolate(_CPR_Observer))





; ==========================
; ==========================
; ======= 2/ Reading =======
; ==========================
; ==========================

_CPR_Copied() {
	Take(Most := 1000) => CB_TakeCopied(Most, 100000)
	Saved := ClipboardAll()
	try {
		_CHW_Put([_CHW_Text("a text")])
		AssertEqual("text", Take()["kind"], "control")
		AssertEqual(0, _CNF_Native("OpenClipboard", (*) => 0, Take), "a busy clipboard is asked again by the caller")
		_CHW_Put([_CHW_Text("a long text"), [8, _CHW_Dib(4, 4)]])
		AssertEqual("none", Take(4)["kind"], "a picture beside a text too long is not what was copied")
		_CHW_Put([[8, _CHW_Dib(4, 4)]])
		AssertEqual("bitmap", Take()["kind"], "control")
		AssertEqual("none", _CNF_Native("GlobalLock", (*) => 0, Take)["kind"], "a content that cannot be reached is no content")
		_CHW_Put([_CHW_Text("a text"), ["CanIncludeInClipboardHistory", _CHW_Dword(1)]])
		AssertEqual("text", Take()["kind"], "control")
		AssertEqual("excluded", _CNF_Native("GlobalLock", (*) => 0, Take)["kind"], "a mark that cannot be read is taken for a refusal")
	} finally A_Clipboard := Saved
}
Test("clipboard history: a copy that cannot be read is not guessed (clipboard-native)", _CPR_Copied)

_CPR_Format() {
	Name := "Ergopti test format"
	Thrown := _CNF_Native("RegisterClipboardFormatW", (*) => 0, () => _MWT_Thrown(() => _CB_FormatNamed(Name)))
	AssertTrue(Thrown is OSError && Thrown.Extra == Name, "a format without a number is an error that names it")
	AssertEqual(DllCall("RegisterClipboardFormatW", "Str", Name, "UInt"), _CB_FormatNamed(Name), "and is asked again the next time")
}
Test("clipboard: a format Windows does not register is an error (clipboard-native)", _CPR_Format)

_CPR_Shape() {
	static HEADER := 40
	AssertThrows(() => _ClipboardCodec_Guid("no guid"), "a GUID that is none")
	Bitmap := Buffer(HEADER + 256 * 4 + 8, 0)
	NumPut("UInt", HEADER, "Int", 2, "Int", -2, "UShort", 1, "UShort", 8, Bitmap)
	AssertEqual(0, ClipboardCodec_DibShape(Bitmap.Ptr, HEADER - 1), "a header cut short")
	Shape := ClipboardCodec_DibShape(Bitmap.Ptr, Bitmap.Size)
	AssertEqual("2 2 " . HEADER + 256 * 4, Shape.width . " " . Shape.height . " " . Shape.offset,
		"without a number of colors, a bitmap of 8 bits has them all before its pixels")
	AssertEqual(0, ClipboardCodec_DibShape(Bitmap.Ptr, HEADER + 256 * 4), "and none without a pixel")
}
Test("clipboard codec: the pixels are found after every color (clipboard-history)", _CPR_Shape)
