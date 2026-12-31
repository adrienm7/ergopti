; tests/unit/ai/nav_event_owner/terminal/test_terminal_route_build.ahk

; ==============================================================================
; MODULE: Terminal Route Build
; DESCRIPTION:
; Which routes one layout source becomes, which keys stay unconverted and why,
; and that the registration is checked around every borrowed callback.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===================================
; ===================================
; ======= 1/ Source ownership =======
; ===================================
; ===================================
_LNQB_Build(Source, Generation := 1, Args*) {
	return _LLM_NavEventOwnerTerminalRouteBuild(Source, Generation, Args*)
}

_LNQB_AssertBuild(Expected, Source, Message, Generation := 1) {
	_LNQF_AssertRefused(Expected, _LNQB_Build.Bind(Source, Generation), Message)
}

_LNQB_OwnershipCase() {
	Refused := "Terminal route source ownership is invalid."
	Source := Map("active", 0, "caps", 0)
	for Value in [0, "source", [0, 0]]
		_LNQB_AssertBuild(Refused, Value, "a source is a Map")
	for Name in ["active", "caps"] {
		_LNQB_AssertBuild(Refused, _LNQF_Without(Source, Name), "without " . Name)
		for Value in [-1, 2, "0", 0.0]
			_LNQB_AssertBuild(Refused, _LNQF_Copy(Source, Name, Value), Name . " <" . Value . ">")
	}
	for Generation in [0, -1, "1", 1.0]
		_LNQB_AssertBuild(Refused, Source, "generation <" . Generation . ">", Generation)
	Incomplete := "The authoritative KLE source is incomplete."
	for Name in ["model", "layout_name", "keys", "composition_state", "capture", "eligible"]
		_LNQB_AssertBuild(Incomplete, _LNQF_Without(_LNQB_Source(), Name), "without " . Name)
	Malformed := "The authoritative KLE source is malformed."
	for Row in [["model", 0], ["keys", 0], ["layout_name", 5], ["layout_name", ""], ["composition_state", 0],
			["capture", 0], ["eligible", 0], ["capture", {}], ["eligible", {}]]
		_LNQB_AssertBuild(Malformed, _LNQB_Source(Row*), Row[1] . " <" . Type(Row[2]) . ">")
}
Test("terminal route build: a source names its whole layout", () => _LNQF_WithState(_LNQB_OwnershipCase))

_LNQB_ScanCase() {
	Refused := "The authoritative KLE scan identity is malformed."
	Never := (*) => false
	for Key in ["SC10", "SC0101", "XC010", "SC01G", " SC010", 16, ""]
		_LNQB_AssertBuild(Refused, _LNQB_Source("keys", Map(Key, 0), "eligible", Never), "key <" . Key . ">")
	Keys := Map("SC1FF", 0, "sc00f", 0, "SC001", 0)
	Built := _LNQB_Build(_LNQB_Source("keys", Keys, "eligible", Never))
	_LNQB_AssertReasons(Built, ["SC001:base:another owner", "SC001:Shift:another owner", "sc00f:base:another owner",
		"sc00f:Shift:another owner", "SC1FF:base:another owner", "SC1FF:Shift:another owner"])
	_LNQB_AssertReasons(_LNQB_Build(_LNQB_Source("keys", Map())), [])
}
Test("terminal route build: keys are read in scan order", () => _LNQF_WithState(_LNQB_ScanCase))

; The reasons a build adds to the cohorts no build ever converts.
_LNQB_AssertReasons(Built, Added) {
	Expected := ["CapsLock", "AltGr", "dead-key sequences", "tap-hold transforms",
		"shortcut chords", "prefix layers", "direct-digit overrides", "pre-registration holds"]
	Expected.Push(Added*)
	Seen := ""
	for Reason in Built["unconverted"]
		Seen .= Reason . "`n"
	Wanted := ""
	for Reason in Expected
		Wanted .= Reason . "`n"
	AssertEqual(Wanted, Seen, "unconverted cohorts")
}





