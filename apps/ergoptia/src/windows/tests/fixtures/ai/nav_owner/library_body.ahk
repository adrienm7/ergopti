; tests/fixtures/ai/nav_owner/library_body.ahk

; ==============================================================================
; MODULE: Navigation Owner Library Child
; DESCRIPTION:
; Runs the shipped navigation owner over a library that fails to load, lacks an
; export, loads once for the process, then registers, holds, retires, stops and
; starts. The cases run in this order: what is loaded stays loaded.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\library_standins.ahk
#Include %A_LineFile%\..\layout_standins.ahk





; ==========================
; ==========================
; ======= 1/ Loading =======
; ==========================
; ==========================
_LNLC_Unloaded() {
	global _LLM_NavEventOwnerModule
	Path := "load V:\vendor\ergopti_nav_owner.dll"
	for Module in [0, -5, "", "77"] {
		_LNLB.Module := Module
		_LNLB_Refused("Navigation owner DLL could not be loaded", _LNLB_Loader, "module <" . Module . ">")
		_LOCH_Equal(Path, _LOCH_Take())
		_LOCH_Equal("0 0", _LLM_NavEventOwnerModule . " " . _LLM_NavEventOwnerExports.Count, "nothing is published")
	}
	_LNLB.Module := 77
	for Name in ["ErgoptiEditor_Begin", "ErgoptiNav_TestDispatch"]
		for Address in [0, -1, "", "1000"] {
			_LNLB.Missing := Name, _LNLB.MissingAddress := Address
			_LNLB_Refused("Navigation owner DLL export is missing", _LNLB_Loader, Name . " <" . Address . ">")
			_LOCH_Equal(Path . " | free 77", _LOCH_Take(), "a partial library is released")
			_LOCH_Equal("0 0", _LLM_NavEventOwnerModule . " " . _LLM_NavEventOwnerExports.Count, "nothing is published")
		}
	_LNLB.Missing := ""
	_LNLB_Replaced(_LLM_NavEventOwnerNativeRequireOk,
		() => _LNLB_Refused("The original native loader owner was withdrawn.", _LNLB_Loader))
	_LNLB_With(&_LLM_NavEventOwnerModule, 5, () => _LOCH_Equal(1, _LNLB_Loader(), "a controlled module is not loaded over"))
	_LOCH_Equal("", _LOCH_Take(), "neither asks for the library")
}
_LOCH_Case("unloaded", _LNLC_Unloaded)

_LNLC_Issued() {
	_LNLB.Names := Map()
	_LOCH_Equal(1, _LNLB_Loader())
	_LOCH_Equal("load V:\vendor\ergopti_nav_owner.dll", _LOCH_Take())
	_LOCH_Equal(77, _LLM_NavEventOwnerModule)
	_LOCH_Equal(_LNLB.Names.Count, _LLM_NavEventOwnerExports.Count, "every export is asked for once")
	for Address, Name in _LNLB.Names
		_LOCH_Equal(Address, _LNLB_Loader("export", Name), Name)
	_LNLB_Refused("Navigation owner DLL export is unavailable", () => _LNLB_Loader("export", "ErgoptiNav_Unknown"))
	_LNLB_Refused("The native owner constructor request is invalid.", () => _LNLB_Loader("reload"))
	_LOCH_Equal(1, _LNLB_Loader())
	_LOCH_Equal("", _LOCH_Take(), "the library is loaded once")
	_LNLB_Stopped()
}
_LOCH_Case("issued", _LNLC_Issued)

