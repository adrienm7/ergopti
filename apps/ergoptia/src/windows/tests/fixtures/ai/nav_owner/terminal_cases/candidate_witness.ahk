; tests/fixtures/ai/nav_owner/terminal_cases/candidate_witness.ahk

; ==============================================================================
; MODULE: Terminal Candidate Witness
; DESCRIPTION:
; Which built candidates are admitted before a registration callback can see
; them, what each refusal names and which later change the witness detects.
; ==============================================================================

#Requires AutoHotkey v2.0





; =============================
; =============================
; ======= 1/ Candidates =======
; =============================
; =============================
; What one witness is issued from: the build of the replay layout with ten
; direct digits, its digit cell and the canonical source of that layout.
_LNQC_Parts() {
	global _LLM_NavEventOwnerTerminalRouteNextRecipe
	; Each candidate starts at recipe 1, so a case names its recipes by position.
	_LLM_NavEventOwnerTerminalRouteNextRecipe := 0
	Cell := _LNQB_DigitCell()
	Candidate := _LLM_NavEventOwnerTerminalRouteBuild(_LNQB_Source(), 1, Map("digit_source", Cell), (*) => 0)
	Parts := {Candidate: Candidate, Routes: Candidate["routes"], Recipes: Candidate["recipes"],
		Reasons: Candidate["unconverted"], Cell: Cell, Canonical: KeylayoutEmulation_CaptureCanonicalSource()}
	; The build keeps copies of the rows; the witness wants the rows themselves equal.
	for Id, Admission in Parts.Recipes
		if Admission.Has("binding")
			Admission["binding"] := Cell["rows"][Admission["route"]["code"]].Clone()
	Parts.Capture := () => _LLM_NavEventOwnerCaptureTerminalCandidate(Parts.Candidate, Parts.Cell, Parts.Canonical)
	return Parts
}

; Sets one field of the route at ``Position`` and of its admission alike.
_LNQC_SetRoute(Parts, Position, Name, Value) {
	Route := Parts.Routes[Position]
	for Target in [Route, Parts.Recipes[Route["recipe_id"]]["route"]]
		Target[Name] := Value
}

_LNQC_AssertRefused(Expected, Changes, Prefix := "") {
	for Name, Change in Changes {
		Parts := _LNQC_Parts()
		Change.Call(Parts)
		_LNQF_AssertRefused(Expected, Parts.Capture, Prefix . Name)
	}
}

_LNQC_AdmittedCase() {
	Parts := _LNQC_Parts()
	AssertEqual(30, Parts.Routes.Length, "setup: natural, layout and digit routes")
	Witness := (Parts.Capture)()
	AssertTrue(Witness is BoundFunc)
	AssertEqual(1, Witness.Call())
	Inactive := _LLM_NavEventOwnerTerminalRouteBuild(Map("active", 0, "caps", 0), 1)
	Native := Map("mode", "native", "factory", 0, "rows", Map())
	AssertEqual(1, _LLM_NavEventOwnerCaptureTerminalCandidate(Inactive, Native).Call(), "natural routes need no layout")
	Inactive["routes"].Length := 1
	Loop 15
		Inactive["recipes"].Delete(Inactive["routes"][1]["recipe_id"] + A_Index)
	AssertEqual(1, _LLM_NavEventOwnerCaptureTerminalCandidate(Inactive, Native).Call(), "one route is enough")
}
Test("terminal candidate witness: a complete build is witnessed", () => _LNQF_WithState(_LNQC_AdmittedCase))

_LNQC_ShapeCase() {
	Observed(Value) {
		Value.DefineProp("Seen", {Value: 1})
		return Value
	}
	_LNQC_AssertRefused("The pending terminal candidate has an invalid shape.", Map(
		"no candidate", (P) => P.Candidate := 0, "no digit cell", (P) => P.Cell := 0,
		"no routes", (P) => P.Candidate.Delete("routes"), "routes in a Map", (P) => P.Candidate["routes"] := Map(),
		"observed routes", (P) => Observed(P.Routes), "derived routes", (P) => ObjSetBase(P.Routes, _LNQC_List.Prototype), "no reasons", (P) => P.Candidate.Delete("unconverted"),
		"observed reasons", (P) => Observed(P.Reasons), "no recipes", (P) => P.Candidate["recipes"] := []))
	_LNQC_AssertRefused("The pending terminal candidate is incomplete.", Map(
		"no route", (P) => (P.Candidate["routes"] := [], P.Candidate["recipes"] := Map()),
		"a recipe too many", (P) => P.Recipes[999] := Map(), "a recipe too few", (P) => P.Recipes.Delete(1)))
	_LNQC_AssertRefused("A pending native descriptor is not a plain Map.", Map("no route", (P) => P.Routes[2] := 5))
	_LNQC_AssertRefused("A pending recipe identity is invalid or duplicated.", Map(
		"text", (P) => P.Routes[1]["recipe_id"] := "1", "zero", (P) => _LNQC_Rekey(P, 0),
		"negative", (P) => _LNQC_Rekey(P, -1), "unknown", (P) => P.Routes[1]["recipe_id"] := 999,
		"missing", (P) => P.Routes[1].Delete("recipe_id"), "repeated", (P) => P.Routes[2] := P.Routes[1]))
	_LNQC_AssertRefused("A pending admission does not retain its exact native descriptor.", Map(
		"no admission", (P) => P.Recipes[1] := 5, "no route", (P) => P.Recipes[1].Delete("route"),
		"another route", (P) => P.Recipes[1]["route"]["code"] := 9))
	_LNQC_AssertRefused("A pending coverage explanation is not text.", Map("a number", (P) => P.Reasons[3] := 5))
}

