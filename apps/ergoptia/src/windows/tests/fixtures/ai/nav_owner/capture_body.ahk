; tests/fixtures/ai/nav_owner/capture_body.ahk

; ==============================================================================
; MODULE: Navigation Owner Capture Child
; DESCRIPTION:
; Runs the shipped navigation owner over a number row and a layout that answer
; what no shipped one does, or change while they are read: what the capture of
; each refuses, and which step of a registration notices a change.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\library_standins.ahk
#Include %A_LineFile%\..\layout_standins.ahk





; =============================
; =============================
; ======= 1/ Number row =======
; =============================
; =============================
; Reads the number row, which must be refused.
_LNKC_AssertRow(Message, Label) => _LNLB_Refused(Message, _LLM_NavEventOwnerCaptureDigitSource, Label)

_LNKC_Mode() {
	global _LNLB_Row10
	for Mode in ["", "DIGITS", "Native", "other", 0, Map()] {
		_LNLB_Row10.Mode := _LNKC_Answer.Bind(Mode)
		_LNKC_AssertRow("The direct-digit source mode is invalid.", "mode of type " . Type(Mode))
	}
	Modes := ["native", "symbols"]
	_LNLB_Row10.Mode := () => Modes.RemoveAt(1)
	_LNKC_AssertRow("The direct-digit source changed during capture.", "a choice made while it is read")
	for Mode in ["native", "symbols"] {
		_LNLB_Row10.Mode := _LNKC_Answer.Bind(Mode), _LNLB_Row10.Factory := "unread"
		Cell := _LLM_NavEventOwnerCaptureDigitSource()["source"]
		_LOCH_Equal(Mode . " 0 0", Cell["mode"] . " " . Cell["factory"] . " " . Cell["rows"].Count)
	}
	_LNLB_Row10.Mode := () => "native", _LNLB_Row10.Factory := 0
}
_LNKC_Answer(Value) => Value
_LOCH_Case("mode", _LNKC_Mode)

_LNKC_Binding(Factory, Scan) {
	return Map("source", Factory, "scan", Scan, "digit", Mod(Scan - 1, 10) . "", "down", _LNKC_Answer.Bind(1),
		"up", _LNKC_Answer.Bind(0), "criterion", "row", "input_level", 2, "metadata_only", 1)
}

