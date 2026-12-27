; tests/unit/shortcuts/engine/test_star_slot_policy_rules.ahk

; ==============================================================================
; MODULE: The ★ Key Slot Policy Edges
; DESCRIPTION:
; What shared/star_slot.ahk refuses and answers beyond the shared vectors: the
; evidence a source must carry, why the slot stays inactive, and the live gates
; a queued delivery checks again.
; ==============================================================================

#Requires AutoHotkey v2.0

_SSPR_Candidate(Changes := unset) {
	Candidate := Map("code", "KeyC", "native_code", 0, "identity", "key:c", "text", Chr(0x2605),
		"direct", 1, "dead", 0)
	if IsSet(Changes) {
		for Key, Value in Changes
			Candidate[Key] := Value
	}
	return Candidate
}

_SSPR_Source(Candidates, Status := "ready", Generation := 0) {
	return Map("generation", Generation, "status", Status, "candidates", Candidates)
}

_SSPR_Known() {
	return Map("KeyC", true, "KeyD", true)
}

_SSPR_Reason(Candidates) {
	return StarSlotSelectSource(_SSPR_Source(Candidates), _SSPR_Known())["reason"]
}

; Asserts a refusal of the given class whose message holds Fragment.
_SSPR_Throws(Body, Kind, Fragment, Label) {
	Caught := 0
	try Body.Call()
	catch Error as Err
		Caught := Err
	AssertTrue(IsObject(Caught), Label . " is refused")
	AssertEqual(Kind, Type(Caught), Label)
	AssertContains(Caught.Message, Fragment, Label)
}

_SSPR_Refused(Source, Fragment, Label, Known := unset) {
	_SSPR_Throws(StarSlotSelectSource.Bind(Source, IsSet(Known) ? Known : _SSPR_Known()), "TypeError",
		Fragment, Label)
}

_SSPR_Identity() {
	Slot := StarSlot()
	AssertEqual("meta_star", Slot["id"])
	AssertEqual("shortcuts.keyboard.meta_star", Slot["path"])
	AssertEqual("keyboard__meta_star", Slot["binding_id"])
	AssertTrue(Slot == StarSlot())
	AssertTrue(_StarSlotGeneration(0))
	AssertFalse(_StarSlotGeneration(-1))
	AssertFalse(_StarSlotGeneration(1.0))
	AssertTrue(_StarSlotBoolean(0))
	AssertTrue(_StarSlotBoolean(1))
	AssertFalse(_StarSlotBoolean(2))
	AssertFalse(_StarSlotBoolean(-1))
	AssertFalse(_StarSlotBoolean("1"))
}
Test("★ policy edges: the slot identity and the strict owner values", _SSPR_Identity)

_SSPR_Evidence() {
	AssertEqual("", _SSPR_Reason([_SSPR_Candidate()]), "complete evidence is accepted")
	_SSPR_Refused("x", "owner generation", "a source that is no table")
	_SSPR_Refused(Map("status", "ready", "candidates", []), "owner generation", "no generation")
	_SSPR_Refused(_SSPR_Source([], "ready", -1), "owner generation", "a negative generation")
	_SSPR_Refused(_SSPR_Source([]), "physical catalogue", "no catalogue", [])
	_SSPR_Refused(_SSPR_Source([], "other"), "native candidates", "an unknown status")
	_SSPR_Refused(Map("generation", 0, "candidates", []), "native candidates", "no status")
	_SSPR_Refused(Map("generation", 0, "status", "ready"), "native candidates", "no candidates")
	_SSPR_Refused(_SSPR_Source(Map()), "native candidates", "a candidate table")
	Holed := [_SSPR_Candidate()]
	Holed.Length := 2
	_SSPR_Refused(_SSPR_Source(Holed), "hole", "a hole")
	_SSPR_Refused(_SSPR_Source(["x"]), "outside the physical catalogue", "a candidate that is no table")
	for Changes in [Map("code", 5), Map("code", "KeyZ")]
		_SSPR_Refused(_SSPR_Source([_SSPR_Candidate(Changes)]), "outside the physical catalogue", "a foreign code")
	NoCode := _SSPR_Candidate()
	NoCode.Delete("code")
	_SSPR_Refused(_SSPR_Source([NoCode]), "outside the physical catalogue", "no code")
	for Changes in [Map("native_code", -1), Map("identity", 4), Map("identity", ""), Map("text", 4),
		Map("direct", 2), Map("dead", 2)]
		_SSPR_Refused(_SSPR_Source([_SSPR_Candidate(Changes)]), "direct-tap evidence", "bad evidence")
	for Key in ["native_code", "identity", "text", "direct", "dead"] {
		Candidate := _SSPR_Candidate()
		Candidate.Delete(Key)
		_SSPR_Refused(_SSPR_Source([Candidate]), "direct-tap evidence", "no " . Key)
	}
}
Test("★ policy edges: a source without complete evidence is refused", _SSPR_Evidence)

