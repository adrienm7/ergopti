; tests/unit/platform/input/test_key_state_layout_calls.ahk

; ==============================================================================
; MODULE: KeyState layout probes over a described keyboard
; DESCRIPTION:
; What each layout probe asks Windows and what it makes of the answer, on
; keyboards the test describes: a level that types nothing, a dead key, a
; control character, an AltGr on its own key. The native functions are stood in
; for, so the answers do not depend on the keyboard of the machine.
; ==============================================================================

#Requires AutoHotkey v2.0



; One native argument as text: a buffer is its size and its bytes that are not 0,
; a variable its value behind « & ».
_KSLC_Shown(Value) {
	if Value is VarRef
		return "&" . %Value%
	if !(Value is Buffer)
		return Value
	Text := "buf" . Value.Size
	loop Value.Size
		if (Byte := NumGet(Value, A_Index - 1, "UChar"))
			Text .= "," . (A_Index - 1) . "=" . Byte
	return Text
}

; The name of a native function: AutoHotkey hands over the address of one it knew
; at load. "" for a function no test describes.
_KSLC_NameOf(Target) {
	static Names := 0
	if !IsObject(Names) {
		Names := Map()
		for Module, List in Map("user32", ["GetAsyncKeyState", "GetClassNameW", "GetForegroundWindow", "GetGUIThreadInfo",
				"GetKeyboardLayout", "GetKeyboardLayoutList", "GetQueueStatus", "GetWindowTextW", "GetWindowThreadProcessId",
				"KillTimer", "MapVirtualKeyExW", "PeekMessageW", "SendMessageTimeoutW", "SetTimer", "SetWinEventHook",
				"SystemParametersInfoW", "ToUnicodeEx", "VkKeyScanExW"],
				"kernel32", ["CloseHandle", "GetCurrentThreadId", "GetLastError", "GlobalMemoryStatusEx", "OpenProcess",
				"QueryFullProcessImageNameW", "SetLastError", "WaitForSingleObject"]) {
			Handle := DllCall("GetModuleHandleW", "Str", Module, "Ptr")
			for Name in List
				Names[DllCall("GetProcAddress", "Ptr", Handle, "AStr", Name, "Ptr")] := Name
		}
	}
	return Names.Get(Target, "")
}

; Runs Body over a described Windows: Answer(Name, Args) gives the answer of each
; function _KSLC_NameOf knows; the others, as the logger's own calls, go through.
; @returns {Map} "calls" (each as « Name(arguments) »), "answer" and "log".
_KSLC_Over(Answer, Body) {
	Calls := [], Result := ["unset"], Known := _KSLC_NameOf, Real := Func.Prototype.Call
	Known(0) ; Its table is read before the native calls are stood in for.
	Native(Self, Target, Args*) {
		if !(Name := Known(Target))
			return Real(DllCall, Target, Args*)
		Text := ""
		for Value in Args
			Text .= (A_Index == 1 ? "" : " ") . _KSLC_Shown(Value)
		Calls.Push(Name . "(" . Text . ")")
		return Answer.Call(Name, Args)
	}
	Run() {
		Result[1] := _TSCR_With([[DllCall, Native]], Body)
	}
	Text := _INTS_LogOf(Run)
	return Map("calls", Calls, "answer", Result[1], "log", Text)
}

_KSLC_Fails(*) {
	throw Error("no keyboard")
}

; A ToUnicodeEx that types Text and answers Count, in the buffer Windows is given.
_KSLC_Types(Args, Text, Count) {
	StrPut(Text, Args[8], "UTF-16")
	return Count
}

