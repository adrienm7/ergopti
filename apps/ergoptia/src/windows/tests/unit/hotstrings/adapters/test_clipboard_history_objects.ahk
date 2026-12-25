; tests/unit/hotstrings/adapters/test_clipboard_history_objects.ahk

; ==============================================================================
; MODULE: Clipboard History Of Windows
; DESCRIPTION:
; {clipboard:N} against objects in memory that answer as those of Windows do:
; called through their real method tables, asked for their real interfaces, and
; counted, so that whatever Windows answers nothing of it stays held.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================================
; ============================================
; ======= 1/ The history of a computer =======
; ============================================
; ============================================

; The history of a computer. texts: its entries, "" for one without text; late:
; the operation that never ends; failed: the one that fails; empty: the one that
; ends without a result.
_CHX_World(Texts, More := 0) {
	World := { texts: Texts, late: "", failed: "", empty: "", polls: 0, entry: 0, dirty: "", objects: [], callbacks: [] }
	if IsObject(More)
		for Name, Value in More.OwnProps()
			World.%Name% := Value
	return World
}

; The identifier at Address, as Windows writes it.
_CHX_Guid(Address) {
	Text := Buffer(80)
	DllCall("ole32\StringFromGUID2", "Ptr", Address, "Ptr", Text, "Int", 40)
	return StrGet(Text, "UTF-16")
}

; Fills what a method hands over; the caller must have left it empty.
_CHX_Give(World, Out, Value, Kind := "Ptr") {
	if (NumGet(Out, Kind == "Ptr" ? "Ptr" : "UInt") != 0)
		World.dirty .= Kind . " "
	NumPut(Kind, Value, Out)
	return 0
}

; An object of Windows: Methods by their place in its table, Kin by interface.
_CHX_Object(World, Methods, Kin := 0) {
	Refused := 0x80004001 << 32 >> 32
	One := { refs: 0, table: Buffer(16 * A_PtrSize), memory: Buffer(A_PtrSize) }
	Query(This, Iid, Out, *) {
		Name := _CHX_Guid(Iid)
		if !IsObject(Kin) || !Kin.Has(Name)
			return 0x80004002 << 32 >> 32
		Kin[Name].refs += 1
		NumPut("Ptr", Kin[Name].memory.Ptr, Out)
		return 0
	}
	Known := Map(0, Query, 1, (*) => One.refs += 1, 2, (*) => One.refs -= 1)
	loop 16 {
		Slot := A_Index - 1
		Answer := Methods.Has(Slot) ? Methods[Slot] : Known.Has(Slot) ? Known[Slot] : (*) => Refused
		Callback := CallbackCreate(Answer, , 4)
		World.callbacks.Push(Callback)
		NumPut("Ptr", Callback, One.table, Slot * A_PtrSize)
	}
	NumPut("Ptr", One.table.Ptr, One.memory)
	World.objects.Push(One)
	return One
}

; Hands One over, held once more.
_CHX_Hand(World, Out, One) => (One.refs += 1, _CHX_Give(World, Out, One.memory.Ptr))

; An operation whose result Give hands over.
_CHX_Operation(World, Name, Give) {
	State(This, Out, *) {
		World.polls += 1
		return _CHX_Give(World, Out, World.late == Name ? 0 : World.failed == Name ? 3 : 1, "UInt")
	}
	Info := _CHX_Object(World, Map(7, State))
	Result(This, Out, *) => World.empty == Name ? _CHX_Give(World, Out, 0) : Give(Out)
	return _CHX_Object(World, Map(8, Result), Map("{00000036-0000-0000-C000-000000000046}", Info))
}

; The object an application asks for the history.
_CHX_Clipboard(World) {
	Has(This, Format, Out, *) {
		Wanted := _HsTplDesktopHStringText(Format) == "Text" && World.texts[World.entry] != ""
		return _CHX_Give(World, Out, Wanted, "UChar")
	}
	Text := _CHX_Operation(World, "text", (Out) => _CHX_Give(World, Out, _HsTplDesktopHString(World.texts[World.entry])))
	Read(This, Out, *) => World.texts[World.entry] == "" ? 0x80004005 << 32 >> 32 : _CHX_Hand(World, Out, Text)
	View := _CHX_Object(World, Map(10, Has, 12, Read))
	Item := _CHX_Object(World, Map(8, (This, Out, *) => _CHX_Hand(World, Out, View)))
	At(This, Index, Out, *) => (World.entry := Index + 1, _CHX_Hand(World, Out, Item))
	Items := _CHX_Object(World, Map(6, At, 7, (This, Out, *) => _CHX_Give(World, Out, World.texts.Length, "UInt")))
	Result := _CHX_Object(World, Map(6, (This, Out, *) => _CHX_Give(World, Out, 0, "Int"), 7, (This, Out, *) => _CHX_Hand(World, Out, Items)))
	History := _CHX_Operation(World, "history", (Out) => _CHX_Hand(World, Out, Result))
	return _CHX_Object(World, Map(6, (This, Out, *) => _CHX_Hand(World, Out, History), 10, (This, Out, *) => _CHX_Give(World, Out, 1, "UChar")))
}

