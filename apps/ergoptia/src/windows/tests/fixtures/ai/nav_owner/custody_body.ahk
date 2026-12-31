; tests/fixtures/ai/nav_owner/custody_body.ahk

; ==============================================================================
; MODULE: Navigation Owner Custody Child
; DESCRIPTION:
; Runs the shipped navigation owner from its very first registration, which one
; process holds once: what a frame owns when its library loads under it, which
; recipe numbers may come again, and which change keeps a frame uncertain.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\library_standins.ahk
#Include %A_LineFile%\..\layout_standins.ahk





; =====================================
; =====================================
; ======= 1/ First registration =======
; =====================================
; =====================================
_LNCC_NotIssued := "The native registration scope cannot be issued."
_LNCC_Withdrawn := "The retained historical native owner was withdrawn."

; Publishes a sealed candidate in the frame, as a refresh does once it is acknowledged.
_LNCC_Publish(Frame, Candidate) {
	for Id, Admission in Candidate["recipes"]
		Frame["recipes"][Id] := Admission
}
_LNCC_Keep(Candidate) {
	Keep := Map()
	for Id in Candidate["recipes"]
		Keep[Id] := true
	return Keep
}

; Another caller loads the library and registers by itself while the first frame is open.
_LNCC_First() {
	global _LLM_NavEventOwnerTerminalRouteGeneration, _LLM_NavEventOwnerTerminalRouteNextLayout
	_LNLB_InOpen(Body)
	_LNLB_Stopped()
	Body(Scope, Frame) {
		_LOCH_Equal("", _LOCH_Take(), "a frame loads nothing")
		_LNLB_Loader("export", "ErgoptiNav_RegisterTerminalRoutes")
		_LOCH_Equal("load V:\vendor\ergopti_nav_owner.dll", _LOCH_Take())
		Candidate := _LNLB_Seal(Scope, Frame, 1)
		_LOCH_Equal(1, Candidate["routes"][1]["recipe_id"], "the first recipe number is still free")
		_LOCH_Equal(0, _LNLB_Register(Scope, Frame, Candidate))
		_LNCC_Publish(Frame, Candidate)
		_LNLB_Holds(0, 1, 1)
		_LOCH_Equal(1, Scope["held"].Call(Buffer(512, 0))["count"], "the first recipe can be held")
		Keep := _LNCC_Keep(Candidate), Prune := Scope["prune"].Bind(Keep, Map())
		_LNLB_Refused("The prune set differs from the genuine held-query receipt.", Scope["prune"].Bind(Map(1, true), Map()),
			"the library that loaded under the frame is its own")
		for Row in [[&_LLM_NavEventOwnerTerminalRouteGeneration, 0], [&_LLM_NavEventOwnerTerminalRouteNextLayout, 1]]
			_LNLB_With(Row[1], Row[2], () => _LNLB_Refused("The genuine registration and held-query receipts changed.", Prune,
				"a counter from before the registration"))
		_LOCH_Equal(1, Prune.Call())
		Scope["complete"].Call()
	}
}
_LOCH_Case("first", _LNCC_First)

_LNCC_Again() {
	global _LLM_NavEventOwnerTerminalRouteNextRecipe
	_LNLB_Loader("export", "ErgoptiNav_RegisterTerminalRoutes")
	_LNLB_With(&_LLM_NavEventOwnerTerminalRouteNextRecipe, 0, () => (
		_LOCH_Equal(1, _LNLB_Refresh(), "a stopped library holds no recipe"),
		_LOCH_Equal(1, _LLM_NavEventOwnerTerminalRouteRecipes.Has(1), "the first number comes again"),
		_LNLB_Stopped()))
}
_LOCH_Case("again", _LNCC_Again)