_KSLC_ActiveLayout() {
	Default(Name, Args) {
		if (Name == "SystemParametersInfoW")
			NumPut("Ptr", 0x77, Args[6])
		return Name == "GetCurrentThreadId" ? 9 : 0
	}
	Done := _KSLC_Over(Default, () => KS_ResolveKeyboardLayout())
	AssertEqual(0x77, Done["answer"], "the language of the session is the last answer")
	Last := Done["calls"].Length
	AssertEqual("SystemParametersInfoW(UInt 89 UInt 0 Ptr buf8 UInt 0)", Done["calls"][Last])
	AssertEqual("GetKeyboardLayout(UInt 9 Ptr)", Done["calls"][Last - 1], "after the one of this thread")
	AssertEqual("", Done["log"])
	Done := _KSLC_Over(_KSLC_Fails, () => KS_ResolveKeyboardLayout((*) => 0))
	AssertEqual(0, Done["answer"])
	AssertContains(Done["log"], "[ERROR] [KeyState] KS_ResolveKeyboardLayout failed: no keyboard.")
}
Test("key state layouts: the active layout has three sources (key-state-layout-calls)", _KSLC_ActiveLayout)

_KSLC_AltGrProbe() {
	; [scan code of right Alt, key of the AltGr position, valid, Kana]
	for Row in [[0x38, 0xA5, 1, 0], [0, 0xDF, 1, 1], [0, 0, 0, 0], [0x38, 0, 1, 0]] {
		Answers := Row
		Probe := _KSLC_Over((Name, Args) => Args[4] == 4 ? Answers[1] : Answers[2], KS_ProbeAltGrLayout.Bind(1, 0, (Hkl) => Hkl + 1))
		Found := Probe["answer"]
		AssertEqual("MapVirtualKeyExW(UInt 165 UInt 4 Ptr 1 UInt)", Probe["calls"][1])
		AssertEqual("MapVirtualKeyExW(UInt 57400 UInt 3 Ptr 1 UInt)", Probe["calls"][2])
		AssertEqual(1, Found["hkl"])
		AssertEqual(Row[1], Found["rmenu_sc"])
		AssertEqual(Row[2], Found["altgr_vk"])
		AssertEqual(Row[3], Found["valid"], "row " . A_Index)
		AssertEqual(Row[4], Found["kana"], "row " . A_Index)
		AssertEqual(2, Found["altgr_level"], "the reader the caller gives is asked")
	}
	Done := _KSLC_Over(_KSLC_Fails, () => KS_ProbeAltGrLayout(1, (*) => 5, (*) => true))
	AssertEqual(5, Done["answer"]["altgr_vk"], "so is its map")
	Done := _TSCR_With([[KS_LayoutHasAltGrLevel, (Self, Hkl) => Hkl + 2]], () => KS_ProbeAltGrLayout(1, (*) => 5))
	AssertEqual(3, Done["altgr_level"], "without a reader every key is asked")
	Raised := 0
	Asks() {
		try KS_ProbeAltGrLayout(0)
		catch ValueError as Err
			Raised := Err
	}
	Asks()
	AssertEqual("KS_ProbeAltGrLayout", Raised.What, "the refusal names what was asked")
}
Test("key state layouts: the AltGr key is asked both ways (key-state-layout-calls)", _KSLC_AltGrProbe)

_KSLC_AltGrLevel() {
	Asked := []
	; A key with no scan code (0x31) is not asked what it types.
	Silent(Name, Args) {
		if (Name == "MapVirtualKeyExW")
			return Args[2] == 0x31 ? 0 : 7
		Asked.Push(Args[2])
		return 0
	}
	Done := _KSLC_Over(Silent, () => KS_LayoutHasAltGrLevel(1))
	AssertEqual(false, Done["answer"], "no key types with Ctrl and Alt")
	Expected := []
	for Range in [[0x30, 0x30], [0x32, 0x39], [0x41, 0x5A], [0xBA, 0xC0], [0xDB, 0xDF], [0xE2, 0xE2]]
		loop Range[2] - Range[1] + 1
			Expected.Push(Range[1] + A_Index - 1)
	AssertEqual(Expected.Length, Asked.Length, "every key that can type is asked once")
	for Index, Vk in Expected
		AssertEqual(Vk, Asked[Index])
	AssertEqual("MapVirtualKeyExW(UInt 48 UInt 0 Ptr 1 UInt)", Done["calls"][1])
	AssertEqual("ToUnicodeEx(UInt 48 UInt 7 Ptr buf256,17=128,18=128,162=128,165=128 Ptr buf32 Int 8 UInt 4 Ptr 1 Int)",
		Done["calls"][2], "Ctrl and Alt are down on both sides Windows reads")
	for Count in [1, -1] {
		Answer := Count
		Done := _KSLC_Over((Name, Args) => Name == "ToUnicodeEx" ? Answer : 7, () => KS_LayoutHasAltGrLevel(1))
		AssertEqual(true, Done["answer"], "a character or a dead key is an AltGr level")
		AssertEqual(2, Done["calls"].Length, "one is enough")
	}
}
Test("key state layouts: an AltGr level is any key that types with it (key-state-layout-calls)", _KSLC_AltGrLevel)