_SSPR_Selection() {
	Gone := StarSlotSelectSource(Map("generation", 0, "status", "unavailable"), _SSPR_Known())
	AssertEqual("source_unavailable", Gone["reason"])
	AssertEqual(0, Gone["source"])
	Original := _SSPR_Candidate()
	Found := StarSlotSelectSource(_SSPR_Source([_SSPR_Candidate(Map("text", "a", "identity", "key:a")),
		Original]), _SSPR_Known())
	AssertEqual("", Found["reason"], "the keys after another character are read")
	AssertEqual("key:c", Found["source"]["identity"])
	AssertFalse(Found["source"] == Original, "the evidence is detached")
	AssertEqual("", _SSPR_Reason([_SSPR_Candidate(), _SSPR_Candidate()]), "one key reported twice")
	Twice := StarSlotSelectSource(_SSPR_Source([_SSPR_Candidate(),
		_SSPR_Candidate(Map("code", "KeyD", "identity", "key:d"))]), _SSPR_Known())
	AssertEqual("source_ambiguous", Twice["reason"])
	AssertEqual(0, Twice["source"])
	AssertEqual("source_dead", _SSPR_Reason([_SSPR_Candidate(Map("dead", 1))]))
	AssertEqual("source_requires_modifiers", _SSPR_Reason([_SSPR_Candidate(Map("direct", 0))]))
	AssertEqual("source_dead", _SSPR_Reason([_SSPR_Candidate(Map("direct", 0)), _SSPR_Candidate(Map("dead", 1))]),
		"a dead key is named first")
	AssertEqual("source_missing", _SSPR_Reason([]))
	Missing := StarSlotSelectSource(_SSPR_Source([]), _SSPR_Known())
	AssertEqual(0, Missing["source"])
}
Test("★ policy edges: the source is the one direct key typing the star", _SSPR_Selection)

_SSPR_Options(Changes := unset) {
	Options := Map("default_action", "edit", "is_action", (Id) => Id == "edit" || Id == "copy",
		"known_codes", _SSPR_Known(), "explicit_claims", Map(), "source", _SSPR_Source([_SSPR_Candidate()], , 4),
		"configuration_generation", 7, "admission", Map("master", 1, "paused", 0, "inhibited", 0))
	if IsSet(Changes) {
		for Key, Value in Changes
			Options[Key] := Value
	}
	return Options
}

_SSPR_Unresolved(Changes, Kind, Fragment, Label) {
	_SSPR_Throws(StarSlotResolve.Bind(_SSPR_Options(Changes)), Kind, Fragment, Label)
}

_SSPR_Admission(Gate, Value) {
	Gates := Map("master", 1, "paused", 0, "inhibited", 0)
	Gates[Gate] := Value
	return Map("admission", Gates)
}

_SSPR_Inputs() {
	_SSPR_Throws(StarSlotResolve.Bind("x"), "TypeError", "action catalogue", "no options")
	_SSPR_Unresolved(Map("is_action", "x"), "TypeError", "action catalogue", "no catalogue")
	_SSPR_Unresolved(Map("default_action", 0), "ValueError", "manifest default", "no default")
	_SSPR_Unresolved(Map("default_action", "paste"), "ValueError", "manifest default", "an unknown default")
	_SSPR_Unresolved(Map("stored_action", 3), "ValueError", "not owned", "a numeric action")
	_SSPR_Unresolved(Map("stored_action", "paste"), "ValueError", "not owned", "an unknown action")
	_SSPR_Unresolved(Map("configuration_generation", -1), "TypeError", "claim provenance", "no generation")
	_SSPR_Unresolved(Map("explicit_claims", []), "TypeError", "claim provenance", "no claims table")
	_SSPR_Unresolved(Map("admission", "x"), "TypeError", "live gates", "no gates")
	NoGeneration := _SSPR_Options()
	NoGeneration.Delete("configuration_generation")
	_SSPR_Throws(StarSlotResolve.Bind(NoGeneration), "TypeError", "claim provenance", "a missing generation")
	for Gate in ["master", "paused", "inhibited"] {
		Gates := Map("master", 1, "paused", 0, "inhibited", 0)
		Gates.Delete(Gate)
		_SSPR_Unresolved(Map("admission", Gates), "TypeError", "boolean gates", "a missing " . Gate)
	}
	for Gate in ["master", "paused", "inhibited"]
		_SSPR_Unresolved(_SSPR_Admission(Gate, "yes"), "TypeError", "boolean gates", "a bad " . Gate)
}
Test("★ policy edges: the resolution refuses unowned inputs", _SSPR_Inputs)