_LNKC_Rows() {
	global _LNLB_Row10
	_LNLB_Row10.Mode := () => "digits"
	for Factory in [1, "0", _LNKC_Answer, Map()] {
		_LNLB_Row10.Factory := Factory
		_LNKC_AssertRow("The direct-digit source factory is invalid.", "factory of type " . Type(Factory))
	}
	Kept := Map(), Changed := 2, Change := 0
	_LNLB_Row10.Factory := _LNKC_Answer.Bind(1), _LNLB_Row10.Bind := Bind
	for Row in [["source", 0], ["scan", 3], ["scan", "2"], ["digit", 1], ["digit", ""], ["digit", "12"], ["digit", "a"],
			["down", 0], ["down", _LNKC_Answer], ["up", 0], ["up", _LNKC_Answer], ["criterion", 0], ["criterion", ""],
			["input_level", 1], ["input_level", 3], ["input_level", "2"], ["metadata_only", 0], ["metadata_only", "1"], ["more", 1]] {
		Change := Row, Kept := Map()
		_LNKC_AssertRow("The original direct-digit binding was not captured completely.", Row[1] . " of type " . Type(Row[2]))
	}
	Change := ["digit", "x"], Changed := 11, Kept := Map()
	_LNKC_AssertRow("The original direct-digit binding was not captured completely.", "the last key")
	Change := 0, Kept := Map()
	Issued := _LLM_NavEventOwnerCaptureDigitSource()
	_LOCH_Equal(10, Issued["source"]["rows"].Count, "ten keys are bound")
	_LOCH_Equal(1, Issued["current"].Call())
	Kept[11]["criterion"] := "changed"
	_LOCH_Equal(0, Issued["current"].Call(), "a changed binding")
	Kept[11]["criterion"] := "row"
	_LOCH_Equal(1, Issued["current"].Call())
	Kept[2]["criterion"] := "changed"
	_LOCH_Equal(0, Issued["current"].Call(), "a changed first binding")
	Kept[2]["criterion"] := "row"
	; What a second reading answers, or does, counts as much as what was captured.
	for Name, Late in Map("another binding", (Row) => (Row := Row.Clone(), Row["digit"] := "9", Row),
			"a replaced function", (Row) => (_LLM_NavEventOwnerTerminalRegistrationPlainMap.DefineProp("Call", {Call: (*) => 1}), Row),
			"a changed cell", (Row) => (Issued["source"]["mode"] := "native", Row),
			"an added row", (Row) => (Issued["source"]["rows"][99] := Row, Row)) {
		_LNLB_Row10.Bind := _LNKC_Late.Bind(Bind, Late)
		_LOCH_Equal(0, Issued["current"].Call(), Name . " at the last key")
		Object.Prototype.DeleteProp.Call(_LLM_NavEventOwnerTerminalRegistrationPlainMap, "Call")
		_LNLB_Row10.Bind := Bind, Issued["source"]["mode"] := "digits"
		if Issued["source"]["rows"].Has(99)
			Issued["source"]["rows"].Delete(99)
		_LOCH_Equal(1, Issued["current"].Call(), "after " . Name)
	}
	; The captured rows count by themselves, whatever the number row still answers.
	Clean := Map()
	for Scan, Row in Kept
		Clean[Scan] := Row.Clone()
	_LNLB_Row10.Bind := (Factory, Scan) => Clean[Scan]
	_LOCH_Equal(1, Issued["current"].Call(), "equal rows")
	Issued["source"]["rows"][2]["criterion"] := "changed"
	_LOCH_Equal(0, Issued["current"].Call(), "a changed captured row")
	Issued["source"]["rows"][2]["criterion"] := "row", _LNLB_Row10.Bind := Bind
	_LNLB_Row10.Factory := _LNKC_Answer.Bind(1)
	_LOCH_Equal(0, Issued["current"].Call(), "another factory")
	_LNLB_Row10 := {Mode: () => "native", Factory: 0, Bind: (*) => 0}
	Bind(Factory, Scan) {
		if !Kept.Has(Scan) {
			Kept[Scan] := _LNKC_Binding(Factory, Scan)
			if IsObject(Change) && Scan == Changed
				Kept[Scan][Change[1]] := Change[2]
		}
		return Kept[Scan]
	}
}
_LNKC_Late(Bind, Late, Factory, Scan) => Scan == 11 ? Late.Call(Bind(Factory, Scan)) : Bind(Factory, Scan)
_LOCH_Case("rows", _LNKC_Rows)





; ===========================
; ===========================
; ======= 2/ Issuance =======
; ===========================
; ===========================
_LNKC_Issuance() {
	global _LLM_NavEventOwnerRuntimeEpoch
	Refuse := (Message, Label := "a frame") => _LNLB_Refused(Message, () => _LNLB_InOpen((*) => 0), Label)
	for Target in [KeylayoutEmulation_CaptureCanonicalSource, _KLE_CanonicalSourceOwner]
		_LNLB_Replaced(Target, () => Refuse("The original canonical source capture owner was withdrawn."))
	for Epoch in [-1, "0"]
		_LNLB_With(&_LLM_NavEventOwnerRuntimeEpoch, Epoch, () => Refuse("The original registration capture is invalid."))
	_LNLB_Layout.Current := false
	Refuse("The original canonical source changed during frame issuance.")
	_LNLB_Layout.Current := true
	_LNLB_InOpen((*) => 0)
}
_LOCH_Case("issuance", _LNKC_Issuance)