; [Kana, level] -> the AltGr questions the keys ask.
_KSLC_AltGrAnswers() {
	global _ALTGR_KANA_FIXUP, _ALTGR_LAYOUT_PROBE
	SavedKana := _ALTGR_KANA_FIXUP, SavedProbe := _ALTGR_LAYOUT_PROBE
	try {
		; [Kana, level, brings a left Ctrl, is an AltGr, key name, key sent]
		for Row in [[false, false, 0, 0, "RAlt", "RAlt"], [false, true, 1, 1, "RAlt", "RAlt"],
				[true, false, 0, 1, "SC138", "vkDF"], [true, true, 0, 1, "SC138", "vkDF"]] {
			_ALTGR_KANA_FIXUP := Row[1], _ALTGR_LAYOUT_PROBE := Map("altgr_level", Row[2], "altgr_vk", 0xDF)
			AssertEqual(Row[3], KS_AltGrAddsFakeLCtrl(), "row " . A_Index)
			AssertEqual(Row[4], KS_LayoutHasAltGr(), "row " . A_Index)
			AssertEqual(Row[5], KS_AltGrKeyName(), "row " . A_Index)
			AssertEqual(Row[6], KS_AltGrSendKey(), "row " . A_Index)
			AssertEqual(0x138, KS_AltGrScanCode(), "row " . A_Index)
		}
		_ALTGR_LAYOUT_PROBE["altgr_vk"] := 0
		AssertEqual("", KS_AltGrSendKey(), "a key nobody could name is not sent")
	} finally
		_ALTGR_KANA_FIXUP := SavedKana, _ALTGR_LAYOUT_PROBE := SavedProbe
	for Name in ["LAlt", "RAlt", "LWin", "RWin"]
		AssertEqual(true, KS_IsMenuModifier(Name), Name)
	for Name in ["LCtrl", "LShift", "", "SC138"]
		AssertEqual(false, KS_IsMenuModifier(Name), Name)
}
Test("key state layouts: the layout says what its AltGr is (key-state-layout-calls)", _KSLC_AltGrAnswers)