class _LNQC_List extends Array {
}

; Moves the first admission under another identity.
_LNQC_Rekey(Parts, Id) {
	Parts.Recipes[Id] := Parts.Recipes[1], Parts.Recipes.Delete(1)
	Parts.Routes[1]["recipe_id"] := Id
}
Test("terminal candidate witness: a candidate has one admission a route", () => _LNQF_WithState(_LNQC_ShapeCase))

_LNQC_FamilyCase() {
	Kinds := Map()
	for Kind in [0, 7, "4"]
		Kinds["kind <" . Kind . ">"] := _LNQC_SetKind.Bind(Kind)
	Kinds["no kind"] := (P) => (P.Routes[1].Delete("kind"), P.Recipes[1]["route"].Delete("kind"))
	_LNQC_AssertRefused("A pending canonical admission has an invalid route kind.", Kinds)
	_LNQC_AssertRefused("A pending model recipe is not a plain Map.",
		Map("observed", (P) => P.Recipes[17]["recipe"].DefineProp("Get", {Call: (*) => 0})))
	_LNQC_AssertRefused("A pending canonical model descriptor requires its original recipe.",
		Map("no recipe", (P) => P.Recipes[17]["recipe"] := 0, "kind three", (P) => _LNQC_SetRoute(P, 1, "kind", 3)))
	Borrowed := "A natural or digit admission cannot borrow a canonical model recipe."
	_LNQC_AssertRefused(Borrowed, Map("a layout recipe", (P) => P.Recipes[1]["recipe"] := P.Recipes[17]["recipe"],
		"text", (P) => P.Recipes[1]["recipe"] := "0", "another number", (P) => P.Recipes[1]["recipe"] := 1,
		"a digit", (P) => P.Recipes[21]["recipe"] := Map(), "a held layout key", (P) => _LNQC_SetRoute(P, 17, "kind", 4)))
	_LNQC_AssertRefused("Only direct-digit admissions may retain binding metadata.",
		Map("natural", (P) => P.Recipes[1]["binding"] := 0, "layout", (P) => P.Recipes[17]["binding"] := Map()))
}

_LNQC_SetKind(Kind, Parts) {
	_LNQC_SetRoute(Parts, 1, "kind", Kind)
}
Test("terminal candidate witness: each route family owns its own source", () => _LNQF_WithState(_LNQC_FamilyCase))





; ===================================
; ===================================
; ======= 2/ Digit admissions =======
; ===================================
; ===================================
_LNQC_DigitCase() {
	Lost := "A pending digit admission lost its canonical binding source."
	_LNQC_AssertRefused(Lost, Map(
		"below the row", (P) => _LNQC_SetRoute(P, 21, "code", 1), "above the row", (P) => _LNQC_SetRoute(P, 21, "code", 0x0C),
		"text", (P) => _LNQC_SetRoute(P, 21, "code", "2"), "repeated", (P) => _LNQC_SetRoute(P, 22, "code", 2),
		"another mode", (P) => P.Cell["mode"] := "symbols", "no factory", (P) => P.Cell["factory"] := 0,
		"no rows", (P) => P.Cell["rows"] := [], "a missing row", (P) => P.Cell["rows"].Delete(2),
		"another digit", (P) => P.Cell["rows"][2]["digit"] := "9",
		"no binding", (P) => P.Recipes[21].Delete("binding"),
		"no key", (P) => (_LNQC_DropCode(P, 21), P.Cell["rows"][1] := P.Cell["rows"][2])))
	Partial := "The pending direct-digit source family is incomplete."
	_LNQC_AssertRefused(Partial, Map("nine digits", (P) => _LNQC_Drop(P, 30)))
	Natural := _LLM_NavEventOwnerTerminalRouteBuild(Map("active", 0, "caps", 0), 1)
	Capture := (Cell) => _LLM_NavEventOwnerCaptureTerminalCandidate(Natural, Cell)
	_LNQF_AssertRefused(Partial, () => Capture(_LNQB_DigitCell()), "no digit of a digit row")
	for Cell in [_LNQB_DigitCell("mode", "symbols"), _LNQB_DigitCell("factory", 0)]
		AssertEqual(1, Capture(Cell).Call(), "a row without direct digits needs none")
}