_LNLC_Resident() {
	global _LLM_NavEventOwnerModule, _LLM_NavEventOwnerExports
	Withdrawn := (Label) => _LNLB_Refused("The process-resident native issuance was withdrawn.", _LNLB_Loader, Label)
	for Module in [0, 78, "77", -77]
		_LNLB_With(&_LLM_NavEventOwnerModule, Module, () => Withdrawn("another module"))
	for Exports in [0, _LLM_NavEventOwnerExports.Clone()]
		_LNLB_With(&_LLM_NavEventOwnerExports, Exports, () => Withdrawn("other exports"))
	Exports := _LLM_NavEventOwnerExports, Stop := Exports["ErgoptiNav_Stop"]
	for Address in [Stop + 1, 0, Stop . ""] {
		Exports["ErgoptiNav_Stop"] := Address
		Withdrawn("address <" . Address . ">")
	}
	Exports.Delete("ErgoptiNav_Stop"), Withdrawn("a removed export")
	Exports["ErgoptiNav_Other"] := Stop, Withdrawn("an exchanged export")
	Exports["ErgoptiNav_Stop"] := Stop, Withdrawn("an added export")
	Exports.Delete("ErgoptiNav_Other")
	Exports.DefineProp("Seen", {Value: 1}), Withdrawn("an observed table"), Exports.DeleteProp("Seen")
	_LNLB_Replaced(_LLM_NavEventOwnerNativeRequireOk, () => Withdrawn("a withdrawn owner"))
	_LOCH_Equal(1, _LNLB_Loader(), "the first issuance is still the one")
	_LOCH_Equal("", _LOCH_Take(), "a withdrawn issuance is never replaced")
}
_LOCH_Case("resident", _LNLC_Resident)





; ===============================
; ===============================
; ======= 2/ Registration =======
; ===============================
; ===============================
_LNLC_Registered() {
	Calls := []
	_LNLB.Answers["ErgoptiNav_RegisterTerminalRoutes"] := (Args) => (Calls.Push(Args), 0)
	_LOCH_Equal(1, _LNLB_Refresh())
	_LOCH_Equal("ErgoptiNav_RegisterTerminalRoutes | ErgoptiNav_ListTerminalHeldRecipes", _LOCH_Take())
	Args := Calls[1]
	_LOCH_Equal(_LLM_NavEventOwnerTerminalRouteOwner . " 1 1 16", Args[2] . " " . Args[4] . " " . Args[6] . " " . Args[10])
	_LOCH_Equal(640, Args[8].Size, "sixteen descriptors")
	_LNLC_AssertRecipes(16)
	_LNLB_Holds(0, 1, 3)
	_LOCH_Equal(1, _LNLB_Refresh())
	_LNLC_AssertRecipes(17, 3, 17, 32)
	_LNLB_Holds(5, 0)
	_LOCH_Equal(1, _LNLB_Refresh())
	_LNLC_AssertRecipes(33, 3, 17, 48)
	_LOCH_Equal("Terminal route recipe retirement deferred: Held terminal recipe query refused with status 5.", _LNLB_Errors())
	_LNLB_Holds(0, 0)
	_LOCH_Equal(1, _LNLB_Refresh())
	_LNLC_AssertRecipes(16, 49, 64)
	_LNLB_InStop((Scope) => _LOCH_Equal(1, Scope["requires_native"].Call(), "a registration needs the library's stop"))
	_LNLB_Stopped()
	_LNLB_InStop((Scope) => _LOCH_Equal(0, Scope["requires_native"].Call(), "the library stopped"))
}
_LNLC_AssertRecipes(Count, Ids*) {
	_LOCH_Equal(Count, _LLM_NavEventOwnerTerminalRouteRecipes.Count, "the recipes")
	for Id in Ids
		_LOCH_Equal(1, _LLM_NavEventOwnerTerminalRouteRecipes.Has(Id), "recipe " . Id)
}
_LOCH_Case("registered", _LNLC_Registered)

_LNLC_Held() {
	_LOCH_Equal(1, _LNLB_Refresh())
	First := _LLM_NavEventOwnerTerminalRouteNextRecipe, Count := 16
	Deferred := "Terminal route recipe retirement deferred: The genuine held-query "
	for Row in [["count is invalid.", 65], ["count is invalid.", -1], ["count is invalid.", "1"], ["row is unknown or duplicated.", 1, 0],
			["row is unknown or duplicated.", 1, -3], ["row is unknown or duplicated.", 1, 99999],
			["row is unknown or duplicated.", 2, First, First]] {
		_LNLB_Holds(0, Row[2], Row.Length > 2 ? Row[3] : First, Row.Length > 3 ? Row[4] : 0)
		_LOCH_Equal(1, _LNLB_Refresh(), "the registration stands")
		_LOCH_Equal(Deferred . Row[1], _LNLB_Errors(), "count <" . Row[2] . ">")
		_LNLC_AssertRecipes(Count += 16, First)
	}
	Ids := []
	Loop 64
		Ids.Push(First - 16 + A_Index)
	_LNLB_Holds(0, 64, Ids*)
	_LOCH_Equal(1, _LNLB_Refresh())
	_LOCH_Equal("", _LNLB_Errors(), "sixty-four rows are read")
	_LNLC_AssertRecipes(80, Ids[1], Ids[64])
	_LNLB_Stopped()
}
_LOCH_Case("held", _LNLC_Held)