; ====================================
; ====================================
; ======= 2/ Numbers and lists =======
; ====================================
; ====================================
; The numbers of a refused registration are spent all the same.
_LNCC_Spent() {
	global _LLM_NavEventOwnerTerminalRouteNextRecipe
	First := _LLM_NavEventOwnerTerminalRouteNextRecipe
	_LNLB_Registers(-1)
	_LNLB_InFrame(0, Refused)
	Refused(Scope, Frame, Candidate) {
		_LOCH_Equal(-1, _LNLB_Register(Scope, Frame, Candidate))
		_LNLB_Refused("The registration scope cannot certify its final closure.", Scope["complete"], "a refused registration")
	}
	Last := _LLM_NavEventOwnerTerminalRouteNextRecipe
	_LNLB_With(&_LLM_NavEventOwnerTerminalRouteNextRecipe, First,
		() => _LNLB_Refused(_LNCC_Withdrawn, () => _LNLB_InOpen((*) => 0), "numbers that go back"))
	_LNLB_InOpen((Scope, Frame) => _LNLB_With(&_LLM_NavEventOwnerTerminalRouteNextRecipe, Last - 1,
		() => _LNLB_Refused("A historical terminal recipe identity cannot be reissued.", () => _LNLB_Seal(Scope, Frame))))
	_LNLB_Stopped()
}
_LOCH_Case("spent", _LNCC_Spent)

; A frame with its own port spends its numbers only while the library may hold rows.
_LNCC_Ported() {
	global _LLM_NavEventOwnerTerminalRouteNextRecipe
	First := _LLM_NavEventOwnerTerminalRouteNextRecipe
	Complete := (Scope, *) => (Scope["custom"].Call(), Scope["complete"].Call())
	Rewound := (Body) => _LNLB_With(&_LLM_NavEventOwnerTerminalRouteNextRecipe, First, Body)
	Open := () => _LNLB_InOpen((*) => 0)
	_LNLB_InFrame(0, Complete)
	_LNLB_Loader("export", "ErgoptiNav_RegisterTerminalRoutes")
	Rewound(Open)
	_LNLB_InFrame(0, Complete)
	Rewound(() => _LNLB_Refused(_LNCC_Withdrawn, Open, "once the library may hold rows"))
	_LNLB_Stopped()
}
_LOCH_Case("ported", _LNCC_Ported)

; Only the list of an acknowledged registration releases the rows registered before it.
_LNCC_Lists() {
	_LOCH_Equal(1, _LNLB_Refresh())
	_LNLB_Registers(-1), _LNLB_Holds(0, 0)
	_LNLB_InFrame(0, Listed.Bind(_LNLB_Register, "a refused registration"))
	_LNLB_InFrame(0, Listed.Bind((Scope, *) => Scope["custom"].Call(), "a port's own registration"))
	_LNLB_Registers(0), _LNLB_Holds(0, 1, 0)
	_LNLB_InFrame(0, (Scope, Frame, Candidate) => (
		_LNLB_Register(Scope, Frame, Candidate), Frame["recipes"][0] := Map(),
		_LNLB_Refused("The genuine held-query row is unknown or duplicated.", () => Scope["held"].Call(Buffer(512, 0)), "recipe zero"),
		Frame["recipes"].Delete(0)))
	_LNLB_Stopped()
	Listed(Register, Label, Scope, Frame, Candidate) {
		Register(Scope, Frame, Candidate)
		_LNLB_Refused("The original held-query output lifetime is invalid.", () => Scope["held"].Call(_LNCC_Buffer(512, 0)))
		_LOCH_Equal(0, Scope["held"].Call(Buffer(512, 0))["count"], Label)
		_LOCH_Equal(16, Scope["protected"].Call()["recipes"].Length, Label . " protects every row")
	}
}
class _LNCC_Buffer extends Buffer {
}
_LOCH_Case("lists", _LNCC_Lists)

; A registered layout is known by its model and its number: a note beside them changes neither.
_LNCC_Noted() {
	Port := Map("terminal_route_source", (*) => _LNLB_Source(1), "register_terminal_routes", Register,
		"list_terminal_held_recipes", (*) => Map("status", 0, "count", 0))
	_LOCH_Equal(1, LLM_NavEventOwner_RefreshTerminalRoutes(Port))
	_LOCH_Equal("", _LNLB_Errors())
	_LNLB_Stopped()
	Register(*) {
		_LLM_NavEventOwnerTerminalRouteModels[ObjPtr(_LNLB_Model)]["note"] := 1
		return 0
	}
}
_LOCH_Case("noted", _LNCC_Noted)

