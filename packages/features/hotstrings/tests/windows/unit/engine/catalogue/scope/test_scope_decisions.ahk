; tests/unit/hotstrings/engine/catalogue/scope/test_scope_decisions.ahk

; ==============================================================================
; MODULE: Advised Delays and Personal File Admission
; DESCRIPTION:
; Which built-in sections get an advised delay on a restore, which delay each
; section declares, and which personal file may be written: every malformed
; owner is refused with its reason, and no answer is guessed.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_ScriptDir%/../../_shared/hotstrings/data/catalogue/scope_overrides.ahk
#Include %A_ScriptDir%/../../_shared/hotstrings/data/catalogue/personal_scope.ahk





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; What an action answers, or « Type: message » when it refuses.
_SDC_Answer(Action) {
	try return Action.Call()
	catch as Err
		return Type(Err) . ": " . Err.Message
}

; One manifest row: its section, its id, its default and advised delays.
_SDC_Row(Section, Id, Default := unset, Advised := unset) {
	Row := Map("section", Section, "id", Id, "path", Section . "." . Id, "default", Map())
	if IsSet(Default)
		Row["default"]["time_activation_seconds"] := Default
	if IsSet(Advised)
		Row["recommended"] := Map("time_activation_seconds", Advised)
	return Row
}

_SDC_Group(Id, Sections, Bundled := 1) {
	return Map("id", Id, "sections", Sections, "bundled", Bundled)
}

; Advices as « group.section=seconds/inherited ».
_SDC_AdviceText(Advices) {
	Text := ""
	for Advice in Advices
		Text .= (A_Index > 1 ? " " : "") . Advice["group"] . "." . Advice["section"] . "="
			. Advice["seconds"] . "/" . Advice["inherited"]
	return Text
}





; =================================
; =================================
; ======= 2/ Advised delays =======
; =================================
; =================================

_SDC_Advices() {
	Rows := [5, Map("id", "hc"), _SDC_Row("other.rolls", "hc", 9, 9), _SDC_Row("hotstrings.magic_key", "repeat", 1, 2),
		_SDC_Row("hotstrings.rolls", "sx", 0, 0), _SDC_Row("hotstrings.rolls", "hc", 0, 3), _SDC_Row("hotstrings.rolls", "ct", 0)]
	Asked := []
	Inherited(Group, Section) {
		Asked.Push(Group . "." . Section)
		return Section == "sx" ? 0 : 1
	}
	Groups := [_SDC_Group("magickey", ["repeat", "gone"]), _SDC_Group("Rolls", ["hc"]), _SDC_Group("rolls", ["hc", "sx", "ct", "HC"]),
		_SDC_Group("personal", ["repeat"], 0)]
	AssertEqual("magickey.repeat=2/1 rolls.hc=3/1",
		_SDC_AdviceText(HotstringsScopeDelayRecommendations("recommended", Rows, Groups, Inherited)),
		"only an advised delay that differs from the inherited one is written")
	AssertEqual("magickey.repeat rolls.hc rolls.sx", _JoinParts(Asked), "the inherited delay is asked per section")
	Asked := []
	AssertEqual(0, HotstringsScopeDelayRecommendations("clear", Rows, Groups, Inherited).Length, "a clear advises nothing")
	AssertEqual(0, Asked.Length)
	AssertEqual("rolls.hc=0/0.5", _SDC_AdviceText(HotstringsScopeDelayRecommendations("recommended",
		[_SDC_Row("hotstrings.rolls", "hc", 1, 0)], [_SDC_Group("rolls", ["hc"])], (*) => 0.5)), "« no wait » is an advice too")
}
Test("scope decisions: a restore writes only the advised delays that differ (scope-decisions)", _SDC_Advices)

