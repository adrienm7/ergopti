; tests/unit/ai/nav_event_owner/terminal/test_terminal_registration_authority.ahk

; ==============================================================================
; MODULE: Terminal Registration Authority
; DESCRIPTION:
; Which public state a registration may start from, what withdraws it while a
; callback runs, and how its identities advance.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Capture =======
; ==========================
; ==========================
_LNQY_CaptureCase() {
	global _LLM_NavEventOwnerTerminalRouteOwner, _LLM_NavEventOwnerTerminalRouteRecipes
	global _LLM_NavEventOwnerTerminalRouteModels, _LLM_NavEventOwnerTerminalRouteCoverage
	_LNQF_Registered(Body)
	Body(State) {
		Frame := _LLM_NavEventOwnerTerminalRegistrationCapture()
		for Name, Value in Map("digit_source", 0, "owner", _LLM_NavEventOwnerTerminalRouteOwner, "generation", 1,
				"recipes", _LLM_NavEventOwnerTerminalRouteRecipes, "models", _LLM_NavEventOwnerTerminalRouteModels,
				"coverage", _LLM_NavEventOwnerTerminalRouteCoverage, "candidate", 0, "bindings", 0,
				"native_attempted", 0, "next_recipe", 20, "next_layout", 2)
			AssertEqual(Value, Frame[Name], Name)
		AssertEqual(20, Frame["recipe_refs"].Count)
		AssertEqual(1, Frame["model_refs"].Count)
		AssertEqual(20, Frame["route_objects"].Count, "the captured objects are retained")
	}
}
Test("terminal registration authority: a capture names the current owners", _LNQY_CaptureCase)

; The public state of a registration, by the name the tables use.
_LNQY_Globals() {
	global _LLM_NavEventOwnerTerminalRouteOwner, _LLM_NavEventOwnerTerminalRouteGeneration
	global _LLM_NavEventOwnerTerminalRouteRecipes, _LLM_NavEventOwnerTerminalRouteModels
	global _LLM_NavEventOwnerTerminalRouteCoverage, _LLM_NavEventOwnerTerminalRouteNextRecipe
	global _LLM_NavEventOwnerTerminalRouteNextLayout
	return Map("owner", &_LLM_NavEventOwnerTerminalRouteOwner, "generation", &_LLM_NavEventOwnerTerminalRouteGeneration,
		"recipes", &_LLM_NavEventOwnerTerminalRouteRecipes, "models", &_LLM_NavEventOwnerTerminalRouteModels,
		"coverage", &_LLM_NavEventOwnerTerminalRouteCoverage, "next_recipe", &_LLM_NavEventOwnerTerminalRouteNextRecipe,
		"next_layout", &_LLM_NavEventOwnerTerminalRouteNextLayout)
}

_LNQY_AssertCapture(Expected, Name, Value, Message) {
	_LNQF_With(_LNQY_Globals()[Name], Value,
		() => _LNQF_AssertRefused(Expected, _LLM_NavEventOwnerTerminalRegistrationCapture, Message))
}

_LNQY_MalformedCaptureCase() {
	Malformed := "The terminal registration authority is malformed."
	for Row in [["owner", 0], ["owner", -1], ["owner", "9"], ["generation", -1], ["generation", 0.0],
			["next_recipe", -1], ["next_recipe", "0"], ["next_layout", 0], ["next_layout", -1], ["next_layout", "1"],
			["recipes", 0], ["models", 0], ["coverage", 0]]
		_LNQY_AssertCapture(Malformed, Row[1], Row[2], Row[1] . " <" . Row[2] . ">")
	for Row in [["owner", 1], ["generation", 0], ["next_recipe", 0], ["next_layout", 1]]
		_LNQY_AssertCapture("", Row[1], Row[2], "the first " . Row[1])
	Cell := Map("recipe", 0, "route", _LNQF_Route(), "generation", 1, "layout_id", 1)
	_LNQF_With(_LNQY_Globals()["next_recipe"], 5, Retained)
	Retained() {
		for Row in [["", 5], ["", 1], ["The terminal recipe identity owner precedes its retained references.", 6],
				["The terminal recipe identity owner precedes its retained references.", 0],
				["The terminal recipe identity owner precedes its retained references.", "5"]]
			_LNQY_AssertCapture(Row[1], "recipes", Map(Row[2], Cell), "retained recipe <" . Row[2] . ">")
	}
}
Test("terminal registration authority: a malformed owner registers nothing",
	() => _LNQF_WithState(_LNQY_MalformedCaptureCase))