; Runs ``Body`` and answers every bound function it called, but those of the layout.
_LNCC_Bound(Body) {
	Seen := Map(), Prototype := BoundFunc.Prototype
	Prototype.DefineProp("Call", {Call: (This, Args*) => (Seen[This] := true, Func.Prototype.Call.Call(This, Args*))})
	try Body.Call()
	finally Prototype.DeleteProp("Call")
	for Name in ["current", "read"]
		if Seen.Has(_LNLB_Layout.Source[Name])
			Seen.Delete(_LNLB_Layout.Source[Name])
	return Seen
}

; A guard that somebody made answer yes no longer vouches for anything.
_LNCC_Vouched() {
	_LNLB_InFrame(0, Sealed)
	Witness := 0
	Guards := _LNCC_Bound(() => _LOCH_Equal(1, _LNLB_Refresh(1)))
	for , Admission in _LLM_NavEventOwnerTerminalRouteRecipes
		if Admission["recipe"] is Map
			Route := Admission["route"].Clone(), Issued := Admission
	Snapshot := Map("status", 0, "owner", _LLM_NavEventOwnerTerminalRouteOwner, "route_generation", Issued["generation"],
		"route_layout_id", Issued["layout_id"], "route", Route, "composition_before", Map("dead_key_id", 0),
		"event", Map("origin", 1, "key_up", 0, "repeat", 0, "vk", 0, "scan", Route["code"]))
	Stamp := _LNLB_Loader.Bind("stamp_historical", Snapshot)
	Step := _LNLB_Loader.Bind("step_historical", Map("snapshot", Snapshot, "state", KEYLAYOUT_NEUTRAL_STATE))
	Snapshot["admission_stamp"] := Stamp()
	_LOCH_Equal(KEYLAYOUT_NEUTRAL_STATE, Step()["Next"])
	Refused := 0
	for Guard in Guards
		_LNLB_Replaced(Guard, Ask)
	_LOCH_Equal(1, Refused, "the row answers for its own witness")
	_LNLB_Stopped()
	Ask() {
		if Stamp()
			return
		Refused += 1
		_LNLB_Refused("The historical terminal admission was withdrawn.", Step)
	}
	Sealed(Scope, Frame, *) {
		Current := _LNLB_Loader.Bind("digit_current", Frame), Asked := 0
		for Guard in _LNCC_Bound(() => (Scope["guard"].Call(), Current())) {
			_LNLB_Replaced(Guard, () => _LOCH_Equal(0, Current(), "guard " . Asked))
			Asked += 1
		}
		_LOCH_Equal(3, Asked, "two guards of the number row and the witness of the candidate")
		_LOCH_Equal(1, Current())
	}
}
_LOCH_Case("vouched", _LNCC_Vouched)

; A receipt is of the row it names whole: each part left out makes it nobody's, even where the part is one.
_LNCC_Stamped() {
	global _LLM_NavEventOwnerTerminalRouteOwner, _LLM_NavEventOwnerTerminalRouteGeneration
	_LNLB_With(&_LLM_NavEventOwnerTerminalRouteOwner, 1, () => _LNLB_With(&_LLM_NavEventOwnerTerminalRouteGeneration, 0, Run))
	Run() {
		_LOCH_Equal(1, _LNLB_Refresh())
		for , Admission in _LLM_NavEventOwnerTerminalRouteRecipes
			Route := Admission["route"].Clone()
		Snapshot := Map("status", 0, "owner", 1, "route_generation", 1, "route_layout_id", 1, "route", Route)
		_LOCH_Equal(true, _LNLB_Loader("stamp_historical", Snapshot) > 0, "the whole receipt")
		for Name in ["status", "owner", "route_generation", "route_layout_id", "route"] {
			Part := Snapshot.Clone(), Part.Delete(Name)
			_LOCH_Equal(0, _LNLB_Loader("stamp_historical", Part), "without its " . Name)
		}
		_LNLB_Stopped()
	}
	Payload := _LNCC_Map("snapshot", Map(), "state", KEYLAYOUT_NEUTRAL_STATE)
	_LNLB_Refused("The historical terminal step has no original owner.", () => _LNLB_Loader("step_historical", Payload), "a map of another kind")
}
class _LNCC_Map extends Map {
}
_LOCH_Case("stamped", _LNCC_Stamped)