_SDC_AdviceRefusals() {
	Rows := [_SDC_Row("hotstrings.rolls", "hc", 0, 3)]
	Inherit := (*) => 1
	Good := [_SDC_Group("rolls", ["hc"])]
	Advise(Mode, Features, Groups, InheritFn := Inherit) => _SDC_Answer(
		() => _SDC_AdviceText(HotstringsScopeDelayRecommendations(Mode, Features, Groups, InheritFn)))
	AssertEqual("rolls.hc=3/1", Advise("recommended", Rows, Good), "the good request the refusals start from")
	Owners := "TypeError: Hotstring scope delay planning requires its actual owners."
	AssertEqual(Owners, Advise("restore", Rows, Good))
	AssertEqual(Owners, Advise("", Rows, Good))
	AssertEqual(Owners, Advise("recommended", Map(), Good))
	AssertEqual(Owners, Advise("recommended", Rows, Map()))
	AssertEqual(Owners, Advise("recommended", Rows, Good, 0))
	Malformed := "TypeError: Hotstring scope delay group is malformed."
	for Group in ["rolls", Map("sections", ["hc"], "bundled", 1), Map("id", 1, "sections", ["hc"], "bundled", 1),
		_SDC_Group("", ["hc"]), Map("id", "rolls", "bundled", 1), Map("id", "rolls", "sections", ["hc"]), _SDC_Group("rolls", "hc"),
		_SDC_Group("rolls", ["hc"], "1"), _SDC_Group("rolls", ["hc"], 2),
		_SDC_Group("rolls", ["hc"], -1)]
		AssertEqual(Malformed, Advise("recommended", Rows, [Group]), "malformed group " . A_Index)
	AssertEqual("ValueError: Hotstring scope delay group is duplicated.",
		Advise("recommended", Rows, [Good[1], _SDC_Group("rolls", [])]))
	for Section in [1, ""]
		for Mode in ["recommended", "clear"]
			AssertEqual("TypeError: Hotstring scope delay section is malformed.",
				Advise(Mode, Rows, [_SDC_Group("rolls", [Section])]))
	for Seconds in ["3", -0.5]
		AssertEqual("TypeError: The manifest's recommended hotstring delay is invalid.",
			Advise("recommended", [_SDC_Row("hotstrings.rolls", "hc", 0, Seconds)], Good))
	AssertEqual("TypeError: The hotstring corpus inheritance is unavailable.", Advise("recommended", Rows, Good, (*) => ""))
	AssertEqual("rolls.hc=0.5/1.5", Advise("recommended", [_SDC_Row("hotstrings.rolls", "hc", 0, 0.5)], Good, (*) => 1.5))
	Row := _SDC_Row("hotstrings.rolls", "hc", 0)
	Row["recommended"] := 3
	AssertEqual("", Advise("recommended", [Row], Good), "a row whose advice is no table advises nothing")
}
Test("scope decisions: a malformed owner refuses the advised delays (scope-decisions)", _SDC_AdviceRefusals)

_SDC_DeclaredDelays() {
	NoDefault := _SDC_Row("hotstrings.rolls", "broken")
	NoDefault["default"] := 5
	Rows := [_SDC_Row("hotstrings.rolls", "hc", 0), _SDC_Row("hotstrings.rolls", "sx", 0.5), _SDC_Row("hotstrings.rolls", "ct"),
		_SDC_Row("hotstrings.magic_key", "repeat", 2), _SDC_Row("hotstrings.personal", "mine", 4), NoDefault,
		_SDC_Row("hotstrings.rolls", "bad", -1), _SDC_Row("hotstrings.rolls", "text", "1"), _SDC_Row("hotstrings.rolls", "", 3)]
	Rows[7].Delete("path")
	Ask(Group, Section, Features := Rows) => _SDC_Answer(() => HotstringsSectionDefaultDelay(Features, Group, Section))
	for Row in [["rolls", "hc", 0], ["rolls", "sx", 0.5], ["magickey", "repeat", 2], ["magic_key", "repeat", 2],
		["rolls", "ct", ""], ["rolls", "gone", ""], ["rolls", "HC", ""], ["Rolls", "hc", ""], ["rolls", "", ""],
		["personal", "mine", ""], ["per_sonal", "mine", ""], [1, "hc", ""], ["rolls", 1, ""], ["rolls", "broken", ""]]
		AssertTrue(Ask(Row[1], Row[2]) == Row[3], Row[1] . "." . Row[2] . " declares « " . Ask(Row[1], Row[2]) . " »")
	; Even a row without a section name answers nothing for the category.
	AssertExact("", Ask("rolls", ""), "the category declares no delay")
	AssertExact("", Ask(Map(), "hc"), "a group that is not a name declares none")
	AssertEqual("TypeError: The manifest declares an invalid delay for rolls.bad.", Ask("rolls", "bad"))
	AssertEqual("TypeError: The manifest declares an invalid delay for hotstrings.rolls.text.", Ask("rolls", "text"))
	AssertEqual("TypeError: The section delay lookup requires the manifest's feature rows.", Ask("rolls", "hc", Map()))
}
Test("scope decisions: a section declares its manifest delay or none (scope-decisions)", _SDC_DeclaredDelays)