_LNQC_DropCode(Parts, Position) {
	Route := Parts.Routes[Position]
	for Target in [Route, Parts.Recipes[Route["recipe_id"]]["route"]]
		Target.Delete("code")
}

_LNQC_Drop(Parts, Position) {
	Parts.Recipes.Delete(Parts.Routes[Position]["recipe_id"])
	Parts.Routes.RemoveAt(Position)
}
Test("terminal candidate witness: ten digits keep their own bindings", () => _LNQF_WithState(_LNQC_DigitCase))





; ====================================
; ====================================
; ======= 3/ Canonical recipes =======
; ====================================
; ====================================
_LNQC_CanonicalCase() {
	Foreign := "The pending recipe does not belong to the captured canonical source."
	Changes := Map("no source", (P) => P.Canonical := 0, "no activity", (P) => P.Canonical.Delete("active"), "an inactive source", (P) => P.Canonical["active"] := 0,
		"text", (P) => P.Canonical["active"] := "1", "no model", (P) => P.Canonical["model"] := 0,
		"another model", (P) => P.Canonical["model"] := Map(), "another layout", (P) => P.Canonical["layout_name"] := "other",
		"another case", (P) => P.Canonical["layout_name"] := StrUpper(P.Canonical["layout_name"]),
		"no layout name", _LNQC_UnnameLayout.Bind("1"), "no layout name, a layout named 0", _LNQC_UnnameLayout.Bind("0"))
	for Row in [["layout_id", 5], ["scan", 16], ["scan", "sc010"], ["scan", "SC10"], ["scan", "SC0100"], ["scan", "XC010"],
			["index", "0"], ["keycode", "0"], ["model", 0]]
		Changes["recipe " . Row[1] . " <" . Row[2] . ">"] := _LNQC_SetRecipe.Bind(Row[1], Row[2])
	for Name in ["layout_id", "scan", "index", "keycode", "model"]
		Changes["recipe without " . Name] := _LNQC_DropRecipe.Bind(Name)
	_LNQC_AssertRefused(Foreign, Changes)
	_LNQC_AssertRefused("The original canonical graph reader was withdrawn.", Map(
		"no reader", (P) => P.Canonical.Delete("read"), "a plain function", (P) => P.Canonical["read"] := (*) => 0,
		"a replaced reader", (P) => P.Canonical["read"].DefineProp("Call", {Call: (*) => 0})))
	Modifiers := Map()
	for Value in [1, 3, 5, "0"]
		Modifiers["modifiers <" . Value . ">"] := _LNQC_SetLayoutRoute.Bind("required_modifiers", Value)
	_LNQC_AssertRefused("The pending canonical recipe has an unsupported modifier family.", Modifiers)
	Neutral := Map()
	for Name in ["required_prefixes", "prefix_bit", "effective_modifiers_lr", "target_vk", "target_scan",
			"required_dead_key_id", "next_dead_key_id"]
		for Value in [1, "0"]
			Neutral[Name . " <" . Type(Value) . ">"] := _LNQC_SetLayoutRoute.Bind(Name, Value)
	_LNQC_AssertRefused("The pending canonical recipe changed its neutral descriptor.", Neutral)
}

; A source without a name, while every layout recipe names one.
_LNQC_UnnameLayout(Name, Parts) {
	Parts.Canonical.Delete("layout_name")
	for , Admission in Parts.Recipes
		if Admission["recipe"] is Map
			Admission["recipe"]["layout_id"] := Name
}

_LNQC_SetRecipe(Name, Value, Parts) {
	Parts.Recipes[17]["recipe"][Name] := Value
}

_LNQC_DropRecipe(Name, Parts) {
	Parts.Recipes[17]["recipe"].Delete(Name)
}

_LNQC_SetLayoutRoute(Name, Value, Parts) {
	_LNQC_SetRoute(Parts, 17, Name, Value)
}
Test("terminal candidate witness: a layout route keeps its neutral recipe",
	() => _LNQF_WithState(_LNQC_CanonicalCase))

; Replaces the canonical reader by one that answers each row with one field changed.
_LNQC_SetRow(Name, Value, Parts) {
	Reader := Parts.Canonical["read"]
	Answer(Unbound, Args*) {
		Row := Reader.Call(Args*).Clone()
		Row[Name] := Value
		return Row
	}
	Parts.Canonical["read"] := Answer.Bind(0)
}

