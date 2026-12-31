; tests/unit/ai/nav_event_owner/terminal/test_terminal_registration_witnesses.ahk

; ==============================================================================
; MODULE: Terminal Registration Witnesses
; DESCRIPTION:
; What the retained recipes and models of a registration are compared by, and
; which single change withdraws them.
; ==============================================================================

#Requires AutoHotkey v2.0





; ======================================
; ======================================
; ======= 1/ Maps and references =======
; ======================================
; ======================================
_LNQW_PlainMapCase() {
	AssertTrue(_LLM_NavEventOwnerTerminalRegistrationPlainMap(Map()), "an empty Map is plain")
	AssertTrue(_LLM_NavEventOwnerTerminalRegistrationPlainMap(Map("a", 1)))
	for Value in [0, "map", [], {}, _LNQW_DerivedMap()]
		AssertFalse(_LLM_NavEventOwnerTerminalRegistrationPlainMap(Value), "not a plain Map: " . Type(Value))
	for Name in ["Get", "Has", "Clone", "__Item", "__Enum", "Count"] {
		Observed := Map()
		Observed.DefineProp(Name, {Value: 0})
		AssertFalse(_LLM_NavEventOwnerTerminalRegistrationPlainMap(Observed), "a Map with its own " . Name)
	}
}

Test("terminal registration witness: a plain Map has no observer", _LNQW_PlainMapCase)

_LNQW_ReferencesCase() {
	Shared := [1]
	Current := (Owned, Snapshot) => _LLM_NavEventOwnerTerminalRegistrationRefsCurrent(Owned, Snapshot)
	Snapshot := Map("number", 1, "text", "a", "object", Shared)
	AssertTrue(Current(Snapshot.Clone(), Snapshot), "the same cells are current")
	AssertTrue(Current(Map(), Map()), "nothing owned is current")
	for Row in [["number", 2, "a value"], ["number", 1.0, "a type"], ["number", "1", "a digit string"],
			["text", "A", "a letter case"], ["object", [1], "an equal object"]]
		AssertFalse(Current(_LNQF_Copy(Snapshot, Row[1], Row[2]), Snapshot), Row[3] . " was exchanged")
	AssertFalse(Current(_LNQF_Without(Snapshot, "text"), Snapshot), "a cell is missing")
	AssertFalse(Current(_LNQF_Copy(Snapshot, "more", 1), Snapshot), "a cell was added")
	AssertFalse(Current(_LNQF_Copy(_LNQF_Without(Snapshot, "text"), "more", 1), Snapshot), "a cell was renamed")
	AssertFalse(Current([1, 2, 3], Snapshot), "an Array owns no cells")
}
Test("terminal registration witness: every cell keeps its type and value", _LNQW_ReferencesCase)

_LNQW_BytesCase() {
	Expected := Buffer(5, 7)
	Current := (Actual) => _LLM_NavEventOwnerTerminalRegistrationBytesCurrent(Actual, Expected)
	AssertTrue(Current(Buffer(5, 7)), "equal bytes")
	AssertTrue(_LLM_NavEventOwnerTerminalRegistrationBytesCurrent(Buffer(0), Buffer(0)), "no bytes")
	for Value in [0, "bytes", Buffer(4, 7), Buffer(6, 7)]
		AssertFalse(Current(Value), "another size or type " . A_Index)
	Loop 5 {
		Actual := Buffer(5, 7)
		NumPut("UChar", 135, Actual, A_Index - 1)
		AssertFalse(Current(Actual), "byte " . A_Index . " changed")
	}
}
Test("terminal registration witness: every descriptor byte counts", _LNQW_BytesCase)

_LNQW_StatusCase() {
	Known := Map(0, 1, -1, 1, -2, 1, -3, 1, -4, 1, -5, 1, -6, 1, -9, 1, -11, 1)
	Loop 27 {
		Status := A_Index - 14
		AssertEqual(Known.Get(Status, 0), _LLM_NavEventOwnerTerminalRegistrationStatusKnown(Status), "status " . Status)
	}
}
Test("terminal registration witness: only documented refusals prove nothing was accepted", _LNQW_StatusCase)