; =================================
; =================================
; ======= 2/ Natural routes =======
; =================================
; =================================
; The sixteen natural modifier routes, as [virtual key, modifier bit, scan code].
_LNQB_AssertNatural(Built, FirstId, Generation, Layout) {
	Rows := [[0xA2, 0x01, 0x01D], [0xA3, 0x02, 0x11D], [0xA4, 0x04, 0x038], [0xA5, 0x08, 0x138],
		[0xA0, 0x10, 0x02A], [0xA1, 0x20, 0x036], [0x5B, 0x40, 0x15B], [0x5C, 0x80, 0x15C]]
	for Index, Row in Rows {
		Scan := [2, Row[3], 0, Row[3]], Virtual := [1, Row[1], Row[1], 0]
		for Offset, Expected in [Scan, Virtual] {
			Position := Index * 2 - 2 + Offset
			Route := Built["routes"][Position]
			for Name, Value in Map("recipe_id", FirstId + Position - 1, "route_id", Position, "axis", Expected[1],
					"code", Expected[2], "target_vk", Expected[3], "target_scan", Expected[4], "kind", 4,
					"required_modifiers", 0, "effective_modifiers_lr", Row[2])
				AssertEqual(Value, Route[Name], "natural route " . Position . " " . Name)
			_LNQB_AssertAdmission(Built, Route, Generation, Layout)
			AssertEqual(4, Built["recipes"][Route["recipe_id"]].Count)
			AssertEqual(0, Built["recipes"][Route["recipe_id"]]["recipe"])
		}
	}
}

_LNQB_AssertAdmission(Built, Route, Generation, Layout) {
	Admission := Built["recipes"][Route["recipe_id"]]
	AssertTrue(Admission["route"] != Route, "an admission keeps its own copy")
	AssertTrue(_LLM_NavEventOwnerTerminalRegistrationRefsCurrent(Admission["route"], Route))
	AssertEqual(Generation, Admission["generation"])
	AssertEqual(Layout, Admission["layout_id"])
}

_LNQB_InactiveCase() {
	Built := _LNQB_Build(Map("active", 0, "caps", 0), 7)
	AssertEqual(4, Built.Count)
	AssertEqual(1, Built["layout_id"], "no layout is active")
	AssertEqual(16, Built["routes"].Length)
	AssertEqual(16, Built["recipes"].Count)
	_LNQB_AssertNatural(Built, 1, 7, 1)
	_LNQB_AssertReasons(Built, ["KLE base inactive"])
	AssertEqual(1, _LNQB_Build(_LNQB_Source("active", 0))["layout_id"], "an inactive model has no layout")
	for Active in [0, 1] {
		Built := _LNQB_Build(_LNQB_Source("active", Active, "caps", 1))
		AssertEqual(16, Built["routes"].Length, "CapsLock leaves the natural routes")
		AssertEqual(Active + 1, Built["layout_id"])
		_LNQB_AssertReasons(Built, ["CapsLock active at registration"])
	}
	Built := _LNQB_Build(_LNQB_Source("composition_state", "acute"), 3)
	AssertEqual(2, Built["layout_id"])
	_LNQB_AssertNatural(Built, 65, 3, 2)
	AssertEqual(16, Built["recipes"].Count)
	_LNQB_AssertReasons(Built, ["KLE composition active at registration"])
}
Test("terminal route build: a layout that cannot type keeps the natural modifiers",
	() => _LNQF_WithState(_LNQB_InactiveCase))





