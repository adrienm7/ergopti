; tests/unit/ai/nav_event_owner/terminal/test_terminal_withdrawn_steps.ahk

; ==============================================================================
; MODULE: Terminal Withdrawn Steps
; DESCRIPTION:
; What a refresh answers when a boundary it calls changes the owner, the layout
; or the loader: at each lookup, inside each call, and which frame it retains.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ Changed steps =======
; ================================
; ================================
; A port that runs ``Hook`` when the refresh looks a boundary up.
class _LNWS_Port extends Map {
	Get(Name, Fallback := 0) {
		if this.HasOwnProp("Hook")
			this.Hook.Call(Name)
		return super.Get(Name, Fallback)
	}
}

; Everything a foreign callback may change, each with the function that restores it.
_LNWS_Change(Name) {
	global KLE_Id, _LLM_NavEventOwnerTerminalRouteNextRecipe, _LLM_NavEventOwnerTerminalRouteOwner
	global _LLM_NavEventOwnerTerminalRouteModels
	Replace(Target) {
		Object.Prototype.DefineProp.Call(Target, "Call", {Call: (*) => 1})
		return () => Object.Prototype.DeleteProp.Call(Target, "Call")
	}
	switch Name {
		case "constructor": return Replace(_LLM_NavEventOwnerNativeEnsureLoaded)
		case "owner": return Replace(_LLM_NavEventOwnerTerminalRouteMarshal)
		case "canonical":
			Loaded := KLE_Id, KLE_Id := "another-layout"
			return _LNWS_RestoreLayout.Bind(Loaded)
		case "authority":
			_LLM_NavEventOwnerTerminalRouteNextRecipe += 1
			return _LNWS_RestoreRecipe
		case "model":
			for Key, Cell in _LLM_NavEventOwnerTerminalRouteModels {
				_LLM_NavEventOwnerTerminalRouteModels[Key] := Cell.Clone()
				return _LNWS_RestoreModel.Bind(Key, Cell)
			}
		case "window":
			_LLM_NavEventOwnerTerminalRouteOwner += 1
			return _LNWS_RestoreWindow
	}
	throw ValueError("unknown change " . Name)
}

_LNWS_RestoreLayout(Loaded) {
	global KLE_Id
	KLE_Id := Loaded
}

_LNWS_RestoreRecipe() {
	global _LLM_NavEventOwnerTerminalRouteNextRecipe
	_LLM_NavEventOwnerTerminalRouteNextRecipe -= 1
}

_LNWS_RestoreModel(Key, Cell) {
	global _LLM_NavEventOwnerTerminalRouteModels
	_LLM_NavEventOwnerTerminalRouteModels[Key] := Cell
}

_LNWS_RestoreWindow() {
	global _LLM_NavEventOwnerTerminalRouteOwner
	_LLM_NavEventOwnerTerminalRouteOwner -= 1
}

; Refreshes while ``Change`` happens once at ``Boundary``: at its lookup, or
; within its call. Returns the refusal, or "" when the refresh answers.
_LNWS_RefreshAcross(State, Boundary, Within, Change) {
	Restore := 0, Port := _LNWS_Port()
	for Name, Fn in State.Port
		Port[Name] := Fn
	Original := State.Port[Boundary]
	Once() {
		if !IsObject(Restore)
			Restore := _LNWS_Change(Change)
	}
	Called(Args*) {
		Reply := Original.Call(Args*)
		Once()
		return Reply
	}
	if Within
		Port[Boundary] := Called
	else
		Port.Hook := (Name) => Name == Boundary ? Once() : 0
	try return _LNQF_Refusal(() => LLM_NavEventOwner_RefreshTerminalRoutes(Port))
	finally if IsObject(Restore)
		Restore.Call()
}

_LNWS_Refusals := Map(
	"constructor", "The original registration constructor was withdrawn.",
	"owner", "The registration scope was not genuinely issued.",
	"canonical", "The original canonical source changed during registration.",
	"authority", "A callback withdrew the original terminal registration authority.")

_LNWS_BoundaryCase(Boundary, Within, Change, Expected) {
	global _LLM_NavEventOwnerTerminalRouteUnknown
	State := _LNTR_PortState(), Refs := _LNQY_Globals(), Reads := 0
	State.Port["terminal_route_source"] := (*) => (Reads += 1, _LNTR_Source(State))
	AssertEqual(Expected, _LNWS_RefreshAcross(State, Boundary, Within, Change))
	AssertTrue(_LLM_NavEventOwnerTerminalRouteUnknown is Map, "the uncertain frame is retained")
	AssertEqual(0, %Refs["recipes"]%.Count, "no recipe is published")
	AssertEqual(Boundary == "terminal_route_source" && !Within && Change != "authority" ? 0 : 1, Reads, "a withdrawn owner reads no source")
	AssertEqual(Boundary == "register_terminal_routes" && Within ? 1 : 0, State.Calls.Length)
}
for _LNWS_Boundary in ["terminal_route_source", "register_terminal_routes"]
	for _LNWS_Within in [false, true]
		for _LNWS_Name, _LNWS_Refusal in _LNWS_Refusals
			Test("terminal withdrawn step: " . _LNWS_Name . (_LNWS_Within ? " during " : " before ") . _LNWS_Boundary,
				_LNQF_WithState.Bind(_LNWS_BoundaryCase.Bind(_LNWS_Boundary, _LNWS_Within, _LNWS_Name, _LNWS_Refusal)))