_LNLC_Refused() {
	for Status in [-1, -11] {
		_LNLB_Registers(Status)
		if Status == -11
			_LOCH_Equal(0, _LNLB_Refresh(), "a busy library refuses quietly")
		else
			_LNLB_Refused("Terminal route registration failed with status -1", _LNLB_Refresh)
		_LOCH_Equal(0, _LLM_NavEventOwnerTerminalRouteUnknown, "a documented refusal is certain")
	}
	for Status in [5, -7, ""] {
		_LNLB_Registers(Status)
		_LNLB_Refused("Terminal route registration returned an unknown ACK.", _LNLB_Refresh, "status <" . Status . ">")
		_LOCH_Equal(1, _LLM_NavEventOwnerTerminalRouteUnknown is Map, "its frame is retained")
		_LNLB_Refused("Uncertain terminal registration retains its original native owner.", _LNLB_Refresh)
		_LNLB_Stopped()
		_LOCH_Equal(1, _LNLB_Refresh(), "a stopped library registers again")
		_LNLB_Stopped()
	}
}
_LOCH_Case("refused", _LNLC_Refused)

; Every documented refusal is certain: the library holds nothing, and the next try goes on.
_LNLC_Documented() {
	for Status in [-1, -2, -3, -4, -5, -6, -9] {
		_LNLB_Registers(Status)
		_LNLB_Refused("Terminal route registration failed with status " . Status, _LNLB_Refresh)
		_LNLB_Registers(0)
		_LOCH_Equal(1, _LNLB_Refresh(), "after status " . Status)
	}
	; The library took this one and nothing published it: only a stop settles it.
	_LNLB_InFrame(0, _LNLB_Register)
	_LNLB_Refused("The native registration scope cannot be issued.", () => _LNLB_InFrame(0, (*) => 0), "a registration nobody published")
	_LNLB_Stopped()
}
_LOCH_Case("documented", _LNLC_Documented)





; =============================
; =============================
; ======= 3/ Retirement =======
; =============================
; =============================
; The recipes a retirement keeps: a whole range, with ``Ids`` besides.
_LNLC_Keep(First, Last, Ids*) {
	Keep := Map()
	Loop Last - First + 1
		Keep[First + A_Index - 1] := true
	for Id in Ids
		Keep[Id] := true
	return Keep
}

_LNLC_Pruned() {
	global _LLM_NavEventOwnerRuntimeEpoch
	_LOCH_Equal(1, _LNLB_Refresh())
	Old := _LLM_NavEventOwnerTerminalRouteNextRecipe
	_LNLB_InFrame(0, Body)
	_LNLB_Stopped()
	Body(Scope, Frame, Candidate) {
		First := Old + 1, Last := Old + 16, Prune := Scope["prune"]
		_LOCH_Equal(0, _LNLB_Register(Scope, Frame, Candidate))
		_LNLB_Refused("The original native registration scope was withdrawn.", () => _LNLB_Register(Scope, Frame, Candidate))
		_LNLB_Holds(0, 1, Old)
		_LOCH_Equal(1, Scope["held"].Call(Buffer(512, 0))["count"])
		_LNLB_Refused("The original held-query output lifetime is invalid.", () => Scope["held"].Call(Buffer(512, 0)))
		_LOCH_Equal(0, Scope["protected"].Call()["recipes"].Length, "an authentic list protects its own rows")
		for Keep in [_LNLC_Keep(First, Last), _LNLC_Keep(First, Last, Old, Old - 1), _LNLC_Keep(First + 1, Last, Old)]
			_LNLB_Refused("The prune set differs from the genuine held-query receipt.", Prune.Bind(Keep, Map()))
		Keep := _LNLC_Keep(First, Last, Old)
		_LNLB_With(&_LLM_NavEventOwnerRuntimeEpoch, _LLM_NavEventOwnerRuntimeEpoch + 1,
			() => _LNLB_Refused("The genuine registration and held-query receipts changed.", () => Prune.Call(Keep, Map())))
		_LNLB_Replaced(_LLM_NavEventOwnerNativeRequireOk,
			() => _LNLB_Refused("The original registration dispatcher was withdrawn.", () => Prune.Call(Keep, Map())))
		_LOCH_Equal(1, Prune.Call(Keep, Map()))
		_LNLB_Refused("The historical prune request is invalid or duplicated.", () => Prune.Call(Keep, Map()))
	}
}
_LOCH_Case("pruned", _LNLC_Pruned)