; =================================
; =================================
; ======= 3/ Personal files =======
; =================================
; =================================

; One file's evidence: a valid descriptor, its owner, its path, its two gates.
_SDC_File(Name, Admitted := 1, Exclusive := 1, Owner := "") {
	Source := PersonalFileDescribe([Name])
	return Map("source", Source, "owner", Owner == "" ? Source["id"] : Owner, "path", "/files/" . Name,
		"admitted", Admitted, "exclusive", Exclusive)
}

; The same record with one field changed, or removed.
_SDC_With(Record, Field, Value := unset) {
	Changed := Record.Clone()
	if IsSet(Value)
		Changed[Field] := Value
	else
		Changed.Delete(Field)
	return Changed
}

_SDC_Bindings() {
	Good := _SDC_File("a.toml")
	AssertEqual(1, PersonalScopeBindingValid(Good))
	AssertEqual(0, PersonalScopeBindingValid("a.toml"))
	for Field in ["source", "owner", "path"] {
		AssertEqual(0, PersonalScopeBindingValid(_SDC_With(Good, Field)), "no " . Field)
		for Wrong in ["", 1]
			AssertEqual(0, PersonalScopeBindingValid(_SDC_With(Good, Field, Wrong)), Field . " " . Wrong)
	}
}
Test("scope decisions: a personal file is known by descriptor, owner and path (scope-decisions)", _SDC_Bindings)

_SDC_Admissions() {
	First := _SDC_File("a.toml"), Second := _SDC_File("b.toml")
	Admit(Inventory, Selected := First) {
		Reason := "left over"
		Result := PersonalScopeAdmit(Inventory, Selected, &Reason)
		if Result is Map {
			AssertEqual("", Reason)
			return "admitted " . Result.Count . " " . Result["source"]["label"] . " " . Result["owner"] . " " . Result["path"]
		}
		AssertTrue(Result is Integer && Result == 0, "a refusal returns no binding")
		return Reason
	}
	Accepted := "admitted 3 a " . First["owner"] . " /files/a.toml"
	AssertEqual(Accepted, Admit([First, Second]))
	AssertEqual(Accepted, Admit([Second, First]))
	AssertEqual(Accepted, Admit([First, _SDC_File("b.toml", 0, 1, First["owner"])]), "a file set aside shares nothing")
	AssertEqual("shared-owner", Admit([First, _SDC_File("b.toml", 1, 0, First["owner"])]))
	Hole := [First, , Second]
	AssertEqual("invalid-request", Admit(Hole))
	AssertEqual("invalid-request", Admit(Map()))
	AssertEqual("invalid-request", Admit([First], _SDC_With(First, "path")))
	for Field in ["admitted", "exclusive"] {
		AssertEqual("invalid-inventory", Admit([First, _SDC_With(Second, Field)]), "no " . Field)
		for Wrong in ["1", 2, -1]
			AssertEqual("invalid-inventory", Admit([First, _SDC_With(Second, Field, Wrong)]), Field . " " . Wrong)
	}
	AssertEqual("invalid-inventory", Admit([First, _SDC_With(Second, "owner")]))
	AssertEqual("duplicate-source", Admit([Second, First, _SDC_With(Second, "path", "/files/c.toml")]))
	AssertEqual("unknown-source", Admit([Second]))
	AssertEqual("unknown-source", Admit([]))
	AssertEqual("stale-binding", Admit([_SDC_With(First, "path", "/files/A.toml")]))
	AssertEqual("stale-binding", Admit([_SDC_With(First, "owner", "other")]))
	AssertEqual("unadmitted-source", Admit([_SDC_File("a.toml", 0, 0)]))
	AssertEqual("unavailable-owner", Admit([_SDC_File("a.toml", 1, 0)]))
}
Test("scope decisions: only one current personal file with its own gate is written (scope-decisions)", _SDC_Admissions)