_LNWS_BytesCase() {
	global _LLM_NavEventOwnerTerminalRouteUnknown
	State := _LNTR_PortState()
	State.Port["register_terminal_routes"] := (Owner, Generation, Layout, Bindings, Count) => (
		NumPut("UChar", 1, Bindings, Bindings.Size - 1), 0)
	_LNQF_AssertRefused("The registration callback changed the native descriptor bytes.",
		() => LLM_NavEventOwner_RefreshTerminalRoutes(State.Port))
	AssertTrue(_LLM_NavEventOwnerTerminalRouteUnknown is Map, "what was registered is unknown")
}
Test("terminal withdrawn step: the registered bytes are the built ones", () => _LNQF_WithState(_LNWS_BytesCase))

_LNWS_RaisedCase() {
	global _LLM_NavEventOwnerTerminalRouteUnknown
	State := _LNTR_PortState()
	State.Port["register_terminal_routes"] := Lost
	Lost(*) {
		throw Error("the registration was lost")
	}
	_LNQF_AssertRefused("the registration was lost", () => LLM_NavEventOwner_RefreshTerminalRoutes(State.Port))
	AssertTrue(_LLM_NavEventOwnerTerminalRouteUnknown is Map, "a raised registration may have been accepted")
}
Test("terminal withdrawn step: a raised registration is uncertain", () => _LNQF_WithState(_LNWS_RaisedCase))





; =================================
; =================================
; ======= 2/ During capture =======
; =================================
; =================================
; The layout answers one key while ``Change`` happens in its callback.
_LNWS_CaptureCase(Callback, Change, Expected) {
	global _LLM_NavEventOwnerTerminalRouteUnknown
	State := _LNTR_PortState(), Restore := 0
	Source := _LNTR_Source(State), Original := Source[Callback]
	Source[Callback] := Changing
	State.Port["terminal_route_source"] := (*) => Source
	Changing(Args*) {
		Reply := Original.Call(Args*)
		if !IsObject(Restore)
			Restore := _LNWS_Change(Change)
		return Reply
	}
	try _LNQF_AssertRefused(Expected, () => LLM_NavEventOwner_RefreshTerminalRoutes(State.Port))
	finally if IsObject(Restore)
		Restore.Call()
	AssertEqual(0, State.Calls.Length, "nothing registers")
	AssertTrue(_LLM_NavEventOwnerTerminalRouteUnknown is Map, "the frame waits for a stop")
}

; A layout that fails by itself changed no owner: nothing is uncertain.
_LNWS_BrokenCase() {
	global _LLM_NavEventOwnerTerminalRouteUnknown
	State := _LNTR_PortState(), Source := _LNTR_Source(State), Whole := Source["capture"]
	Source["capture"] := Broken
	State.Port["terminal_route_source"] := (*) => Source
	_LNQF_AssertRefused("the layout is broken", () => LLM_NavEventOwner_RefreshTerminalRoutes(State.Port))
	AssertEqual(0, _LLM_NavEventOwnerTerminalRouteUnknown, "a certain refusal retains no frame")
	Source["capture"] := Whole
	AssertTrue(LLM_NavEventOwner_RefreshTerminalRoutes(State.Port), "a repaired layout registers at once")
	Broken(*) {
		throw Error("the layout is broken")
	}
}
Test("terminal withdrawn step: a broken layout retains nothing", () => _LNQF_WithState(_LNWS_BrokenCase))
for _LNWS_Callback in ["eligible", "capture"]
	for _LNWS_Name, _LNWS_Refusal in Map("owner", _LNWS_Refusals["owner"], "canonical", _LNWS_Refusals["canonical"],
			"window", "The terminal source changed during recipe capture.")
		Test("terminal withdrawn step: " . _LNWS_Name . " while the layout answers " . _LNWS_Callback,
			_LNQF_WithState.Bind(_LNWS_CaptureCase.Bind(_LNWS_Callback, _LNWS_Name, _LNWS_Refusal)))





; ===============================
; ===============================
; ======= 3/ Held recipes =======
; ===============================
; ===============================
; A retirement defers for its own reason, then the refresh refuses for its own.
_LNWS_HeldCase(Within, Change, Reason, Expected, State) {
	global _LLM_NavEventOwnerReportTimes, _LLM_NavEventOwnerTerminalRouteUnknown
	Saved := _LLM_NavEventOwnerReportTimes, Asked := 0, Held := State.Port["list_terminal_held_recipes"]
	State.Port["list_terminal_held_recipes"] := (Args*) => (Asked += 1, Held.Call(Args*))
	_LLM_NavEventOwnerReportTimes := Map()
	try {
		AssertEqual(Expected, _LNWS_RefreshAcross(State, "list_terminal_held_recipes", Within, Change))
		_LNAF_AssertReported("Terminal route recipe retirement deferred: " . RTrim(Reason, "."), "the deferral names its step")
	} finally _LLM_NavEventOwnerReportTimes := Saved
	AssertEqual(Within || Change == "authority" || Change == "model" ? 1 : 0, Asked, "a withdrawn frame asks for no held recipe")
	AssertTrue(_LLM_NavEventOwnerTerminalRouteUnknown is Map, "an uncertain retirement keeps its frame")
}
for _LNWS_Within in [false, true]
	for _LNWS_Row in [["model", "Held-query callback withdrew the original registration authority.",
				"The original registration owner changed during retirement."],
			["constructor", "The original held-query constructor was withdrawn.", _LNWS_Refusals["constructor"]],
			["owner", "The original held-query Frame was withdrawn.", _LNWS_Refusals["owner"]],
			["canonical", "The original held-query Frame was withdrawn.", _LNWS_Refusals["canonical"]],
			["authority", "Held-query callback withdrew the original registration authority.",
				"The original registration owner changed during retirement."]]
		Test("terminal withdrawn step: " . _LNWS_Row[1] . (_LNWS_Within ? " during" : " before") . " the held query",
			_LNQF_Registered.Bind(_LNWS_HeldCase.Bind(_LNWS_Within, _LNWS_Row*)))