; A frame admits its rows once, even a single one.
_LNCC_Once() {
	global _LLM_NavEventOwnerTerminalRouteGeneration
	_LNLB_InOpen(Body)
	_LNLB_Stopped()
	Body(Scope, Frame) {
		Scope["capture_digit_source"].Call()
		Frame["generation"] := _LLM_NavEventOwnerTerminalRouteGeneration += 1
		Candidate := _LLM_NavEventOwnerTerminalRouteBuild(_LNLB_Source(0), Frame["generation"], Frame, Scope["guard"])
		Kept := Candidate["routes"][1]["recipe_id"], Candidate["routes"].Length := 1
		Candidate["recipes"] := Map(Kept, Candidate["recipes"][Kept])
		Frame["candidate"] := Candidate
		Scope["seal_candidate"].Call(), Scope["custom"].Call(), Scope["complete"].Call()
		_LNLB_Refused("A retired historical row cannot be admitted again.", Scope["complete"])
	}
}
_LOCH_Case("once", _LNCC_Once)





; ============================
; ============================
; ======= 3/ Uncertain =======
; ============================
; ============================
; Whether a frame ``Body`` ran in is retained once it closed, then releases it.
_LNCC_Retains(Body) {
	_LNLB_InFrame(0, Body)
	Retained := false
	try _LNLB_InOpen((*) => 0)
	catch Error as Err
		_LOCH_Equal(_LNCC_NotIssued, Err.Message), Retained := true
	_LNLB_Stopped()
	return Retained
}

; A source that changes once the boundary is chosen leaves the frame uncertain.
_LNCC_Changed() {
	Change := (Name, Frame, Value) => Name == "layout" ? _LNLB_Layout.Current := Value
		: Frame["digit_source"]["mode"] := (Value ? "native" : "other")
	for Name, Message in Map("layout", "The original canonical source changed during registration.",
			"number row", "The original direct-digit source changed during registration.")
		for Chosen in [false, true]
			_LOCH_Equal(Chosen, _LNCC_Retains(Body.Bind(Name, Message, Chosen)), Name . ", boundary chosen " . Chosen)
	Body(Name, Message, Chosen, Scope, Frame, *) {
		if Chosen
			Scope["custom"].Call()
		Change(Name, Frame, false)
		_LNLB_Refused(Message, Scope["guard"], Name)
		if Name == "layout"
			_LNLB_Refused("The historical frame request was not genuinely issued.",
				() => _LNLB_Loader("frame_held", Map("frame", Frame, "buffer", Buffer(512, 0))), "a frame that lost its layout")
		Change(Name, Frame, true)
	}
}
_LOCH_Case("changed", _LNCC_Changed)

; The captured layout answers for a frame only as it was captured.
_LNCC_Watched() {
	_LNLB_InFrame(0, Body)
	Body(Scope, *) {
		Source := _LNLB_Layout.Source, Guard := Source["current"]
		Refused := (Label) => _LNLB_Refused("The original canonical source changed during registration.", Scope["guard"], Label)
		Source.DefineProp("Seen", {Value: 1}), Refused("an observed capture"), Source.DeleteProp("Seen")
		_LNLB_Replaced(Guard, () => Refused("an answer of somebody else"))
		Scope["guard"].Call()
	}
}
_LOCH_Case("watched", _LNCC_Watched)