_KSLC_FindsACharacter() {
	; Key 2 is unmapped, 3 types nothing, 4 is the dead key ^, 5 types ő, 6 types ő too.
	Keyboard(Name, Args) {
		if (Name == "MapVirtualKeyExW")
			return Args[2] == 2 ? 0 : Args[2] + 0x40
		switch Args[4] {
			case 4: return _KSLC_Types(Args, "^", -1)
			case 5, 6: return _KSLC_Types(Args, "ő", 1)
			default: return 0
		}
	}
	Done := _KSLC_Over(Keyboard, () => KS_ScanScancodeForChar(1, "ő"))
	AssertEqual(5, Done["answer"]["scan"])
	AssertEqual(0x45, Done["answer"]["vk"])
	AssertEqual("MapVirtualKeyExW(UInt 1 UInt 3 Ptr 1 UInt)", Done["calls"][1])
	AssertEqual("ToUnicodeEx(UInt 65 UInt 1 Ptr buf256 Ptr buf10 Int 4 UInt 4 Ptr 1 Int)", Done["calls"][2])
	AssertEqual(9, Done["calls"].Length, "the unmapped key is not asked, and the first match ends it")
	Done := _KSLC_Over(Keyboard, () => KS_ScanScancodeForChar(1, "^"))
	AssertEqual(0, Done["answer"]["scan"], "a dead key does not type its accent")
	Mapped := 0
	for Call in Done["calls"]
		Mapped += InStr(Call, "MapVirtualKeyExW") == 1
	AssertEqual(127, Mapped, "every base key is asked")
	AssertEqual(0, _KSLC_Over(Keyboard, () => KS_ScanScancodeForChar(1, ""))["answer"]["scan"],
		"a key that types nothing is no match for nothing")
	; A virtual key 1 is a key like any other.
	One(Name, Args) {
		return Name == "MapVirtualKeyExW" ? 1 : _KSLC_Types(Args, "x", 1)
	}
	AssertEqual(1, _KSLC_Over(One, () => KS_ScanScancodeForChar(1, "x"))["answer"]["scan"])
	Done := _KSLC_Over(_KSLC_Fails, () => KS_ScanScancodeForChar(1, "x"))
	AssertEqual(0, Done["answer"]["scan"])
	AssertEqual(0, Done["answer"]["vk"])
	AssertContains(Done["log"], "[ERROR] [KeyState] KS_ScanScancodeForChar failed: no keyboard.")
}
Test("key state layouts: the first key that types a character is found (key-state-layout-calls)", _KSLC_FindsACharacter)