; ================================
; ================================
; ======= 2/ Current owner =======
; ================================
; ================================
_LNQY_CurrentCase(Scope, Frame) {
	Current := _LLM_NavEventOwnerTerminalRegistrationCurrent
	Withdrawn := "A callback withdrew the original terminal registration authority."
	Require := _LLM_NavEventOwnerTerminalRegistrationRequire.Bind(Frame)
	AssertEqual(1, Current(Frame), "an issued frame is current")
	_LNQF_AssertRefused("", Require)
	AssertEqual(0, Current(Frame.Clone()), "a copy of the frame owns nothing")
	for Name, Ref in _LNQY_Globals() {
		Value := %Ref%, Numbered := Name == "next_recipe" || Name == "next_layout"
		for Change in (IsObject(Value) ? [Value.Clone()] : [Value + 1, Value + 0.0, Value . ""]) {
			%Ref% := Change
			AssertEqual(0, Current(Frame), Name . " changed")
			AssertEqual(Numbered, Current(Frame, true, false), Name . " while identities are being allocated")
			_LNQF_AssertRefused(Withdrawn, Require, Name . " withdrew the frame")
		}
		%Ref% := Value
	}
	AssertEqual(1, Current(Frame), "the restored owners are current")
	Frame["recipe_refs"][1] := 0
	AssertEqual(0, Current(Frame), "a lost recipe cell")
	Frame["recipe_refs"].Delete(1)
	Frame["model_refs"][1] := 0
	AssertEqual(0, Current(Frame), "a lost model cell")
	Frame["model_refs"].Delete(1)
	_LNQF_WhileReplaced(_LLM_NavEventOwnerNativeEnsureLoaded, (*) => 1,
		() => AssertEqual(0, Current(Frame), "a foreign loader owns no frame"))
	AssertEqual(1, Current(Frame))
	Observed := Frame["models"]
	Observed.DefineProp("Has", {Call: (*) => true})
	AssertEqual(0, Current(Frame), "an observed model Map")
	AssertEqual(0, Current(Frame, false), "an observed model Map while building")
	Observed.DeleteProp("Has")
}
Test("terminal registration authority: one exchanged owner withdraws the frame",
	() => _LNQF_InFrame(_LNQY_CurrentCase))





; ===================================
; ===================================
; ======= 3/ Advancing owners =======
; ===================================
; ===================================
; A frame and a candidate whose build allocated two recipes after the tenth.
_LNQY_Advance(Source, NextRecipe, NextLayout, Ids := [11, 12], Known := 0) {
	Routes := []
	for Id in Ids
		Routes.Push(Map("recipe_id", Id))
	Frame := Map("next_recipe", 10, "next_layout", 4, "model_refs", Known ? Map(ObjPtr(Known), 1) : Map())
	Refs := _LNQY_Globals()
	Refusal := ""
	_LNQF_With(Refs["next_recipe"], NextRecipe, () => _LNQF_With(Refs["next_layout"], NextLayout,
		() => Refusal := _LNQF_Refusal(() => _LLM_NavEventOwnerTerminalRegistrationAdvance(Frame, Map("routes", Routes), Source))))
	return {Refusal: Refusal, Frame: Frame}
}