_LNCC_Digits() {
	global _LNLB_Row10
	_LNLB_InOpen(Open)
	_LNLB_InFrame(0, Sealed)
	Open(Scope, Frame) {
		_LOCH_Equal(1, _LNLB_Loader("digit_current", Frame), "nothing is captured yet")
		Frame["native_attempted"] := true
		_LOCH_Equal(0, _LNLB_Loader("digit_current", Frame), "nor may anything be registered")
	}
	Sealed(Scope, Frame, Candidate) {
		_LOCH_Equal(1, _LNLB_Loader("digit_current", Frame))
		Candidate.DefineProp("Seen", {Value: 1})
		_LOCH_Equal(0, _LNLB_Loader("digit_current", Frame), "an observed candidate")
		Candidate.DeleteProp("Seen")
		_LNLB_Row10.Mode := () => "symbols"
		Scope["guard"].Call()
		_LOCH_Equal(0, _LNLB_Loader("digit_current", Frame), "another choice of number row")
		_LNLB_Row10.Mode := () => "native"
	}
}
_LOCH_Case("digits", _LNCC_Digits)

; A layout that asks the loader while its own frame is being issued.
_LNCC_Constructing() {
	Answers := ""
	_LNLB_Layout.DefineProp("Current", {Get: (*) => (Answers .= _LNLB_Loader("allows_native_admission"), true)})
	_LNLB_InOpen((*) => (_LOCH_Equal("0", Answers, "no start while a frame is being issued"),
		_LOCH_Equal(1, _LNLB_Loader("allows_native_admission"), "an issued one")))
	_LNLB_Layout.DefineProp("Current", {Value: true})
}
_LOCH_Case("constructing", _LNCC_Constructing)





; ===========================
; ===========================
; ======= 4/ Releases =======
; ===========================
; ===========================
; Tells when nothing keeps it any more.
class _LNCC_Witness {
	__New(Told) {
		this.Told := Told
	}
	__Delete() => this.Told.Push(1)
}

_LNCC_Released() {
	global _LLM_NavEventOwnerTerminalRouteUnknown
	Told := []
	_LNLB_InOpen((Scope, Frame) => Frame["witness"] := _LNCC_Witness(Told))
	_LOCH_Equal(1, Told.Length, "a closed frame is released")
	_LLM_NavEventOwnerTerminalRouteUnknown := Map("witness", _LNCC_Witness(Told))
	_LNLB_InStop((*) => 0)
	_LLM_NavEventOwnerTerminalRouteUnknown := 0
	_LOCH_Equal(2, Told.Length, "so is the frame of a closed stop")
}
_LOCH_Case("released", _LNCC_Released)

; A stop answers for the retained frame alone.
_LNCC_Foreign() {
	global _LLM_NavEventOwnerTerminalRouteUnknown, _LLM_NavEventOwnerTerminalRouteModels
	_LNLB_InFrame(0, (Scope, Frame, *) => _LNLB_Loader("retain_frame", Frame))
	for Uncertain in [Map(), 1]
		_LNLB_InStop(Exchanged.Bind(Uncertain))
	_LNLB_With(&_LLM_NavEventOwnerTerminalRouteUnknown, Map(), () => _LNLB_InStop(
		(Scope) => _LNLB_Refused("The retained native registration lifetime changed.", Scope["native"], "another frame")))
	Models := _LLM_NavEventOwnerTerminalRouteModels, Foreign := _LLM_NavEventOwnerTerminalRouteModels := Map()
	_LOCH_Equal("", _LOCH_Take(), "no refused stop reaches the library")
	_LNLB_Stopped()
	_LOCH_Equal(true, Foreign == _LLM_NavEventOwnerTerminalRouteModels, "models the frame did not own stay")
	Exchanged(Uncertain, Scope) {
		_LNLB_With(&_LLM_NavEventOwnerTerminalRouteUnknown, Uncertain,
			() => _LNLB_Refused("The original native stop scope was withdrawn.", Scope["native"], "uncertain " . Type(Uncertain)))
	}
}
_LOCH_Case("foreign", _LNCC_Foreign)

_LOCH_RunAll()