_LNQW_UnknownCase() {
	global _LLM_NavEventOwnerTerminalRouteUnknown
	Saved := _LLM_NavEventOwnerTerminalRouteUnknown
	First := Map(), Second := Map()
	try {
		_LLM_NavEventOwnerTerminalRouteUnknown := 0
		AssertEqual(0, _LLM_NavEventOwnerTerminalRegistrationUnknown(First))
		AssertEqual(First, _LLM_NavEventOwnerTerminalRouteUnknown, "the uncertain frame is retained")
		AssertEqual(0, _LLM_NavEventOwnerTerminalRegistrationUnknown(Second))
		AssertEqual(First, _LLM_NavEventOwnerTerminalRouteUnknown, "the first uncertain frame stays the owner")
	} finally _LLM_NavEventOwnerTerminalRouteUnknown := Saved
}
Test("terminal registration witness: the first uncertain frame is retained", _LNQW_UnknownCase)





; =================================
; =================================
; ======= 2/ Retained cells =======
; =================================
; =================================
; A frame that owns one model recipe (17), one digit (18) and one model (7).
_LNQW_Frame() {
	Model := Map("name", "model"), Recipe := Map("model", Model, "index", 3)
	Digit := _LNQF_Route("recipe_id", 18, "route_id", 6, "kind", 6, "code", 2)
	return Map("next_layout", 5, "next_recipe", 18,
		"recipes", Map(17, Map("recipe", Recipe, "route", _LNQF_Route(), "generation", 4, "layout_id", 5),
			18, Map("recipe", 0, "binding", Map("digit", "1"), "route", Digit, "generation", 4, "layout_id", 1)),
		"models", Map(7, Map("model", Model, "id", 5)))
}

_LNQW_RetainCase() {
	Frame := _LNQW_Frame()
	_LLM_NavEventOwnerTerminalRegistrationRetain(Frame)
	for Pair in [["recipes", "recipe_refs"], ["models", "model_refs"]] {
		AssertTrue(Frame[Pair[1]] != Frame[Pair[2]], "a snapshot is a copy")
		AssertTrue(_LLM_NavEventOwnerTerminalRegistrationRefsCurrent(Frame[Pair[2]], Frame[Pair[1]]))
	}
	AssertEqual(2, Frame["route_objects"].Count)
	Kept := Frame["route_objects"][17], Owned := Frame["recipes"][17]
	for Name, Value in Map("route", Owned["route"], "recipe", Owned["recipe"], "model", Owned["recipe"]["model"],
			"binding", 0, "binding_fields", 0, "generation", 4, "layout_id", 5)
		AssertEqual(Value, Kept[Name], "retained " . Name)
	for Pair in [["route", "route_fields"], ["recipe", "recipe_fields"]] {
		AssertTrue(Kept[Pair[1]] != Kept[Pair[2]], "fields are a copy")
		AssertTrue(_LLM_NavEventOwnerTerminalRegistrationRefsCurrent(Kept[Pair[2]], Kept[Pair[1]]))
	}
	Digit := Frame["route_objects"][18], Binding := Frame["recipes"][18]["binding"]
	for Name, Value in Map("recipe", 0, "model", 0, "recipe_fields", 0, "binding", Binding)
		AssertEqual(Value, Digit[Name], "retained digit " . Name)
	AssertEqual("1", Digit["binding_fields"]["digit"])
	AssertTrue(Digit["binding_fields"] != Binding, "binding fields are a copy")
	AssertEqual(1, Frame["model_objects"].Count)
	AssertEqual(Frame["models"][7]["model"], Frame["model_objects"][7]["model"])
	AssertEqual(5, Frame["model_objects"][7]["id"])
	Frame["recipes"][17]["recipe"].Delete("model")
	_LLM_NavEventOwnerTerminalRegistrationRetain(Frame)
	AssertEqual(0, Frame["route_objects"][17]["model"], "a recipe without a model retains none")
}
Test("terminal registration witness: a retained cell keeps its objects and fields", _LNQW_RetainCase)

_LNQW_AssertRetain(Expected, Change, Message) {
	Frame := _LNQW_Frame()
	Change.Call(Frame)
	_LNQF_AssertRefused(Expected, () => _LLM_NavEventOwnerTerminalRegistrationRetain(Frame), Message)
}