; ==================================
; ==================================
; ======= 3/ Without library =======
; ==================================
; ==================================
; A controlled table answers the calls while no library is issued.
_LNKC_Controlled() {
	global _LLM_NavEventOwnerModule, _LLM_NavEventOwnerExports
	Table := Map()
	for Name in ["ErgoptiNav_RegisterTerminalRoutes", "ErgoptiNav_ListTerminalHeldRecipes", "ErgoptiNav_Stop"]
		Table[Name] := 500 + A_Index, _LNLB.Names[500 + A_Index] := Name
	_LNLB_With(&_LLM_NavEventOwnerModule, 5, () => _LNLB_With(&_LLM_NavEventOwnerExports, Table, Run))
	_LNLB.Names := Map(), _LNLB.Answers := Map()
	Run() {
		_LNLB_InFrame(0, Body)
		_LOCH_Equal("ErgoptiNav_RegisterTerminalRoutes | ErgoptiNav_ListTerminalHeldRecipes", _LOCH_Take())
		_LNLB.Answers["ErgoptiNav_Stop"] := (*) => 3
		_LNLB_InStop((Scope) => (
			_LOCH_Equal(0, Scope["requires_native"].Call(), "a controlled table holds no library row"),
			_LOCH_Equal(3, Scope["native"].Call())))
		_LOCH_Equal("ErgoptiNav_Stop", _LOCH_Take())
	}
	Body(Scope, Frame, Candidate) {
		_LNLB_Registers(-4)
		_LOCH_Equal(-4, _LNLB_Register(Scope, Frame, Candidate))
		_LNLB_Holds(7, 2)
		Reply := Scope["held"].Call(Buffer(512, 0))
		_LOCH_Equal("7 2", Reply["status"] . " " . Reply["count"])
	}
}
_LOCH_Case("controlled", _LNKC_Controlled)

; A frame retained before any library was issued, then one loads.
_LNKC_Early() {
	global _LLM_NavEventOwnerRuntimeEpoch, _LLM_NavEventOwnerTerminalRouteNextLayout
	_LNLB_InOpen((Scope, Frame) => _LNLB_Loader("retain_frame", Frame))
	Accepts := () => _LNLB_InStop((Scope) => (Scope["custom"].Call(), Accepted := Scope["accept"].Call())), Accepted := 0
	Stale := (Body) => _LNLB_With(&_LLM_NavEventOwnerRuntimeEpoch, _LLM_NavEventOwnerRuntimeEpoch + 1, Body)
	Stale(Accepts)
	_LOCH_Equal(1, Accepted, "its own port settles it in any lifetime")
	_LNLB_Loader(), _LOCH_Take()
	Accepts()
	_LOCH_Equal(0, Accepted, "a port no longer answers once a library is issued")
	Refused := () => _LNLB_InStop((Scope) => _LNLB_Refused("The retained native registration lifetime changed.", Scope["native"]))
	Stale(Refused)
	_LNLB_With(&_LLM_NavEventOwnerTerminalRouteNextLayout, 0, Refused)
	_LOCH_Equal("", _LOCH_Take(), "no refused stop reaches the library")
	_LNLB_Stopped()
}
_LOCH_Case("early", _LNKC_Early)

_LNKC_Custody() {
	global _LLM_NavEventOwnerRuntimeEpoch, _LLM_NavEventOwnerTerminalRouteOwner, _LLM_NavEventOwnerTerminalRouteRecipes
	global _LLM_NavEventOwnerTerminalRouteModels, _LLM_NavEventOwnerTerminalRouteGeneration
	global _LLM_NavEventOwnerTerminalRouteNextLayout, _LLM_NavEventOwnerTerminalRouteNextRecipe, _LLM_NavEventOwnerModule
	_LOCH_Equal(1, _LNLB_Refresh(1))
	Refuse := () => _LNLB_Refused("The retained historical native owner was withdrawn.", () => _LNLB_InOpen((*) => 0))
	for Row in [[&_LLM_NavEventOwnerRuntimeEpoch, 9], [&_LLM_NavEventOwnerTerminalRouteOwner, 9],
			[&_LLM_NavEventOwnerTerminalRouteRecipes, Map()],
			[&_LLM_NavEventOwnerTerminalRouteGeneration, 0],
			[&_LLM_NavEventOwnerModule, 78]]
		_LNLB_With(Row[1], Row[2], Refuse)
	Owned := [_LLM_NavEventOwnerTerminalRouteRecipes, _LLM_NavEventOwnerTerminalRouteModels], Kept := []
	for Dictionary in Owned
		Kept.Push(Dictionary.Clone()), Dictionary.Clear()
	_LNLB_With(&_LLM_NavEventOwnerTerminalRouteNextRecipe, 17, Refuse)
	_LNLB_With(&_LLM_NavEventOwnerTerminalRouteNextLayout, 1, Refuse)
	for Index, Copy in Kept
		for Id, Value in Copy
			Owned[Index][Id] := Value
	_LNLB_InOpen((*) => 0)
	_LNLB_Stopped()
	_LOCH_Equal(1, _LNLB_Refresh())
	_LNLB_With(&_LLM_NavEventOwnerTerminalRouteModels, Map(), Refuse)
	_LNLB_Stopped()
}
_LOCH_Case("custody", _LNKC_Custody)