; The plan of several files: « admitted exclusive reason » for each.
_SDC_AdoptionText(Candidates) {
	Text := ""
	for Record in PersonalScopePlanAdoption(Candidates)
		Text .= (A_Index > 1 ? ", " : "") . Record["source"]["label"] . " " . Record["admitted"] . Record["exclusive"]
			. " " . Record.Get("reason", "-")
	return Text
}

_SDC_Adoptions() {
	Candidate(Name, Fields*) {
		Record := Map("source", PersonalFileDescribe([Name]), "path", "/files/" . Name)
		if Fields.Length
			Record.Set(Fields*)
		return Record
	}
	Refuse(Record) => _SDC_Answer(() => _SDC_AdoptionText([Record]))
	A := Candidate("a.toml"), B := Candidate("b.toml"), C := Candidate("c.toml")
	AssertEqual("a 11 -, b 11 -", _SDC_AdoptionText([A, B]))
	Plan := PersonalScopePlanAdoption([A])
	AssertEqual("5 " . A["source"]["id"] . " /files/a.toml", Plan[1].Count . " " . Plan[1]["owner"] . " " . Plan[1]["path"])
	AssertEqual("a 00 duplicate-source, b 11 -, a 00 duplicate-source", _SDC_AdoptionText([A, B, _SDC_With(A, "path", "/files/z.toml")]))
	AssertEqual("a 00 path-alias, b 00 path-alias, c 11 -", _SDC_AdoptionText([A, _SDC_With(B, "path", "/files/a.toml"), C]))
	for Field, Reason in Map("physical", "physical-alias", "legacy_owner", "ambiguous-legacy-owner") {
		Twins := [_SDC_With(A, Field, "same"), _SDC_With(B, Field, "same"), _SDC_With(C, Field, "own")]
		AssertEqual("a 00 " . Reason . ", b 00 " . Reason . ", c 11 -", _SDC_AdoptionText(Twins))
		for Wrong in ["", 1]
			AssertEqual("TypeError: Invalid personal-file adoption evidence.",
				Refuse(_SDC_With(A, Field, Wrong)), Field . " " . Wrong)
	}
	Both := Candidate("a.toml", "path", "/files/same", "physical", "1"), Other := Candidate("b.toml", "path", "/files/same", "physical", "1")
	AssertEqual("a 00 path-alias, b 00 path-alias", _SDC_AdoptionText([Both, Other]), "the first reason found is kept")
	for Wrong in ["a.toml", _SDC_With(A, "source"), _SDC_With(A, "source", "a"), _SDC_With(A, "path"), _SDC_With(A, "path", 1),
		_SDC_With(A, "path", "")]
		AssertEqual("TypeError: Invalid personal-file adoption evidence.", Refuse(Wrong),
			"malformed evidence " . A_Index)
	AssertEqual("TypeError: Invalid personal-file adoption candidates.", _SDC_Answer(() => _SDC_AdoptionText(Map())))
}
Test("scope decisions: two personal files that share a name, path or gate are both set aside (scope-decisions)",
	_SDC_Adoptions)