_LNQY_AdvanceCase() {
	global _LLM_NavEventOwnerTerminalRouteUnknown
	Model := Map()
	Active := Map("active", 1, "model", Model), Inactive := Map("active", 0, "model", Model)
	for Row in [[Active, 0, 5], [Active, Model, 4], [Inactive, 0, 4], [Map("active", 1), 0, 4], [Map("active", 1, "model", 0), 0, 4]] {
		Result := _LNQY_Advance(Row[1], 12, Row[3], , Row[2])
		AssertEqual("", Result.Refusal, "an exact advance " . A_Index)
		AssertEqual(12, Result.Frame["next_recipe"])
		AssertEqual(Row[3], Result.Frame["next_layout"])
		AssertEqual(0, _LLM_NavEventOwnerTerminalRouteUnknown)
		for Layout in [Row[3] - 1, Row[3] + 1, Row[3] + 0.0]
			AssertTrue(_LNQY_Advance(Row[1], 12, Layout, , Row[2]).Refusal != "", "layout advance " . A_Index)
		_LLM_NavEventOwnerTerminalRouteUnknown := 0
	}
	for Row in [[11, [11, 12]], [13, [11, 12]], [12.0, [11, 12]], [12, [11, 13]], [12, [12, 11]], [12, [10, 12]]] {
		_LLM_NavEventOwnerTerminalRouteUnknown := 0
		Result := _LNQY_Advance(Active, Row[1], 5, Row[2])
		AssertEqual("A callback changed the terminal registration identity owners.", Result.Refusal, "recipe advance " . A_Index)
		AssertEqual(Result.Frame, _LLM_NavEventOwnerTerminalRouteUnknown, "the changed build is retained")
		AssertEqual(10, Result.Frame["next_recipe"], "a refused advance moves nothing")
		AssertEqual(4, Result.Frame["next_layout"])
	}
	_LLM_NavEventOwnerTerminalRouteUnknown := 0
}
Test("terminal registration authority: only this build's identities advance",
	() => _LNQF_WithState(_LNQY_AdvanceCase))





; ===================================
; ===================================
; ======= 4/ Identity sources =======
; ===================================
; ===================================
_LNQY_IdentityCase() {
	Refs := _LNQY_Globals()
	_LNQF_With(Refs["next_recipe"], 7, () => (
		AssertEqual(8, _LLM_NavEventOwnerTerminalRouteNextRecipeId()),
		AssertEqual(9, _LLM_NavEventOwnerTerminalRouteNextRecipeId())))
	_LNQF_With(Refs["next_recipe"], 0, () => AssertEqual(1, _LLM_NavEventOwnerTerminalRouteNextRecipeId(), "the first recipe"))
	for Last in [0x7FFFFFFFFFFFFFFF, -1]
		_LNQF_With(Refs["next_recipe"], Last, () => _LNQF_AssertRefused("Terminal route recipe identity overflowed.",
			_LLM_NavEventOwnerTerminalRouteNextRecipeId))
	Model := Map(), Other := Map(), Models := Map()
	_LNQF_With(Refs["models"], Models, () => _LNQF_With(Refs["next_layout"], 1, Layouts))
	Layouts() {
		AssertEqual(2, _LLM_NavEventOwnerTerminalRouteLayoutId(Model), "the first layout follows the reserved one")
		AssertEqual(2, _LLM_NavEventOwnerTerminalRouteLayoutId(Model), "a known model keeps its layout")
		AssertEqual(3, _LLM_NavEventOwnerTerminalRouteLayoutId(Other))
		AssertEqual(2, Models.Count)
		AssertEqual(Model, Models[ObjPtr(Model)]["model"], "the model is retained")
		AssertEqual(2, Models[ObjPtr(Model)]["id"])
	}
	_LNQF_With(Refs["models"], Map(), Overflowed)
	Overflowed() {
		for Last in [0x7FFFFFFFFFFFFFFF, 0]
			_LNQF_With(Refs["next_layout"], Last,
				() => _LNQF_AssertRefused("Terminal route layout identity overflowed.",
					_LLM_NavEventOwnerTerminalRouteLayoutId.Bind(Model)))
	}
}
Test("terminal registration authority: recipe and layout identities never repeat",
	() => _LNQF_WithState(_LNQY_IdentityCase))