; ========================
; ========================
; ======= 4/ Steps =======
; ========================
; ========================
global _LNKC_CHANGED := "The original canonical source changed during registration."

; Runs ``Body`` while the layout is no longer the captured one.
_LNKC_Moved(Body) {
	_LNLB_Layout.Current := false
	try _LNLB_Refused(_LNKC_CHANGED, Body)
	finally _LNLB_Layout.Current := true
}

_LNKC_Captured() {
	_LNLB_InOpen(Digits)
	Digits(Scope, Frame) {
		_LNKC_Moved(Scope["capture_digit_source"])
		_LNLB_Replaced(_LLM_NavEventOwnerCaptureDigitSource, () => _LNLB_Refused(
			"The original direct-digit capture helper was withdrawn.", Scope["capture_digit_source"]))
		_LNLB_Refused("The registration frame already attempted source capture.", Scope["capture_digit_source"])
	}
	_LNLB_InOpen(Moving)
	Moving(Scope, Frame) {
		_LNLB_Row10.Mode := () => (_LNLB_Layout.Current := false, "native")
		try _LNLB_Refused(_LNKC_CHANGED, Scope["capture_digit_source"])
		finally _LNLB_Row10.Mode := () => "native", _LNLB_Layout.Current := true
		_LOCH_Equal(0, Frame["digit_source"], "a changed layout publishes no number row")
	}
}
_LOCH_Case("captured", _LNKC_Captured)

_LNKC_Sealed() {
	_LNLB_InOpen((Scope, Frame) => (Built(Scope, Frame), _LNKC_Moved(Scope["seal_candidate"]), Scope["seal_candidate"].Call()))
	_LNLB_InOpen((Scope, Frame) => (Built(Scope, Frame), _LNLB_Replaced(_LLM_NavEventOwnerCaptureTerminalCandidate,
		() => _LNLB_Refused("The original candidate witness constructor was withdrawn.", Scope["seal_candidate"]))))
	Read((*) => _LLM_NavEventOwnerCaptureTerminalCandidate.DefineProp("Call", {Call: (*) => 1}),
		"The original terminal candidate witness constructor was withdrawn.")
	_LLM_NavEventOwnerCaptureTerminalCandidate.DeleteProp("Call")
	Read((Candidate) => Candidate["unconverted"].Push("later"), "The pending terminal candidate changed during witness capture.")
	Built(Scope, Frame, Active := 0) {
		Scope["capture_digit_source"].Call()
		Frame["generation"] := 1
		return Frame["candidate"] := _LLM_NavEventOwnerTerminalRouteBuild(_LNLB_Source(Active), 1, Frame, Scope["guard"])
	}
	Read(Change, Message) {
		_LNLB_InOpen(Seal)
		Seal(Scope, Frame) {
			Candidate := Built(Scope, Frame, 1), Changed := false
			_LNLB_Layout.OnRead := Once
			try _LNLB_Refused(Message, Scope["seal_candidate"])
			finally _LNLB_Layout.OnRead := (*) => 0
			Once() {
				if !Changed
					Change.Call(Candidate)
				Changed := true
			}
		}
	}
}
_LOCH_Case("sealed", _LNKC_Sealed)

_LNKC_Selected() {
	_LNLB_InFrame(0, (Scope, *) => (_LNKC_Moved(Scope["custom"]), Scope["custom"].Call()))
	_LNLB_InFrame(0, Native)
	_LOCH_Equal("ErgoptiNav_RegisterTerminalRoutes | ErgoptiNav_ListTerminalHeldRecipes", _LOCH_Take(), "a changed layout reaches no export")
	_LNLB_Stopped()
	Native(Scope, Frame, Candidate) {
		_LNKC_Moved(() => _LNLB_Register(Scope, Frame, Candidate))
		_LOCH_Equal(0, _LNLB_Register(Scope, Frame, Candidate))
		_LNKC_Moved(() => Scope["held"].Call(Buffer(512, 0)))
		_LNLB_Holds(0, 0)
		Scope["held"].Call(Buffer(512, 0))
		_LNKC_Moved(Scope["protected"])
		Keep := Map()
		for Id in Candidate["recipes"]
			Keep[Id] := true
		_LNKC_Moved(() => Scope["prune"].Call(Keep, Map()))
		_LOCH_Equal(1, Scope["prune"].Call(Keep, Map()))
		_LNKC_Moved(Scope["complete"])
	}
}
_LOCH_Case("selected", _LNKC_Selected)