_SSPR_Why(Changes, Reason, Label) {
	Decision := StarSlotResolve(_SSPR_Options(Changes))
	AssertEqual(Reason, Decision["reason"], Label)
	AssertEqual(Reason == "" ? 1 : 0, Decision["active"] ? 1 : 0, Label)
}

_SSPR_Decisions() {
	Decision := StarSlotResolve(_SSPR_Options())
	AssertEqual("meta_star", Decision["slot_id"])
	AssertEqual("shortcuts.keyboard.meta_star", Decision["path"])
	AssertEqual("keyboard__meta_star", Decision["binding_id"])
	AssertEqual("edit", Decision["action"], "the default when nothing is stored")
	AssertEqual(1, Decision["active"])
	AssertEqual("", Decision["reason"])
	AssertEqual("", Decision["source_reason"])
	AssertEqual(4, Decision["source_generation"])
	AssertEqual(7, Decision["configuration_generation"])
	AssertEqual("key:c", Decision["source"]["identity"])
	AssertEqual("copy", StarSlotResolve(_SSPR_Options(Map("stored_action", "copy")))["action"])
	_SSPR_Why(Map("stored_action", "none"), "shortcut_disabled", "switched off")
	_SSPR_Why(_SSPR_Admission("master", 0), "shortcuts_disabled", "the category is off")
	_SSPR_Why(_SSPR_Admission("paused", 1), "paused", "the driver is paused")
	_SSPR_Why(_SSPR_Admission("inhibited", 1), "inhibited", "another owner holds the input")
	Missing := Map("source", _SSPR_Source([]))
	_SSPR_Why(Missing, "source_missing", "no key types the star")
	AssertEqual("source_missing", StarSlotResolve(_SSPR_Options(Missing))["source_reason"])
	_SSPR_Why(Map("explicit_claims", Map("key:c", 1)), "explicit_assignment", "the user bound that key")
}
Test("★ policy edges: the decision names why the slot stays inactive", _SSPR_Decisions)

_SSPR_Delivery() {
	Decision := StarSlotResolve(_SSPR_Options())
	Live := Map("master", 1, "paused", 0, "inhibited", 0, "action", "edit",
		"source_generation", 4, "configuration_generation", 7)
	AssertTrue(StarSlotCanDeliver(Decision, Live))
	for Key in ["master", "paused", "inhibited", "action", "source_generation", "configuration_generation"] {
		Partial := Live.Clone()
		Partial.Delete(Key)
		AssertFalse(StarSlotCanDeliver(Decision, Partial), "a state without " . Key . " delivers nothing")
	}
	; A state that lost its generation never matches a decision of generation 1.
	First := StarSlotResolve(_SSPR_Options(Map("source", _SSPR_Source([_SSPR_Candidate()], , 1),
		"configuration_generation", 1)))
	Current := Live.Clone()
	Current["source_generation"] := 1, Current["configuration_generation"] := 1
	AssertTrue(StarSlotCanDeliver(First, Current))
	for Key in ["source_generation", "configuration_generation"] {
		Partial := Current.Clone()
		Partial.Delete(Key)
		AssertFalse(StarSlotCanDeliver(First, Partial), "no " . Key)
	}
	AssertFalse(StarSlotCanDeliver("x", Live))
	AssertFalse(StarSlotCanDeliver(Decision, "x"))
	Inactive := Decision.Clone()
	Inactive["active"] := false
	AssertFalse(StarSlotCanDeliver(Inactive, Live))
	Inactive.Delete("active")
	AssertFalse(StarSlotCanDeliver(Inactive, Live))
}
Test("★ policy edges: a queued delivery needs every live gate", _SSPR_Delivery)