; A route without its key, whose row alone is the one of the first key.
_LNQC_UnkeyRoute(Parts) {
	Reader := Parts.Canonical["read"]
	Answer(Unbound, Args*) {
		Row := Reader.Call(Args*).Clone()
		if Row["scan"] == "SC010" && Row["index"] == 0
			Row["scan"] := "SC001"
		return Row
	}
	_LNQC_DropCode(Parts, 17)
	Parts.Canonical["read"] := Answer.Bind(0)
}

_LNQC_RowCase() {
	Differs := "The pending recipe differs from its exact canonical graph row."
	Changes := Map("no row", (P) => P.Canonical["read"] := _LNQB_Answer.Bind(0), "a route without its key", _LNQC_UnkeyRoute)
	for Row in [["before_id", 1], ["after_id", 1], ["kind", 3], ["output", 5], ["index", 9], ["keycode", 9], ["scan", "SC01F"]]
		Changes["row " . Row[1]] := _LNQC_SetRow.Bind(Row*)
	for Row in [["index", 1], ["keycode", 1], ["scan", "SC011"]]
		Changes["recipe " . Row[1]] := _LNQC_SetRecipe.Bind(Row*)
	for Row in [["kind", 2], ["axis", 1], ["code", 0x11], ["required_modifiers", 4]]
		Changes["route " . Row[1]] := _LNQC_SetLayoutRoute.Bind(Row*)
	_LNQC_AssertRefused(Differs, Changes)
	Asked := []
	Parts := _LNQC_Parts(), Reader := Parts.Canonical["read"]
	Observe(Unbound, Args*) {
		Asked.Push(Args)
		return Reader.Call(Args*)
	}
	Parts.Canonical["read"] := Observe.Bind(0)
	AssertEqual(1, (Parts.Capture)().Call())
	AssertEqual(4, Asked.Length, "one row a layout route")
	for Index, Row in [["SC010", 0], ["SC010", 1], ["SC011", 0], ["SC011", 1]]
		for Position, Value in ["find", "none", Row[1], Row[2]]
			AssertEqual(Value, Asked[Index][Position], "row request " . Index)
}
Test("terminal candidate witness: a layout route is one exact canonical row", () => _LNQF_WithState(_LNQC_RowCase))





; ================================
; ================================
; ======= 4/ Later changes =======
; ================================
; ================================
_LNQC_LaterCase() {
	for Name, Change in Map("another array", (P) => P.Candidate["routes"] := P.Routes.Clone(),
			"another layout", (P) => P.Candidate["layout_id"] := 9, "a recipe removed", (P) => P.Recipes.Delete(1),
			"an admission exchanged", (P) => P.Recipes[1] := P.Recipes[1].Clone(),
			"a route added", (P) => P.Routes.Push(P.Routes[1]), "a route removed", (P) => P.Routes.Pop(),
			"a route deleted", (P) => P.Routes.Delete(3), "a route exchanged", (P) => P.Routes[30] := P.Routes[30].Clone(),
			"a route changed", (P) => P.Routes[30]["code"] := 9, "observed routes", (P) => P.Routes.DefineProp("Seen", {Value: 1}),
			"a reason added", (P) => P.Reasons.Push("more"), "a reason deleted", (P) => P.Reasons.Delete(2),
			"a reason retyped", (P) => P.Reasons[2] := 5, "a reason recased", (P) => P.Reasons[1] := StrUpper(P.Reasons[1]),
			"observed reasons", (P) => P.Reasons.DefineProp("Seen", {Value: 1}),
			"an admission changed", (P) => P.Recipes[2]["generation"] := 9,
			"an admitted route changed", (P) => P.Recipes[2]["route"]["code"] := 9,
			"a recipe changed", (P) => P.Recipes[17]["recipe"]["index"] := 9,
			"a binding changed", (P) => P.Recipes[30]["binding"]["digit"] := "9") {
		Parts := _LNQC_Parts()
		Witness := (Parts.Capture)()
		AssertEqual(1, Witness.Call(), "setup: " . Name)
		Change.Call(Parts)
		AssertEqual(0, Witness.Call(), Name)
	}
}
Test("terminal candidate witness: a witnessed candidate cannot change", () => _LNQF_WithState(_LNQC_LaterCase))

_LNQC_WithdrawnCase() {
	Parts := _LNQC_Parts(), Witness := (Parts.Capture)()
	for Target in [_LLM_NavEventOwnerTerminalRegistrationPlainMap, _LLM_NavEventOwnerTerminalRegistrationRefsCurrent] {
		_LNQF_WhileReplaced(Target, (*) => true, () => (
			AssertEqual(0, Witness.Call(), "a replaced comparison proves nothing"),
			_LNQF_AssertRefused("The pending terminal candidate has an invalid shape.", Parts.Capture)))
	}
	AssertEqual(1, Witness.Call(), "the restored comparison")
}
Test("terminal candidate witness: a replaced comparison proves nothing", () => _LNQF_WithState(_LNQC_WithdrawnCase))