_LNLC_Custody() {
	_LOCH_Equal(1, _LNLB_Refresh(1))
	Old := _LLM_NavEventOwnerTerminalRouteNextRecipe
	_LNLC_AssertRecipes(18, Old)
	Model := ObjPtr(_LNLB_Model)
	_LNLB_InFrame(0, Body)
	_LNLB_Stopped()
	Body(Scope, Frame, Candidate) {
		Prune := Scope["prune"], Protected := Scope["protected"].Call()
		_LOCH_Equal(18, Protected["recipes"].Length, "without a held list every registered row is protected")
		_LOCH_Equal(1, Protected["models"].Count)
		_LOCH_Equal(1, Protected["models"].Has(Model), "with its layout")
		_LNLB_Refused("A supplied held reply cannot retire a genuine row.", () => Prune.Call(_LNLC_Keep(1, Old - 1), Map(Model, true)))
		Keep := _LNLC_Keep(Old - 17, Old + 16)
		_LNLB_Refused("The retained genuine model was omitted from pruning custody.", () => Prune.Call(Keep, Map()))
		_LOCH_Equal(1, Prune.Call(Keep, Map(Model, true)))
	}
}
_LOCH_Case("custody", _LNLC_Custody)

; A port that registers and lists by itself cannot retire what the library holds.
_LNLC_Supplied() {
	_LOCH_Equal(1, _LNLB_Refresh(1))
	Model := ObjPtr(_LNLB_Model), _LNLB_Errors()
	Port := Map("terminal_route_source", (*) => _LNLB_Source(0), "register_terminal_routes", (*) => 0,
		"list_terminal_held_recipes", (*) => Map("status", 0, "count", 0))
	_LOCH_Equal(1, LLM_NavEventOwner_RefreshTerminalRoutes(Port))
	_LOCH_Equal("", _LNLB_Errors(), "nothing is deferred")
	_LNLC_AssertRecipes(34)
	_LOCH_Equal(1, _LLM_NavEventOwnerTerminalRouteModels.Has(Model), "nor is the layout of a held row")
	_LNLB_Stopped()
}
_LOCH_Case("supplied", _LNLC_Supplied)

; A receipt of a route the library holds steps while that library is the issued one.
_LNLC_Stepped() {
	global _LLM_NavEventOwnerModule
	_LOCH_Equal(1, _LNLB_Refresh(1))
	Admission := 0
	for , Candidate in _LLM_NavEventOwnerTerminalRouteRecipes
		if Candidate["recipe"] is Map && !Admission
			Admission := Candidate
	Route := Admission["route"].Clone()
	Snapshot := Map("status", 0, "owner", _LLM_NavEventOwnerTerminalRouteOwner, "route_generation", Admission["generation"],
		"route_layout_id", Admission["layout_id"], "route", Route, "composition_before", Map("dead_key_id", 0),
		"event", Map("origin", 1, "key_up", 0, "repeat", 0, "vk", 0, "scan", Route["code"]))
	Stamp := () => _LNLB_Loader("stamp_historical", Snapshot)
	Step := () => _LNLB_Loader("step_historical", Map("snapshot", Snapshot, "state", KEYLAYOUT_NEUTRAL_STATE))
	Snapshot["admission_stamp"] := Stamp()
	_LOCH_Equal(true, Snapshot["admission_stamp"] > 0, "a held route is stamped")
	_LOCH_Equal(KEYLAYOUT_NEUTRAL_STATE, Step()["Next"], "and steps")
	_LNLB_With(&_LLM_NavEventOwnerModule, 78, () => (
		_LOCH_Equal(0, Stamp(), "no stamp from another library"),
		_LNLB_Refused("The historical terminal admission was withdrawn.", Step, "nor a step")))
	_LOCH_Equal(KEYLAYOUT_NEUTRAL_STATE, Step()["Next"], "the issued library steps again")
	_LNLB_Stopped()
}
_LOCH_Case("stepped", _LNLC_Stepped)