_KSLC_ShiftedDigits() {
	; [VkKeyScanExW's answer, whether the digit needs Shift]
	for Row in [[-1, false], [0x0031, false], [0x0131, true], [0x0231, false], [0x0331, true]] {
		Answer := Row[1]
		Done := _KSLC_Over((*) => Answer, () => KS_LayoutDigitsAreShifted(1))
		AssertEqual(Row[2], Done["answer"], "answer " . Row[1])
		AssertEqual("VkKeyScanExW(UShort 49 Ptr 1 Short)", Done["calls"][1])
	}
	Done := _KSLC_Over((*) => 0x0131, () => KS_LayoutDigitsAreShifted(0))
	AssertEqual(false, Done["answer"], "no layout, no answer")
	AssertEqual(0, Done["calls"].Length)
}
Test("key state layouts: the digits need Shift on some layouts (key-state-layout-calls)", _KSLC_ShiftedDigits)

_KSLC_DigitRow() {
	; The keys 1 to 0: the space is a character, a control character and none are not.
	Plain(Name, Args) {
		switch Args[2] {
			case 0x31: return 0x20
			case 0x32: return 0x1F
			case 0x33: return 0
			case 0x34: return 0x10041
			default: return Args[2]
		}
	}
	Done := _KSLC_Over(Plain, () => KS_LayoutDigitRowSymbols(1))
	Text := ""
	for Sc, Symbol in Done["answer"]
		Text .= Sc . "<" . Symbol . ">"
	AssertEqual("2< >5<A>6<5>7<6>8<7>9<8>10<9>11<0>", Text)
	AssertEqual("MapVirtualKeyExW(UInt 49 UInt 2 Ptr 1 UInt)", Done["calls"][1])
	Done := _KSLC_Over(Plain, () => KS_LayoutDigitRowSymbols(0))
	AssertEqual("Map", Type(Done["answer"]))
	AssertEqual(0, Done["answer"].Count + Done["calls"].Length)
}
Test("key state layouts: the digit row types these symbols (key-state-layout-calls)", _KSLC_DigitRow)

; With Shift: 1 types « ! », 2 two characters, 3 nothing, 4 is a dead key, 7 one that answers -2, the others « é ».
_KSLC_Shifted(Name, Args) {
	if (Name == "MapVirtualKeyExW")
		return Args[4] == 3 ? (Args[2] == 9 ? 0 : 0x2F + Args[2]) : (Args[2] == 0x31 ? 0x20 : Args[2] == 0x32 ? 0x1F : 0x41)
	switch Args[4] {
		case 2: return _KSLC_Types(Args, "!z", 1)
		case 3: return _KSLC_Types(Args, "éé", 2)
		case 4: return _KSLC_Types(Args, "zz", 0)
		case 5: return _KSLC_Types(Args, "ˇz", -1)
		case 6: return _KSLC_Types(Args, " ", 1)
		case 7: return _KSLC_Types(Args, Chr(0x1F), 1)
		case 8: return _KSLC_Types(Args, "ˇz", -2)
		default: return _KSLC_Types(Args, "é", 1)
	}
}

_KSLC_ShiftedDigitRow() {
	Done := _KSLC_Over(_KSLC_Shifted, () => KS_LayoutDigitRowShiftedSymbols(1))
	Row := Done["answer"]
	AssertEqual("!", Row[2])
	AssertEqual("éé", Row[3])
	AssertFalse(Row.Has(4), "a key that types nothing is left out")
	AssertEqual("ˇ", Row[5], "a dead key shows its accent")
	AssertEqual("ˇ", Row[8], "any negative count is a dead key")
	AssertEqual("é", Row[11])
	AssertEqual(9, Row.Count)
	; The keys 1 to 9 then 0, from the scan code 2.
	for Index, Vk in [0x31, 0x32, 0x33, 0x34, 0x35, 0x36, 0x37, 0x38, 0x39, 0x30]
		AssertContains(Done["calls"][Index], "ToUnicodeEx(UInt " . Vk . " UInt " . (Index + 1) . " ", "digit key " . Index)
	AssertEqual("ToUnicodeEx(UInt 49 UInt 2 Ptr buf256,16=128,160=128 Ptr buf32 Int 16 UInt 4 Ptr 1 Int)", Done["calls"][1],
		"Shift is down, on its left side")
	Done := _KSLC_Over(_KSLC_Shifted, () => KS_LayoutDigitRowShiftedSymbols(0))
	AssertEqual("Map", Type(Done["answer"]))
	AssertEqual(0, Done["answer"].Count + Done["calls"].Length)
}
Test("key state layouts: Shift changes what the digit row types (key-state-layout-calls)", _KSLC_ShiftedDigitRow)

_KSLC_BothLevels() {
	Done := _KSLC_Over(_KSLC_Shifted, () => KS_LayoutKeyLevels(1, [2, 3, 4, 5, 6, 7, 8, 9]))
	Levels := Done["answer"]
	; [key, plain, with Shift]
	for Row in [[2, " ", "!"], [3, "", "éé"], [4, "A", ""], [5, "A", "ˇ"], [6, "A", " "], [7, "A", ""], [8, "A", "ˇ"], [9, "", ""]] {
		AssertEqual(Row[2], Levels[Row[1]]["plain"], "key " . Row[1])
		AssertEqual(Row[3], Levels[Row[1]]["shift"], "key " . Row[1])
	}
	AssertEqual("MapVirtualKeyExW(UInt 2 UInt 3 Ptr 1 UInt)", Done["calls"][1])
	AssertEqual("MapVirtualKeyExW(UInt 49 UInt 2 Ptr 1 UInt)", Done["calls"][2])
	AssertEqual("ToUnicodeEx(UInt 49 UInt 2 Ptr buf256,16=128,160=128 Ptr buf32 Int 16 UInt 4 Ptr 1 Int)", Done["calls"][3])
	AssertEqual(22, Done["calls"].Length, "a key without a virtual key is asked nothing more")
	; The virtual key 1 is asked like any other; without a layout nothing is.
	One := (Name, Args) => Name == "ToUnicodeEx" ? 0 : (Args[4] == 3 ? 1 : 0x41)
	AssertEqual("A", _KSLC_Over(One, () => KS_LayoutKeyLevels(1, [2]))["answer"][2]["plain"])
	Done := _KSLC_Over(_KSLC_Shifted, () => KS_LayoutKeyLevels(0, [2]))
	AssertEqual("", Done["answer"][2]["plain"] . Done["answer"][2]["shift"])
	AssertEqual(0, Done["calls"].Length)
}
Test("key state layouts: each key has two levels (key-state-layout-calls)", _KSLC_BothLevels)

_KSLC_OneKey() {
	Done := _KSLC_Over((*) => 0x41, () => KS_ScancodeToVk(30, 1))
	AssertEqual(0x41, Done["answer"])
	AssertEqual("MapVirtualKeyExW(UInt 30 UInt 3 Ptr 1 UInt)", Done["calls"][1])
	Done := _KSLC_Over(_KSLC_Fails, () => KS_ScancodeToVk(30, 1))
	AssertEqual(0, Done["answer"])
	AssertContains(Done["log"], "[ERROR] [KeyState] KS_ScancodeToVk failed: no keyboard.")
	; [Shift, Caps, the keyboard state asked about]
	for Row in [[false, false, "buf256"], [true, false, "buf256,16=128"], [false, true, "buf256,20=1"]] {
		Done := _KSLC_Over((Name, Args) => _KSLC_Types(Args, "ˇz", -1), KS_KeyTextNoStateChange.Bind(65, 30, 1, Row[1], Row[2]))
		AssertEqual("ToUnicodeEx(UInt 65 UInt 30 Ptr " . Row[3] . " Ptr buf32 Int 16 UInt 4 Ptr 1 Int)", Done["calls"][1])
		AssertEqual(-1, Done["answer"].Count)
		AssertEqual("ˇ", Done["answer"].Text, "a dead key gives its accent")
	}
	Done := _KSLC_Over((Name, Args) => _KSLC_Types(Args, "z", 0), () => KS_KeyTextNoStateChange(65, 30, 1))
	AssertEqual("ToUnicodeEx(UInt 65 UInt 30 Ptr buf256 Ptr buf32 Int 16 UInt 4 Ptr 1 Int)", Done["calls"][1],
		"neither Shift nor Caps unless asked")
	AssertEqual("", Done["answer"].Text)
	Done := _KSLC_Over(_KSLC_Fails, () => KS_KeyTextNoStateChange(65, 30, 1))
	AssertEqual(0, Done["answer"].Count)
	AssertEqual("", Done["answer"].Text)
	AssertContains(Done["log"], "[ERROR] [KeyState] KS_KeyTextNoStateChange failed: no keyboard.")
}
Test("key state layouts: one key is read without touching the keyboard (key-state-layout-calls)", _KSLC_OneKey)

_KSLC_Installed() {
	List(Name, Args) {
		if (Args[2] == 0)
			return 2
		NumPut("Ptr", 0x111, "Ptr", 0x222, Args[4])
		return 2
	}
	Done := _KSLC_Over(List, () => KS_InstalledKeyboardLayouts())
	AssertEqual("GetKeyboardLayoutList(Int 0 Ptr 0 Int)", Done["calls"][1])
	AssertEqual("GetKeyboardLayoutList(Int 2 Ptr buf16 Int)", Done["calls"][2])
	AssertEqual(2, Done["answer"].Length)
	AssertEqual(0x111, Done["answer"][1])
	AssertEqual(0x222, Done["answer"][2])
	Done := _KSLC_Over((*) => 0, () => KS_InstalledKeyboardLayouts())
	AssertEqual("Array", Type(Done["answer"]), "a list nobody can read is empty")
	AssertEqual(0, Done["answer"].Length)
	AssertEqual(1, Done["calls"].Length)
	Done := _KSLC_Over(_KSLC_Fails, () => KS_InstalledKeyboardLayouts())
	AssertEqual(0, Done["answer"].Length)
	AssertContains(Done["log"], "[ERROR] [KeyState] KS_InstalledKeyboardLayouts failed: no keyboard.")
}
Test("key state layouts: the installed layouts are listed (key-state-layout-calls)", _KSLC_Installed)

_KSLC_ObservedLevel() {
	Read(Count, Text, *) {
		return {Count: Count, Text: Text}
	}
	Level(Vk := 0x31, Sc := 2, Hkl := 1, Shift := false, Caps := false, Reader := Read.Bind(1, "a")) {
		return KS_NativeKeyLevel(Vk, Sc, Hkl, Shift, Caps, Reader)
	}
	for Row in [[1], [0xFF], [, 1], [, 0x1FF], [, , , true, true]]
		AssertEqual("a", Level(Row*)["Text"], "accepted row " . A_Index)
	Refused := [[0], [0x100], ["49"], [, 0], [, 0x200], [, "2"], [, , , 2], [, , , "1"], [, , , , 2], [, , , , "1"],
		[, , , , , 5], [, , , , , "reader"], [, , , , , (*) => 5], [, , , , , _KSLC_Fails],
		[, , , , , (*) => {Count: 1, Base: {Text: "a"}}], [, , , , , Read.Bind("1", "a")], [, , , , , Read.Bind(1, 5)],
		[, , , , , Read.Bind(0, "a")], [, , , , , Read.Bind(1, "ab")], [, , , , , Read.Bind(1, "")]]
	for Row in Refused {
		Answer := Level(Row*)
		Assert(Answer is Integer && Answer == 0, "refused row " . A_Index)
	}
	; [count, text, kind]
	for Row in [[1, "a", "text"], [-1, "^", "dead"], [0, "", "none"]] {
		Found := Level(, , , , , Read.Bind(Row[1], Row[2]))
		AssertEqual(Row[3], Found["Kind"])
		AssertEqual(Row[1], Found["Count"])
		AssertEqual(Row[2], Found["Text"])
	}
	Done := _KSLC_Over((Name, Args) => _KSLC_Types(Args, "é", 1), () => KS_NativeKeyLevel(65, 30, 1, true, false))
	AssertEqual("é", Done["answer"]["Text"], "without a reader the keyboard is read")
}
Test("key state layouts: an observed level is complete or refused (key-state-layout-calls)", _KSLC_ObservedLevel)

_KSLC_ObservedRow() {
	Read := (Vk, Sc, Hkl, Shift, Caps) => {Count: 1, Text: Shift ? "S" : "p"}
	Asked := []
	Mapper := (Sc, Hkl) => (Asked.Push(Sc), 0x31)
	Found := KS_NativeNumberRowLevels(1, true, Read, Mapper)
	AssertEqual(1, Found["hkl"])
	AssertEqual(true, Found["caps"])
	AssertEqual(10, Found["rows"].Count)
	loop 10 {
		AssertEqual(A_Index + 1, Asked[A_Index], "the row runs from 1 to 0")
		AssertEqual("p", Found["rows"][A_Index + 1]["plain"]["Text"])
		AssertEqual("S", Found["rows"][A_Index + 1]["shift"]["Text"])
	}
	Asked.Length := 0
	for Row in [[0, false], ["1", false], [1, 2], [1, "1"]]
		AssertEqual(0, KS_NativeNumberRowLevels(Row[1], Row[2], Read, Mapper))
	AssertEqual(0, Asked.Length, "a refused request reads no key")
	for Bad in [5, "mapper"]
		AssertEqual(0, KS_NativeNumberRowLevels(1, false, Read, Bad))
	Failed := KS_NativeNumberRowLevels(1, false, Read, _KSLC_Fails)
	Assert(Failed is Integer && Failed == 0)
	Done := _KSLC_Over((Name, Args) => Name == "ToUnicodeEx" ? _KSLC_Types(Args, "é", 1) : 0x31, () => KS_NativeNumberRowLevels(1, false))
	AssertEqual("é", Done["answer"]["rows"][11]["plain"]["Text"], "the real keyboard is read by default")
}
Test("key state layouts: the number row is read whole or refused (key-state-layout-calls)", _KSLC_ObservedRow)