; ================================
; ================================
; ======= 3/ Layout routes =======
; ================================
; ================================
_LNQB_LayoutCase() {
	Source := _LNQB_Source(), Asked := []
	Capture := Source["capture"]
	Source["capture"] := (Args*) => (Asked.Push(Args), Capture.Call(Args*))
	Built := _LNQB_Build(Source, 5)
	_LNQB_AssertNatural(Built, 1, 5, 2)
	AssertEqual(20, Built["routes"].Length)
	AssertEqual(20, Built["recipes"].Count)
	for Index, Row in [[0x10, 1, 0, 0], [0x10, 1, 4, 1], [0x11, 2, 0, 0], [0x11, 1, 4, 1]] {
		Route := Built["routes"][16 + Index]
		for Name, Value in Map("recipe_id", 16 + Index, "route_id", 16 + Index, "axis", 2, "code", Row[1],
				"kind", Row[2], "required_modifiers", Row[3], "effective_modifiers_lr", 0, "target_vk", 0, "target_scan", 0)
			AssertEqual(Value, Route[Name], "layout route " . Index . " " . Name)
		_LNQB_AssertAdmission(Built, Route, 5, 2)
		AssertEqual(Source["model"], Built["recipes"][16 + Index]["recipe"]["model"])
		AssertEqual(Row[4], Asked[Index][2], "Shift is captured in turn")
		AssertEqual(0, Asked[Index][3] + Asked[Index][4], "no CapsLock and no Option")
	}
	AssertEqual(6, Asked.Length)
	_LNQB_AssertReasons(Built, ["SC012:base:dead", "SC012:Shift:dead"])
	Built := _LNQB_Build(_LNQB_Source("eligible", (Sc, Shift) => Sc == "SC010" && !Shift))
	AssertEqual(17, Built["routes"].Length, "another owner keeps its keys")
	_LNQB_AssertReasons(Built, ["SC010:Shift:another owner", "SC011:base:another owner", "SC011:Shift:another owner",
		"SC012:base:another owner", "SC012:Shift:another owner"])
	Built := _LNQB_Build(_LNQB_Source("keys", Map("SC01D", 0, "SC15C", 0, "SC01C", 0), "eligible", (*) => false))
	_LNQB_AssertReasons(Built, ["SC01C:base:another owner", "SC01C:Shift:another owner",
		"SC01D:natural modifier identity", "SC15C:natural modifier identity"])
}
Test("terminal route build: a text key becomes one route a level", () => _LNQF_WithState(_LNQB_LayoutCase))

_LNQB_RecipeCase() {
	Source := _LNQB_Source()
	Capture := Source["capture"]
	Recipe := Capture.Call("SC010", 0, false, false)
	; One key, so that no other one is refused in its place.
	Source["keys"] := Map("SC010", Source["keys"]["SC010"])
	for Value in [0, _LNQF_Without(Recipe, "model"), _LNQF_Copy(Recipe, "model", 0),
			_LNQF_Copy(Recipe, "model", Recipe["model"].Clone()), _LNQF_Copy(Recipe, "layout_id", "other"),
			_LNQF_Without(Recipe, "layout_id"), _LNQF_Copy(Recipe, "scan", "SC011"), _LNQF_Without(Recipe, "scan")] {
		Source["capture"] := _LNQB_Answer.Bind(Value)
		_LNQB_AssertBuild("KLE registration changed its model during capture.", Source, "recipe " . A_Index)
	}
	; A layout may be named by a number, which a recipe without a layout does not name.
	Source["capture"] := _LNQB_Answer.Bind(_LNQF_Without(Recipe, "layout_id"))
	for Name in ["1", "0"] {
		Source["layout_name"] := Name
		_LNQB_AssertBuild("KLE registration changed its model during capture.", Source, "a recipe without the layout named " . Name)
	}
}

Test("terminal route build: a captured recipe names the source layout and key", () => _LNQF_WithState(_LNQB_RecipeCase))

; The registration is checked before and after each callback the source owns.
_LNQB_GuardOrderCase() {
	Events := "", Source := _LNQB_Source(), Capture := Source["capture"]
	Source["capture"] := (Args*) => (Events .= "C", Capture.Call(Args*))
	Source["eligible"] := (*) => (Events .= "E", true)
	_LNQB_Build(Source, 1, 0, () => Events .= "g")
	Short := RegExReplace(Events, "g+", "g")
	AssertEqual("g", SubStr(Short, 1, 1), "nothing is read before the first check")
	Calls := 0
	Loop Parse, Short {
		if A_LoopField == "g"
			continue
		Calls += 1
		AssertEqual("g" . A_LoopField . "g", SubStr(Short, A_Index - 1, 3), "callback " . Calls)
	}
	AssertEqual(12, Calls, "six levels ask and capture once")
	Refusals := 0, Checks := StrLen(Events) - Calls
	Loop Checks {
		Left := A_Index, Events := ""
		Refusals += _LNQF_Refusal(() => _LNQB_Build(Source, 1, 0, Countdown)) == "withdrawn " . A_Index
		AssertEqual("g", SubStr(Events, -1), "a refused check runs nothing more")
	}
	AssertEqual(Checks, Refusals, "every check can stop the build")
	Countdown() {
		Events .= "g"
		if StrLen(StrReplace(StrReplace(Events, "C"), "E")) == Left
			throw Error("withdrawn " . Left)
	}
}
Test("terminal route build: a withdrawn registration stops the build", () => _LNQF_WithState(_LNQB_GuardOrderCase))





