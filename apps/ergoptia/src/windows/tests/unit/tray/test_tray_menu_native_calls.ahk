; tests/unit/tray/test_tray_menu_native_calls.ahk

; ==============================================================================
; MODULE: Tray Menu Native Calls
; DESCRIPTION:
; What tray/adapters/menu.ahk asks of Windows about a menu, and what it answers
; when Windows refuses or the menu changes between two calls: each call has the
; signature Windows declares, names the row it is about and lends a buffer as
; large as it says, and a count, a state or a caption that no longer holds is
; refused instead of being handed out.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\support\platform_child.ahk





; ===============================
; ===============================
; ======= 1/ The recorder =======
; ===============================
; ===============================

; The menu functions, their argument types then their return type.
_TMN_Api() {
	static Api := Map("GetMenuItemCount", "ptr int", "GetMenuState", "ptr uint uint uint",
		"GetMenuStringW", "ptr uint ptr int uint int", "GetSubMenu", "ptr int ptr",
		"GetMenuItemID", "ptr int uint", "EndMenu", "int")
	return Api
}

; Every menu call Body makes. Answers is a map of function name to
; Answer(Values, Nth), which may return { Value } to answer instead of Windows.
; @returns {Object} { Lines, Faults } The calls as text, and what their signature lacks.
_TMN_Recorded(Body, Answers := Map()) {
	Told := { Lines: [], Faults: [] }, Counts := Map(), Targets := Map()
	for Name in _TMN_Api()
		Targets[Name] := _MSC_Target("user32", Name)
	_MSC_Recorded(DllCall, Body, Asked)
	return Told
	Asked(Args) {
		for Name, Types in _TMN_Api() {
			if !_MSC_Is(Args, Targets[Name])
				continue
			Values := _TMN_Values(Name, StrSplit(Types, " "), Args, Told)
			Counts[Name] := Counts.Get(Name, 0) + 1
			if !Answers.Has(Name)
				return 0
			Answer := Answers[Name]
			return Answer(Values, Counts[Name])
		}
		return 0
	}
}

; The argument values of one call, which is told as text.
_TMN_Values(Name, Types, Args, Told) {
	Values := [], Text := Name
	if Args.Length != 2 * Types.Length
		Told.Faults.Push(Name . " takes " . (Types.Length - 1) . " arguments and says what it returns")
	for Type in Types {
		Returned := A_Index == Types.Length
		if !(Args.Has(2 * A_Index) && StrLower(Args[2 * A_Index]) == Type)
			Told.Faults.Push(Name . (Returned ? " returns" : " argument " . A_Index . " is") . " a " . Type)
		if !Returned {
			Value := Args[2 * A_Index + 1]
			Values.Push(Value)
			Text .= " " . (Value is Buffer ? "text" : Value)
		}
	}
	if Name == "GetMenuStringW" && Values[3] is Buffer && Values[3].Size < 2 * Values[4]
		Told.Faults.Push("Windows may write " . Values[4] . " characters in " . Values[3].Size . " bytes")
	Told.Lines.Push(Text)
	return Values
}

; The lines of a list, one after the other.
_TMN_Joined(Lines) {
	Text := ""
	for Line in Lines
		Text .= (A_Index > 1 ? " | " : "") . Line
	return Text
}





; =====================================
; =====================================
; ======= 2/ What is asked for ========
; =====================================
; =====================================