; Reads entry Index of World; Fakes: more answers of Windows. The answer as text.
_CHX_Read(World, Index := 1, Deadline := TEST_NATIVE_SETTLE_TIMEOUT_MS, Fakes := 0) {
	Clipboard := _CHX_Clipboard(World)
	Factory(ClassName, Iid, Out, *) {
		AssertExact("Windows.ApplicationModel.DataTransfer.Clipboard", _HsTplDesktopHStringText(ClassName), "the clipboard")
		AssertExact("{D2AC1B6A-D29F-554B-B303-F0452345FE02}", _CHX_Guid(Iid), "with its history")
		return _CHX_Hand(World, Out, Clipboard)
	}
	Asked := CallbackCreate(Factory, , 4)
	World.callbacks.Push(Asked)
	Answers := Map("combase\RoGetActivationFactory", (Args*) => DllCall(Asked, Args*))
	if IsObject(Fakes)
		for Name, Fake in Fakes
			Answers[Name] := Fake
	try {
		Answer := _TDK_Text(_TDK_WithWindows(Answers, () => HsTplDesktopClipboardHistory(Index, A_TickCount + Deadline, 7)))
		Held := 0
		for One in World.objects
			Held += One.refs
		AssertEqual(0, Held, "nothing of Windows stays held after « " . Answer . " »")
	} finally {
		for Callback in World.callbacks
			CallbackFree(Callback)
		World.callbacks := []
	}
	return Answer
}





; ==================================
; ==================================
; ======= 2/ What it answers =======
; ==================================
; ==================================

_CHX_Entries() {
	Texts := ["now", "été ★ 1", "two"]
	World := _CHX_World(Texts)
	AssertExact("value=été ★ 1", _CHX_Read(World), "the entry before the current one")
	AssertExact("", World.dirty, "whatever Windows fills was empty before")
	AssertExact("value=two", _CHX_Read(_CHX_World(Texts), 2))
	AssertExact("reason=not_found", _CHX_Read(_CHX_World(Texts), 3))
	AssertExact("value=", _CHX_Read(_CHX_World(["now", ""])), "a picture has no text to ask for")
}
Test("clipboard history: an entry is read through the objects of Windows (clipboard-history-objects)", _CHX_Entries)

_CHX_Refusals() {
	for Name in ["history", "text"] {
		AssertExact("reason=unavailable", _CHX_Read(_CHX_World(["now", "one"], { failed: Name })), Name . " fails")
		AssertExact("reason=cancelled", _CHX_Read(_CHX_World(["now", "one"], { late: Name }), , 0), Name . " comes too late")
	}
	AssertExact("reason=unavailable", _CHX_Read(_CHX_World(["now", "one"], { empty: "history" })), "an operation without a result")
	AssertExact("value=", _CHX_Read(_CHX_World(["now", "one"], { empty: "text" })), "an empty text has no handle")
	Refuse(*) {
		throw OSError(126)
	}
	AssertExact("reason=unavailable", _CHX_Read(_CHX_World(["now"]), , , Map("combase\WindowsCreateString", Refuse)), "a Windows without these objects")
}
Test("clipboard history: a history that fails or is late says so (clipboard-history-objects)", _CHX_Refusals)

_CHX_Pauses() {
	Slept := []
	World := _CHX_World(["now", "one"], { late: "history" })
	Pause(Ms) {
		Slept.Push(Ms)
		if (Slept.Length == 3)
			World.late := ""
	}
	AssertExact("value=one", _HUI_With([[Sleep, Pause]], () => _CHX_Read(World)))
	AssertExact("7|7|7", _HUI_Join(Slept), "the keys come in between two looks")
	; At the deadline itself there is no other look.
	Slept := [], Looks := 0
	loop 40 {
		World := _CHX_World(["now", "one"], { late: "history" })
		_HUI_With([[Sleep, (Ms) => Slept.Push(Ms)]], Late)
		Looks += World.polls
	}
	Late() => AssertExact("cancelled", _CHX_Now(World))
	AssertEqual("40|0", Looks . "|" . Slept.Length, "one look, then the answer")
	AssertExact("unavailable", _CHX_Now(_CHX_World(["now"], { failed: "history" })), "one that fails is never waited for")
}

; What the history of World says when its deadline is now.
_CHX_Now(World) {
	Operation := _CHX_Operation(World, "history", (Out) => 0)
	try return _HsTplDesktopFinish(Operation.memory.Ptr, A_TickCount, 7, &Result)
	finally {
		for Callback in World.callbacks
			CallbackFree(Callback)
	}
}
Test("clipboard history: it is looked at now and then, until the deadline (clipboard-history-objects)", _CHX_Pauses)

_CHX_Strings() {
	for Text in ["", "a", "été ★", "one`ntwo", "𝄞"] {
		Handle := _HsTplDesktopHString(Text)
		try AssertExact(Text, _HsTplDesktopHStringText(Handle), "Windows gives it back whole")
		finally DllCall("combase\WindowsDeleteString", "Ptr", Handle)
		AssertEqual(Text == "", Handle == 0, "the empty text has no handle")
	}
	Handed := ""
	Create(_Text, Text, _Units, Units, _Out, Out, *) {
		Handed .= Units . ":" . %Out% . " "
		return 0
	}
	AssertEqual(0, _TDK_WithWindows(Map("combase\WindowsCreateString", Create), () => _HsTplDesktopHString("abc")))
	AssertExact("3:0 ", Handed, "nothing is held before Windows answers")
}
Test("clipboard history: a text goes to Windows and comes back whole (clipboard-history-objects)", _CHX_Strings)
