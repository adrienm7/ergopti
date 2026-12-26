; tests/unit/hotstrings/adapters/test_template_desktop.ahk

; ==============================================================================
; MODULE: Template Values Read From Windows
; DESCRIPTION:
; What {battery}, {locale}, {uuid}, a personal file's path and the clipboard
; history answer for every state Windows can report. The Windows calls are
; ports here: a test computer has one battery and one clipboard only.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_ScriptDir%/../hotstrings/adapters/template_desktop.ahk





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; Runs Body while the Windows functions named in Fakes answer by a port. Every
; other native call reaches Windows as usual. AutoHotkey turns a function's name
; into its address when it loads the script: both spellings are answered.
_TDK_WithWindows(Fakes, Body) {
	Native := Func.Prototype.GetOwnPropDesc("Call").Call
	Known := Map()
	for Name, Fake in Fakes {
		Parts := StrSplit(Name, "\")
		Module := DllCall("kernel32\LoadLibraryW", "Str", Parts[1], "Ptr")
		Known[DllCall("kernel32\GetProcAddress", "Ptr", Module, "AStr", Parts[2], "Ptr")] := Fake
		Known[Name] := Fake
	}
	Port(Self, Target, Args*) => Known.Has(Target) ? Known[Target].Call(Args*) : Native(Self, Target, Args*)
	try {
		DllCall.DefineProp("Call", { Call: Port })
		return Body.Call()
	} finally DllCall.DeleteProp("Call")
}

; An answer as « field=value ».
_TDK_Text(Answer) {
	Text := ""
	for Field, Value in Answer
		Text .= Field . "=" . Value
	return Text
}





; =====================================
; =====================================
; ======= 2/ System information =======
; =====================================
; =====================================

_TDK_Battery() {
	Read(Accepted, Flag, Percent) {
		Fill(_Type, Status, *) {
			NumPut("UChar", Flag, "UChar", Percent, Status, 1)
			return Accepted
		}
		return _TDK_Text(_TDK_WithWindows(Map("kernel32\GetSystemPowerStatus", Fill), HsTplDesktopBattery))
	}
	for Row in [[1, 0, 57, "value=57"], [1, 8, 100, "value=100"], [1, 1, 0, "value=0"], [1, 0, 101, "reason=unavailable"],
		[1, 128, 57, "reason=unavailable"], [1, 136, 57, "reason=unavailable"], [1, 255, 57, "reason=unavailable"],
		[1, 0, 255, "reason=unavailable"], [0, 0, 57, "reason=unavailable"]]
		AssertEqual(Row[4], Read(Row[1], Row[2], Row[3]), "accepted " . Row[1] . ", flag " . Row[2] . ", percent " . Row[3])
}
Test("template desktop: the battery's charge, or none on a computer without one (template-desktop)", _TDK_Battery)

_TDK_Locale() {
	Read(Accepted, Tag) {
		Fill(_Type, Name, _UnitsType, Units, *) {
			AssertEqual(170, Name.Size, "room for the longest locale name")
			AssertEqual(85, Units)
			StrPut(Tag, Name, "UTF-16")
			return Accepted
		}
		return _TDK_Text(_TDK_WithWindows(Map("kernel32\GetUserDefaultLocaleName", Fill), HsTplDesktopLocale))
	}
	AssertEqual("value=fr-FR", Read(6, "fr-FR"))
	AssertEqual("reason=unavailable", Read(0, "fr-FR"))
	AssertEqual("reason=unavailable", Read(1, ""))
}
Test("template desktop: the user's locale, or none (template-desktop)", _TDK_Locale)

_TDK_Uuid() {
	Fill(_Type, Guid, *) {
		NumPut("UInt", 0x1234ABCD, "UShort", 0x5678, "UShort", 0x4ABC, "UInt64", 0xEFCDAB8967452389, Guid)
		return 0
	}
	AssertTrue(_TDK_WithWindows(Map("ole32\CoCreateGuid", Fill), HsTplDesktopUuid) == "1234abcd-5678-4abc-8923-456789abcdef",
		"the whole identifier, in lower case, without braces")
	Refuse(Name, Code, Message) {
		Problem := 0
		try _TDK_WithWindows(Map(Name, (*) => Code), HsTplDesktopUuid)
		catch as Err
			Problem := Err
		AssertTrue(Problem is OSError, "no identifier is never typed as one")
		AssertEqual(Message, Problem.Extra)
		AssertEqual(Code, Problem.Number)
	}
	Refuse("ole32\CoCreateGuid", 8, "CoCreateGuid refused a new identifier.")
	Refuse("ole32\StringFromGUID2", 0, "StringFromGUID2 refused the identifier.")
}
Test("template desktop: a new identifier is written whole, or refused (template-desktop)", _TDK_Uuid)

_TDK_Beep() {
	Played := []
	Ask(Works) {
		Play(_This, Sound, *) {
			Played.Push(Sound)
			if !Works
				throw Error("no sound card")
		}
		try {
			SoundPlay.DefineProp("Call", { Call: Play })
			return HsTplDesktopBeep()
		} finally SoundPlay.DeleteProp("Call")
	}
	AssertEqual(1, Ask(true))
	AssertEqual(0, Ask(false), "a computer without sound is no error")
	AssertEqual("*-1 *-1", _JoinParts(Played), "the simple beep")
}
Test("template desktop: the beep says whether it was played (template-desktop)", _TDK_Beep)

_TDK_RealPath() {
	Closed := []
	; What Windows says of one opened path: its length asked first, then its text.
	Read(Final, First := StrLen(Final) + 1, Second := StrLen(Final)) {
		Name(_Type, Handle, _OutType, Out, _UnitsType, Units, *) {
			AssertEqual(77, Handle)
			if !IsObject(Out)
				return First
			StrPut(Final, Out, StrLen(Final), "UTF-16")
			return Second
		}
		return _TDK_Text(_TDK_WithWindows(Map("kernel32\CreateFileW", (*) => 77,
			"kernel32\GetFinalPathNameByHandleW", Name, "kernel32\CloseHandle", (_Type, Handle) => Closed.Push(Handle)),
			() => HsTplDesktopRealPath("C:\asked")))
	}
	AssertEqual("path=C:\real\a.txt", Read("\\?\C:\real\a.txt"))
	AssertEqual("path=\\server\share\a.txt", Read("\\?\UNC\server\share\a.txt"), "a network path")
	AssertEqual("path=", Read("\\?\"))
	AssertEqual("path=D:\plain", Read("D:\plain"))
	Count := Closed.Length
	for Refused in [Read("\\?\C:\a", 0), Read("\\?\C:\a", 7 + 1, 0), Read("\\?\C:\a", 8, 8), Read("\\?\C:\a", 8, 9)]
		AssertEqual("reason=unavailable", Refused, "refusal " . A_Index)
	AssertEqual(Count + 4, Closed.Length, "every opened file is closed")
	Missing(Code) {
		Fail(*) {
			A_LastError := Code
			return -1
		}
		return _TDK_Text(_TDK_WithWindows(Map("kernel32\CreateFileW", Fail), () => HsTplDesktopRealPath("C:\asked")))
	}
	for Code, Reason in Map(2, "not_found", 3, "not_found", 5, "unavailable", 32, "unavailable")
		AssertEqual("reason=" . Reason, Missing(Code), "error " . Code)
}
Test("template desktop: a path is the real one, or says why not (template-desktop)", _TDK_RealPath)

; On the real disk: a folder opens too, even held by another program.
_TDK_RealFolder() {
	Folder := _LCT_TempDir()
	try {
		FileAppend("x", Folder . "Held.txt", "UTF-8-RAW")
		Held := FileOpen(Folder . "Held.txt", "rw")
		try {
			AssertEqual(1, HsTplDesktopRealPath(Folder . ".\held.txt").Has("path"), "a file in use is still found")
			AssertEqual("Held.txt", SubStr(HsTplDesktopRealPath(Folder . "Held.txt")["path"], -8))
		} finally Held.Close()
		AssertTrue(HsTplDesktopRealPath(RTrim(Folder, "\")).Has("path"), "a folder has a real path")
		AssertEqual("reason=not_found", _TDK_Text(HsTplDesktopRealPath(Folder . "gone\a.txt")))
	} finally DirDelete(Folder, true)
}
Test("template desktop: files in use and folders have a real path (template-desktop)", _TDK_RealFolder)





; ====================================
; ====================================
; ======= 3/ Clipboard history =======
; ====================================
; ====================================

; Reads entry Index of a scripted history. World: enabled, status, texts (""
; for an entry without text), waits (polls before an operation ends, -1 for
; never), ends (its last state). The answer counts what stays held.
_TDK_History(Index, World, Deadline := TEST_NATIVE_SETTLE_TIMEOUT_MS) {
	Texts := World.HasOwnProp("texts") ? World.texts : ["now", "one", "two"]
	Get(Field, Default) => World.HasOwnProp(Field) ? World.%Field% : Default
	Seen := { held: 0, strings: 0, polls: 0, asked: "" }
	Strings := Map(), NextString := 500
	; Slots of the Windows interfaces, by object and method index.
	Slots := Map("statics.10", (_Type, Out) => (%Out% := Get("enabled", 1)),
		"statics.6", (_Type, Out) => (Seen.held += 1, %Out% := 2),
		"history.8", (_Type, Out) => (Seen.held += 1, %Out% := 3), "result.6", (_Type, Out) => (%Out% := Get("status", 0)),
		"result.7", (_Type, Out) => (Seen.held += 1, %Out% := 4), "items.7", (_Type, Out) => (%Out% := Texts.Length),
		"items.6", (_IndexType, At, _Type, Out) => (Seen.held += 1, Seen.entry := At + 1, %Out% := 5),
		"item.8", (_Type, Out) => (Seen.held += 1, %Out% := 6),
		"view.10", (_FormatType, Format, _Type, Out) => (Seen.asked := Strings[Format], %Out% := Texts[Seen.entry] != ""),
		"view.12", (_Type, Out) => (Seen.held += 1, %Out% := 7),
		"text.8", (_Type, Out) => (%Out% := Make(Texts[Seen.entry])))
	Names := ["statics", "history", "result", "items", "item", "view", "text"]
	Make(Text) {
		NextString += 1, Seen.strings += 1, Strings[NextString] := Text
		return NextString
	}
	Method(_This, Slot, Target, Args*) {
		if Target is Integer
			return Slots[Names[Target] . "." . Slot].Call(Args*)
		AssertEqual(7, Slot, "an operation is asked its state only")
		Seen.polls += 1
		Waits := Get("waits", 0)
		%Args[2]% := (Waits < 0 || Seen.polls <= Waits) ? 0 : Get("ends", 1)
	}
	Activate(_ClassType, ClassName, _GuidType, Guid, _OutType, Out, *) {
		AssertEqual("Windows.ApplicationModel.DataTransfer.Clipboard", Strings[ClassName])
		if Get("absent", false)
			throw OSError(0x80040154)
		Seen.held += 1, %Out% := 1
	}
	Fakes := Map("combase\WindowsCreateString", (_T, Text, _U, Length, _P, Out, *) => (%Out% := Make(SubStr(Text, 1, Length))),
		"combase\WindowsDeleteString", (_T, Handle) => Seen.strings -= 1, "combase\RoGetActivationFactory", Activate)
	Ports := Map(ComCall, Method, ComObjQuery, (_This, Operation, *) => { operation: Operation },
		ObjRelease, (_This, Pointer) => Seen.held -= 1, _HsTplDesktopHStringText, (_This, Handle) => Strings[Handle])
	try {
		for Owner, Port in Ports
			Owner.DefineProp("Call", { Call: Port })
		Seen.answer := _TDK_Text(_TDK_WithWindows(Fakes, () => HsTplDesktopClipboardHistory(Index, A_TickCount + Deadline, 1)))
	} finally {
		for Owner in Ports
			if Owner.HasOwnProp("Call")
				Owner.DeleteProp("Call")
	}
	AssertEqual("0 0", Seen.held . " " . Seen.strings, "nothing of Windows stays held after « " . Seen.answer . " »")
	return Seen
}

_TDK_HistoryAnswers() {
	One := _TDK_History(1, {})
	AssertEqual("value=one", One.answer, "the entry before the current one")
	AssertEqual("Text", One.asked)
	AssertEqual(2, One.polls)
	AssertEqual("value=two", _TDK_History(2, {}).answer)
	AssertEqual("reason=not_found", _TDK_History(3, {}).answer)
	AssertEqual("value=", _TDK_History(1, { texts: ["now", ""] }).answer, "a picture has no text")
	AssertEqual("value=one", _TDK_History(1, { enabled: 0x101 }).answer)
	AssertEqual("reason=not_supported", _TDK_History(1, { enabled: 0 }).answer, "the history is turned off")
	AssertEqual("reason=not_supported", _TDK_History(1, { enabled: 0x100 }).answer, "only the low byte is the answer")
	AssertEqual("reason=permission_missing", _TDK_History(1, { status: 1 }).answer)
	AssertEqual("reason=not_supported", _TDK_History(1, { status: 2 }).answer)
	AssertEqual("reason=unavailable", _TDK_History(1, { absent: true }).answer, "an older Windows")
}
Test("template desktop: each state of the clipboard history has its answer (template-desktop)", _TDK_HistoryAnswers)

_TDK_HistoryWaits() {
	Slow := _TDK_History(1, { waits: 3 })
	AssertEqual("value=one", Slow.answer, "a slow history is waited for")
	AssertEqual(5, Slow.polls)
	Late := _TDK_History(1, { waits: -1 }, TEST_NATIVE_QUIET_MS)
	AssertEqual("reason=cancelled", Late.answer, "but not past the deadline")
	AssertTrue(Late.polls > 1)
	AssertEqual("reason=cancelled", _TDK_History(1, { waits: -1 }, 0).answer)
	for State in [2, 3]
		AssertEqual("reason=unavailable", _TDK_History(1, { ends: State }).answer, "an operation that fails: " . State)
}
Test("template desktop: the clipboard history is waited for until the deadline (template-desktop)", _TDK_HistoryWaits)

; The text Windows hands over, whole, and none for an empty handle.
_TDK_NativeText() {
	AssertTrue(_HsTplDesktopHStringText(0) == "")
	Units := 5, Text := Buffer(20)
	StrPut("été★x", Text, "UTF-16")
	Raw(_Type, Handle, _UnitsType, Out, *) {
		AssertEqual(9, Handle)
		%Out% := Units
		return Text.Ptr
	}
	Read() => _TDK_WithWindows(Map("combase\WindowsGetStringRawBuffer", Raw), () => _HsTplDesktopHStringText(9))
	AssertTrue(Read() == "été★x")
	Units := 3
	AssertTrue(Read() == "été", "no character past its length")
	Guid := _HsTplDesktopGuid("{D2AC1B6A-D29F-554B-B303-F0452345FE02}")
	AssertEqual("16 D2AC1B6A D29F 2", Guid.Size . Format(" {:X} {:X} {:X}", NumGet(Guid, 0, "UInt"), NumGet(Guid, 4, "UShort"),
		NumGet(Guid, 15, "UChar")))
}
Test("template desktop: a text of Windows is read whole (template-desktop)", _TDK_NativeText)