_LNQW_Observe(Target) {
	Target.DefineProp("Get", {Call: (Owner, Name, Default := "") => Map.Prototype.Get.Call(Owner, Name, Default)})
}

_LNQW_MalformedRetainCase() {
	Cells := _LNQW_Frame()["recipes"]
	AssertTrue(Cells.Has(17) && Cells.Has(18), "the two cells spoiled below exist in a sound frame")
	_LNQW_AssertRetain("A retained terminal recipe cell is malformed.", (F) => F["recipes"][17] := 5, "no cell")
	_LNQW_AssertRetain("A retained terminal route is not a plain Map.", (F) => F["recipes"][17]["route"] := 5, "no route")
	Binding := "A direct-digit admission lost its retained binding fields."
	_LNQW_AssertRetain(Binding, (F) => F["recipes"][18].Delete("binding"), "a digit without its binding")
	_LNQW_AssertRetain(Binding, (F) => F["recipes"][17]["binding"] := Map(), "a character with a binding")
	_LNQW_AssertRetain(Binding, (F) => _LNQW_Observe(F["recipes"][18]["binding"]), "an observed binding")
	_LNQW_AssertRetain("The retained terminal route/model recipe is malformed.",
		(F) => _LNQW_Observe(F["recipes"][17]["recipe"]), "an observed recipe")
	Model := "A retained terminal model cell is malformed."
	_LNQW_AssertRetain(Model, (F) => F["models"][7] := 5, "no model cell")
	for Id in [0, 1, 6, "5", 5.0]
		_LNQW_AssertRetain(Model, _LNQW_SetModelId.Bind(Id), "layout identity " . Id)
	_LNQW_AssertRetain(Model, (F) => F["models"][7].Delete("id"), "no layout identity")
	for Id in [2, 5]
		_LNQW_AssertRetain("", _LNQW_SetModelId.Bind(Id), "layout identity " . Id . " is allocated")
}

_LNQW_SetModelId(Id, Frame) {
	Frame["models"][7]["id"] := Id
}
Test("terminal registration witness: a malformed cell is not retained", _LNQW_MalformedRetainCase)





; ====================================
; ====================================
; ======= 3/ Withdrawn objects =======
; ====================================
; ====================================
; Whether the retained objects are current after ``Change(Frame)``.
_LNQW_ObjectsAfter(Change, CheckModels := true) {
	Frame := _LNQW_Frame()
	_LLM_NavEventOwnerTerminalRegistrationRetain(Frame)
	Change.Call(Frame)
	return _LLM_NavEventOwnerTerminalRegistrationObjectsCurrent(Frame, CheckModels)
}

_LNQW_ObjectChanges() {
	Copy := (Owner, Name) => Owner[Name] := Owner[Name].Clone()
	return Map("cell removed", (F) => F["recipes"].Delete(17),
		"cell replaced by a value", (F) => F["recipes"][17] := 5,
		"route exchanged", (F) => Copy(F["recipes"][17], "route"),
		"recipe exchanged", (F) => Copy(F["recipes"][17], "recipe"),
		"generation changed", (F) => F["recipes"][17]["generation"] := 5,
		"generation retyped", (F) => F["recipes"][17]["generation"] := 4.0,
		"generation removed", (F) => F["recipes"][17].Delete("generation"),
		"layout changed", (F) => F["recipes"][18]["layout_id"] := 2,
		"route field changed", (F) => F["recipes"][17]["route"]["code"] := 0x11,
		"digit route field changed", (F) => F["recipes"][18]["route"]["code"] := 3,
		"binding exchanged", (F) => Copy(F["recipes"][18], "binding"),
		"binding field changed", (F) => F["recipes"][18]["binding"]["digit"] := "2",
		"binding removed", (F) => F["recipes"][18].Delete("binding"),
		"binding added", (F) => F["recipes"][17]["binding"] := 0,
		"recipe field changed", (F) => F["recipes"][17]["recipe"]["index"] := 4,
		"recipe model exchanged", (F) => Copy(F["recipes"][17]["recipe"], "model"),
		"recipe observed", (F) => _LNQW_Observe(F["recipes"][17]["recipe"]))
}