_TMN_EachReadAsksItsRow() {
	P := _TMA_Probe()
	H := P.Parent.Handle
	Label := "GetMenuStringW " . H . " "
	Caption := (At, Length) => Label . At . " 0 0 1024 | " . Label . At . " text " . (Length + 1) . " 1024"
	for Read in [[() => TrayMenuItemCount(P.Parent), "GetMenuItemCount " . H],
			[() => TrayMenuHandleItemCount(H), "GetMenuItemCount " . H],
			[() => TrayMenuHandleItemState(H, 2), "GetMenuState " . H . " 2 1024"],
			[() => TrayMenuHandleItemText(H, 0), Caption(0, 5)],
			[() => TrayMenuHandleItemText(H, 1), Label . "1 0 0 1024"],
			[() => TrayMenuSubmenuHandle(H, 2), "GetSubMenu " . H . " 2"],
			[() => TrayMenuHandleItemId(H, 1), "GetMenuItemID " . H . " 1"],
			[() => TrayMenuHandleItemCaption(H, 2), Caption(2, 3)],
			[() => TrayMenuHandleItemCaption(H, 1), Label . "1 0 0 1024"],
			[() => TrayMenuIsSeparatorAt(P.Parent, 1), "GetMenuState " . H . " 1 1024"],
			[() => TrayMenuItemCaption(P.Parent, 2), "GetMenuItemCount " . H . " | " . Caption(2, 3)],
			[TrayMenuCancelNavigation, "EndMenu"]] {
		Told := _TMN_Recorded(Read[1])
		AssertEqual("", _TMN_Joined(Told.Faults), "read " . A_Index . " keeps Windows' own signatures")
		AssertEqual(Read[2], _TMN_Joined(Told.Lines), "read " . A_Index)
	}
}
Test("tray menu native calls: each read asks Windows about its own row (menu-native-calls)", _TMN_EachReadAsksItsRow)





; ==================================
; ==================================
; ======= 3/ Refused answers =======
; ==================================
; ==================================

; What Body answers, or the error it raises, with these answers of Windows.
_TMN_With(Answers, Body) {
	Result := { Value: "", Err: 0 }
	_TMN_Recorded(Run, Answers)
	return Result
	Run() {
		try Result.Value := Body()
		catch Any as Raised
			Result.Err := Raised
	}
}

; A row removed between the two reads: Windows answers 0 and writes nothing.
_TMN_AnUnwrittenCaptionIsEmpty() {
	P := _TMA_Probe()
	H := P.Parent.Handle
	Gone := (*) => { Value: 0 }
	Second := Map("GetMenuStringW", (Values, Nth) => Nth == 2 ? { Value: 0 } : 0)
	AssertEqual("", _TMN_With(Second, () => TrayMenuHandleItemCaption(H, 0)).Value)
	AssertEqual("", _TMN_With(Map("GetMenuStringW", Gone), () => TrayMenuItemCaption(P.Parent, 0)).Value)
}
Test("tray menu native calls: a caption Windows did not write is empty (menu-native-calls)",
	_TMN_AnUnwrittenCaptionIsEmpty)

_TMN_OtherReadsSayTheRefusal() {
	P := _TMA_Probe()
	Result := _TMN_With(Map("GetMenuStringW", (Values, Nth) => Nth == 2 ? { Value: 4 } : 0),
		() => TrayMenuItemCaption(P.Parent, 0))
	AssertTrue(Result.Err is Error, "a caption that changed while it was read is refused")
	AssertEqual("Native menu caption changed while reading", Result.Err.Message)
	for Answered, Expected in Map(0, false, 1, true) {
		Result := _TMN_With(Map("EndMenu", ((Value, *) => { Value: Value }).Bind(Answered)), TrayMenuCancelNavigation)
		AssertEqual(Expected, Result.Value, "canceling the navigation answers what Windows did")
	}
}
Test("tray menu native calls: a changed caption and a cancel say so (menu-native-calls)",
	_TMN_OtherReadsSayTheRefusal)





; ===================================
; ===================================
; ======= 4/ Loading and rows =======
; ===================================
; ===================================

Test("tray menu native calls: the adapter does not load over an altered DllCall (menu-native-calls)",
	() => PlatformChildExpect("tray_menu_intrinsics.ahk", "altered",
		"Error The native menu adapter could not retain its intrinsic cohort"))

_TMN_AnAddedCommandIsTheDispatchers() {
	_DPR_Isolated(_Body)
	_Body() {
		global _MenuDispatchCallbacks
		M := TrayMenuNew()
		TrayMenuAddCommand(M, "a command", _DPR_Nothing)
		AssertEqual(1, TrayMenuItemCount(M))
		AssertEqual("a command", TrayMenuItemCaption(M, 0))
		Id := TrayMenuHandleItemId(M.Handle, 0)
		AssertTrue(_MenuDispatchCallbacks.Has(Id), "the dispatcher owns the click")
		AssertTrue(_MenuDispatchCallbacks[Id] == _DPR_Nothing, "and runs the command given")
	}
}
Test("tray menu native calls: a command row is registered with the dispatcher (menu-native-calls)",
	_TMN_AnAddedCommandIsTheDispatchers)