; A retirement answers whether it was done.
_LNLC_Answered() {
	_LNLB_InFrame(0, Body)
	_LNLB_Stopped()
	Body(Scope, Frame, Candidate) {
		Retire := (Port) => _LLM_NavEventOwnerTerminalRoutePrune(Candidate, _LNLB_Source(0), Port, Frame)
		_LNLB_Register(Scope, Frame, Candidate)
		_LOCH_Equal("", Retire(Map("register_terminal_routes", (*) => 0)), "a port without a list retires nothing")
		_LOCH_Equal(true, Retire(0))
		_LOCH_Equal(false, Retire(0), "one retirement a frame")
		_LOCH_Equal("Terminal route recipe retirement deferred: The original held-query output lifetime is invalid.", _LNLB_Errors())
	}
}
_LOCH_Case("answered", _LNLC_Answered)

; Another caller registers by itself while a frame uses its own port.
_LNLC_Outside() {
	_LNLB_InFrame(0, (Scope, *) => (Scope["custom"].Call(), _LNLB_Loader("export", "ErgoptiNav_Stop")))
	_LNLB_InFrame(0, (Scope, *) => (Scope["custom"].Call(), _LNLB_Loader("export", "ErgoptiNav_RegisterTerminalRoutes")))
	_LNLB_Refused("The native registration scope cannot be issued.", () => _LNLB_InFrame(0, (*) => 0), "an uncertain frame")
	_LNLB_InStop((Scope) => _LOCH_Equal(1, Scope["requires_native"].Call(), "the library may hold routes"))
	_LNLB_Stopped()
	_LNLB_InFrame(0, (*) => 0)
}
_LOCH_Case("outside", _LNLC_Outside)





; =================================
; =================================
; ======= 4/ Stop and start =======
; =================================
; =================================
; Retains a registration the library answered in no documented way.
_LNLC_Uncertain() {
	_LNLB_Registers(5)
	_LNLB_Refused("Terminal route registration returned an unknown ACK.", _LNLB_Refresh)
	_LNLB.Answers := Map(), _LOCH_Take()
}

_LNLC_StopRefused() {
	global _LLM_NavEventOwnerRuntimeEpoch, _LLM_NavEventOwnerModule, _LLM_NavEventOwnerTerminalRouteGeneration, _LLM_NavEventOwnerTerminalRouteNextRecipe, _LLM_NavEventOwnerTerminalRouteNextLayout
	_LNLC_Uncertain()
	Lifetime := "The retained native registration lifetime changed."
	Refuse := (Message) => _LNLB_InStop((Scope) => _LNLB_Refused(Message, Scope["native"]))
	_LNLB_With(&_LLM_NavEventOwnerRuntimeEpoch, _LLM_NavEventOwnerRuntimeEpoch + 1, () => Refuse(Lifetime))
	for Ref in [&_LLM_NavEventOwnerTerminalRouteGeneration, &_LLM_NavEventOwnerTerminalRouteNextRecipe,
			&_LLM_NavEventOwnerTerminalRouteNextLayout]
		_LNLB_With(Ref, 0, () => Refuse(Lifetime))
	_LNLB_With(&_LLM_NavEventOwnerModule, 78, () => Refuse("The issued native stop export image was withdrawn."))
	_LOCH_Equal("", _LOCH_Take(), "no refused stop reaches the library")
	_LNLB_InStop(Twice)
	Twice(Scope) {
		_LOCH_Equal(0, Scope["accept"].Call(), "no answer yet")
		_LNLB.Answers["ErgoptiNav_Stop"] := (*) => 9
		_LOCH_Equal(9, Scope["native"].Call())
		_LOCH_Equal(0, Scope["accept"].Call(), "a pending stop retires nothing")
		_LNLB_Refused("The original native stop scope was withdrawn.", Scope["native"])
	}
	_LOCH_Equal("ErgoptiNav_Stop", _LOCH_Take())
	_LNLB_Stopped()
}
_LOCH_Case("stop", _LNLC_StopRefused)