; An extended key keeps its whole code, from the layout to the descriptor.
_LNKC_Extended() {
	_LNLB_InOpen(Body)
	Body(Scope, Frame) {
		Scope["capture_digit_source"].Call()
		Source := _LNLB_Source(1), Source["keys"] := Map("SC11C", 0)
		Frame["generation"] := 1
		Candidate := Frame["candidate"] := _LLM_NavEventOwnerTerminalRouteBuild(Source, 1, Frame, Scope["guard"])
		_LOCH_Equal(18, Candidate["routes"].Length)
		_LOCH_Equal(0x11C, Candidate["routes"][17]["code"])
		_LOCH_Equal(1, Scope["seal_candidate"].Call())
	}
}

; Direct digits take the ten keys of the row, not an extended key that ends alike.
_LNKC_Neighbour() {
	global _LNLB_Row10
	Kept := Map()
	_LNLB_Row10 := {Mode: () => "digits", Factory: _LNKC_Answer.Bind(1), Bind: Once}
	Once(Factory, Scan) => Kept.Has(Scan) ? Kept[Scan] : Kept[Scan] := _LNKC_Binding(Factory, Scan)
	_LNLB_InOpen(Body)
	_LNLB_Row10 := {Mode: () => "native", Factory: 0, Bind: (*) => 0}
	Body(Scope, Frame) {
		Scope["capture_digit_source"].Call()
		Source := _LNLB_Source(1), Source["keys"] := Map("SC002", 0, "SC102", 0), Codes := ""
		for Route in _LLM_NavEventOwnerTerminalRouteBuild(Source, 1, Frame, Scope["guard"])["routes"]
			if Route["kind"] == 1
				Codes .= Route["code"] . "/" . Route["required_modifiers"] . " "
		_LOCH_Equal("2/4 258/0 258/4 ", Codes)
	}
}
_LOCH_Case("extended", _LNKC_Extended)
_LOCH_Case("neighbour", _LNKC_Neighbour)

; A registration of the caller's own port, whose rows no library holds.
_LNKC_Completed() {
	global _LLM_NavEventOwnerTerminalRouteModels, _LLM_NavEventOwnerTerminalRouteNextRecipe
	Complete := (Scope, *) => (Scope["custom"].Call(), Scope["complete"].Call())
	_LLM_NavEventOwnerTerminalRouteNextRecipe := 0
	_LNLB_InFrame(0, Complete)
	_LNLB_With(&_LLM_NavEventOwnerTerminalRouteModels, Map(), () => _LNLB_InFrame(0, (Scope, *) => (Scope["custom"].Call(),
		_LNLB_Refused("The historical model dictionary was replaced.", Scope["complete"]))))
	_LLM_NavEventOwnerTerminalRouteNextRecipe := 0
	_LNLB_Refused("A historical terminal recipe identity cannot be reissued.", () => _LNLB_InFrame(0, Complete))
	_LLM_NavEventOwnerTerminalRouteNextRecipe := 15
	_LNLB_Refused("A historical terminal recipe identity cannot be reissued.", () => _LNLB_InFrame(0, Complete), "the last one")
	_LLM_NavEventOwnerTerminalRouteNextRecipe := 16
	_LNLB_InFrame(0, Complete)
	_LNLB_Stopped()
}
_LOCH_Case("completed", _LNKC_Completed)

_LNKC_Closed() {
	_LNLB_InOpen((Scope, *) => (Scope["close"].Call(),
		_LNLB_Refused("The original registration scope cannot close twice.", Scope["close"])))
	_LNLB_InStop((Scope) => (Scope["close"].Call(),
		_LNLB_Refused("The original stop scope cannot close twice.", Scope["close"])))
	_LNLB_InOpen((*) => 0)
}
_LOCH_Case("closed", _LNKC_Closed)

_LOCH_RunAll()