; ================================
; ================================
; ======= 4/ Issued frames =======
; ================================
; ================================

_LNQB_AssertDigits(Built, Cell, Generation) {
	First := Built["routes"].Length - 10
	Loop 10 {
		Route := Built["routes"][First + A_Index]
		for Name, Value in Map("route_id", First + A_Index, "axis", 2, "code", A_Index + 1, "kind", 6,
				"required_modifiers", 0, "effective_modifiers_lr", 0, "target_vk", 0, "target_scan", 0)
			AssertEqual(Value, Route[Name], "digit " . A_Index . " " . Name)
		Admission := Built["recipes"][Route["recipe_id"]]
		_LNQB_AssertAdmission(Built, Route, Generation, Built["layout_id"])
		AssertEqual(5, Admission.Count)
		AssertEqual(0, Admission["recipe"])
		AssertTrue(Admission["binding"] != Cell["rows"][A_Index + 1], "a binding is copied")
		AssertEqual(Cell["rows"][A_Index + 1]["digit"], Admission["binding"]["digit"])
	}
}

_LNQB_DigitCase() {
	Cell := _LNQB_DigitCell(), Frame := Map("digit_source", Cell), Guard := (*) => 0
	for Source in [Map("active", 0, "caps", 0), _LNQB_Source("composition_state", "acute"), _LNQB_Source()] {
		Built := _LNQB_Build(Source, 4, Frame, Guard)
		AssertEqual(A_Index == 3 ? 30 : 26, Built["routes"].Length, "digits join source " . A_Index)
		AssertEqual(Built["routes"].Length, Built["recipes"].Count)
		_LNQB_AssertDigits(Built, Cell, 4)
	}
	Inactive := Map("active", 0, "caps", 0)
	for Other in [_LNQB_DigitCell("mode", "symbols"), _LNQB_DigitCell("factory", 0)]
		AssertEqual(16, _LNQB_Build(Inactive, 1, Map("digit_source", Other), Guard)["routes"].Length, "no direct digit")
	AssertEqual(16, _LNQB_Build(Inactive, 1, Frame)["routes"].Length, "an unguarded frame owns no digit")
	Keys := Map()
	for Sc in ["SC001", "SC002", "SC00B", "SC00C"]
		Keys[Sc] := 0
	Built := _LNQB_Build(_LNQB_Source("keys", Keys, "eligible", (*) => false), 1, Frame, Guard)
	_LNQB_AssertReasons(Built, ["SC001:base:another owner", "SC001:Shift:another owner",
		"SC002:base:direct-digit source, output unconverted", "SC002:Shift:another owner",
		"SC00B:base:direct-digit source, output unconverted", "SC00B:Shift:another owner",
		"SC00C:base:another owner", "SC00C:Shift:another owner"])
}
Test("terminal route build: direct digits replace the unshifted number row", () => _LNQF_WithState(_LNQB_DigitCase))

_LNQB_FrameCase() {
	global _LLM_NavEventOwnerTerminalRouteModels
	Frame := Map(), Source := _LNQB_Source()
	Key := ObjPtr(Source["model"])
	_LNQB_Build(Map("active", 0, "caps", 0), 1, Frame)
	AssertEqual(1, Frame.Count, "an inactive source allocates no model")
	AssertEqual(0, Frame["build_model_key"])
	_LNQB_Build(_LNQF_Copy(Source, "active", 0), 1, Frame)
	AssertEqual(0, Frame["build_model_key"], "an inactive model is not allocated")
	_LNQB_Build(Source, 1, Frame)
	AssertEqual(Key, Frame["build_model_key"])
	AssertEqual(_LLM_NavEventOwnerTerminalRouteModels[Key], Frame["build_model_cell"])
	AssertEqual(2, Frame["build_model_fields"]["id"])
	AssertTrue(Frame["build_model_fields"] != Frame["build_model_cell"], "the fields are a copy")
	_LLM_NavEventOwnerTerminalRouteModels[Key].DefineProp("Get", {Call: (*) => 0})
	_LNQF_AssertRefused("The allocated terminal model identity is malformed.", _LNQB_Build.Bind(Source, 1, Map()))
}
Test("terminal route build: a frame keeps the model its build allocated", () => _LNQF_WithState(_LNQB_FrameCase))