_LNLC_Diagnostic() {
	_LNLC_Uncertain()
	_LNLB.Answers["ErgoptiNav_Stop"] := (*) => 10
	_LNLB.Answers["ErgoptiNav_GetLastOsError"] := (*) => 1460
	_LOCH_Equal(1, LLM_NavEventOwner_Stop(), "a joined hook is stopped")
	_LOCH_Equal("Navigation owner stopped with a teardown diagnostic (Win32 1460).", _LNLB_Errors())
	_LOCH_Equal(0, _LLM_NavEventOwnerTerminalRouteUnknown, "its registration is released")
	_LNLB_Stopped()
}
_LOCH_Case("diagnostic", _LNLC_Diagnostic)

_LNLC_Started() {
	global _LLM_NavEventOwnerStopping
	global _LLM_NavEventOwnerPort := Map("terminal_route_source", (*) => _LNLB_Source(0))
	Start := () => _LLM_NavEventOwnerNativeStart(1234, 0x8057), Calls := []
	_LNLB.Answers["ErgoptiNav_Start"] := (Args) => (Calls.Push(Args[2] . " " . Args[4]), 0)
	_LOCH_Equal(1, Start())
	_LOCH_Equal("1234 32855", Calls[1])
	_LOCH_Equal("warn stage=key_ledger desktop_watch=0: a release missed on a secure desktop or the lock screen can stay held.",
		_LNLB.Journal[_LNLB.Journal.Length], "the desktop watch is told")
	_LOCH_Equal("ErgoptiNav_Start | key port Closure", SubStr(_LOCH_Take(), 1, 35), "the press ledger is published")
	_LNLB.Answers["ErgoptiNav_QueryKeyPress"] := (Args) => (NumPut("UInt", Args[2], "UInt64", 7, Args[4], 4), 0)
	Press := _LNLB.KeyPort.Call(0x1D)
	_LOCH_Equal("29 7", Press.flags . " " . Press.sequence, "the keyboard asks it for the key it names")
	_LOCH_Equal("ErgoptiNav_QueryKeyPress", _LOCH_Take(), "through the export found at the start")
	_LNLB_Registers(-11)
	_LNLB_Refused("Terminal route metadata registration was not admitted at startup.", Start)
	_LOCH_Take()
	_LNLB.Answers["ErgoptiNav_Start"] := (*) => 3
	_LOCH_Equal(0, _LNLB_Refused("Navigation owner start failed with status 3", Start).HasOwnProp("NativeCleanupError"))
	_LOCH_Equal("ErgoptiNav_Start | ErgoptiNav_Stop", _LOCH_Take(), "a refused start is stopped")
	_LNLB.Answers["ErgoptiNav_Stop"] := Lost
	Failure := _LNLB_Refused("Navigation owner start failed with status 3; native stop cleanup failed: the hook is lost", Start)
	_LOCH_Equal("the hook is lost", Failure.NativeCleanupError.Message)
	_LOCH_Take(), _LNLB_Stopped()
	_LNLB_InStop((Scope) => _LNLB_With(&_LLM_NavEventOwnerStopping, false,
		() => _LNLB_Refused("Native start cannot cross private stop admission.", Start)))
	_LOCH_Equal("", _LOCH_Take(), "a refused admission starts nothing")
	Lost(*) {
		throw Error("the hook is lost")
	}
}
_LOCH_Case("started", _LNLC_Started)

; Each release without a port goes to its own export.
_LNLC_Direct() {
	for Committed, Name in Map(true, "Commit", false, "Abort") {
		_LNLB.Answers["ErgoptiNav_" . Name . "TerminalCapture"] := (Args) => (_LOCH_Note("token " . Args[2]), 0)
		_LOCH_Equal(true, LLM_NavEventOwner_ReleaseTerminalCapture(5, Committed), Name)
		_LOCH_Equal("ErgoptiNav_" . Name . "TerminalCapture | token 5", _LOCH_Take())
	}
	_LNLB.Answers := Map()
}
_LOCH_Case("direct", _LNLC_Direct)

_LOCH_RunAll()