_LNQW_ObjectsCase() {
	AssertTrue(_LNQW_ObjectsAfter((*) => 0), "untouched objects are current")
	AssertTrue(_LNQW_ObjectsAfter((*) => 0, false), "untouched objects are current while building")
	AssertTrue(_LNQW_ObjectsAfter((F) => F["recipes"][17] := F["recipes"][17].Clone()),
		"an equal cell still names the same objects")
	Frame := _LNQW_Frame()
	Frame["recipes"][17]["recipe"].Delete("model")
	_LLM_NavEventOwnerTerminalRegistrationRetain(Frame)
	AssertTrue(_LLM_NavEventOwnerTerminalRegistrationObjectsCurrent(Frame, true), "an untouched recipe without a model is current")
	for Name, Change in _LNQW_ObjectChanges() {
		AssertFalse(_LNQW_ObjectsAfter(Change), Name)
		AssertFalse(_LNQW_ObjectsAfter(Change, false), Name . " while building")
	}
	for Name, Change in Map("model removed", (F) => F["models"].Delete(7),
			"model cell replaced", (F) => F["models"][7] := 5,
			"model exchanged", (F) => F["models"][7]["model"] := Map("name", "model"),
			"model identity changed", (F) => F["models"][7]["id"] := 4,
			"model identity lost", (F) => F["models"][7].Delete("id"),
			"model identity retyped", (F) => F["models"][7]["id"] := 5.0) {
		AssertFalse(_LNQW_ObjectsAfter(Change), Name)
		AssertFalse(_LNQW_ObjectsAfter(Change, false), Name . " while building")
	}
	Exchange := (F) => F["models"][7] := F["models"][7].Clone()
	AssertTrue(_LNQW_ObjectsAfter(Exchange), "an equal model cell names the same model")
	AssertFalse(_LNQW_ObjectsAfter(Exchange, false), "a builder may not exchange an old cell")
}
Test("terminal registration witness: one exchanged object withdraws the registration", _LNQW_ObjectsCase)

; A frame whose builder allocated the model cell ``Key`` (0 for none).
_LNQW_BuildFrame(Key) {
	Old := Map("id", 2), Models := Map(7, Old)
	Frame := Map("models", Models, "model_refs", Models.Clone(), "build_model_key", Key)
	if Key != 0 {
		if Key != 7
			Models[Key] := Map("id", 3)
		Frame["build_model_cell"] := Models[Key], Frame["build_model_fields"] := Models[Key].Clone()
	}
	return Frame
}

_LNQW_BuildModelsCase() {
	After(Key, Change) {
		Frame := _LNQW_BuildFrame(Key)
		Change.Call(Frame, Frame["models"])
		return _LLM_NavEventOwnerTerminalRegistrationBuildModelsCurrent(Frame)
	}
	for Key in [0, 7, 9] {
		AssertTrue(After(Key, (*) => 0), "builder of model " . Key)
		AssertFalse(After(Key, (F, M) => M[8] := Map()), "a foreign model joined builder " . Key)
		AssertFalse(After(Key, (F, M) => M.Delete(7)), "an old model left builder " . Key)
		AssertFalse(After(Key, (F, M) => M[7] := M[7].Clone()), "an old model was exchanged by builder " . Key)
	}
	for Key in [7, 9] {
		Built := Key
		AssertFalse(After(Key, (F, M) => M[Built]["id"] := 4), "the built cell changed")
		AssertFalse(After(Key, (F, M) => F["build_model_cell"] := M[Built].Clone()), "the built cell is another one")
	}
	AssertFalse(After(9, (F, M) => M.Delete(9)), "the new model is missing")
	AssertFalse(After(9, (F, M) => (M.Delete(9), M[8] := Map())), "another model took its place")
	AssertFalse(After(9, (F, M) => M[9] := M[9].Clone()), "the new cell was exchanged")
	AssertTrue(After(0, (F, M) => F.Delete("build_model_key")), "no builder ran yet")
}
Test("terminal registration witness: a builder adds one model and touches none", _LNQW_BuildModelsCase)
